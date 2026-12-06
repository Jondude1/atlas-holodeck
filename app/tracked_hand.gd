class_name TrackedHand
extends Node3D
## Controller-free hand (BRIEF-hand-tracking, Phase 1 + locomotion). One proxy per
## side, child of the XROrigin beside the XRController3D hands. While the runtime
## reports the tracker as driven by a real hand (XRHandTracker source UNOBSTRUCTED),
## this node IS the hand: it joins group "hand" (proximity poke of the bench arms
## comes free), satisfies the grab contract (position + buzz()), and turns pinch
## into the decisions hand.gd makes from buttons — panel press, bench select, tape
## pin, grab, PTT. The right hand also aims the point-and-pinch teleport.
## Picking a controller up flips the source to CONTROLLER and the proxy stands
## down cleanly (held pinch cancelled, never stuck); hand.gd is untouched.
##
## Rendering is the runtime's own skinned hand (OpenXRFbHandTrackingMesh) with an
## opaque, depth-writing, lit material — hands occlude the holograms and are
## occluded by the room, per Jon's occlusion requirement. If the runtime mesh
## never materialises on device, a merged joint-built ArrayMesh takes over
## (one draw call per hand — never per-joint meshes).
##
## Nothing here can be exercised without an XR runtime: headless, the trackers
## are absent and the proxies stay inert (and out of group "hand").

# ---- quality knobs (brief §4 — tune on device, all time/distance based) ----
const JOINT_SMOOTH_TAU := 0.045   # s, exponential smoothing on tips for LOGIC (render follows the runtime skeleton)
const PINCH_PRESS_M := 0.018      # thumb-tip to index-tip distance that counts as pinched
const PINCH_RELEASE_M := 0.028    # release threshold — strictly above press (hysteresis)
const PINCH_DEBOUNCE_MS := 45     # a threshold crossing must hold this long before it commits
const GRAB_DEADZONE_M := 0.012    # radial deadzone on hand translation while holding, so a resting pinch can't creep the model
const TELEPORT_MIN_DOWN := 0.15   # aim ray must point down at least this steeply to show the landing marker
const TELEPORT_MIN_DIST := 0.45   # m along the ray
const TELEPORT_MAX_DIST := 6.0
const PALM_HOLD_MS := 650         # palm-up dwell that toggles the chrome (brief §5 default proposal)
const PALM_UP_DOT := 0.55         # palm-normal vs world-up alignment needed to count as palm-up



var _side := "left"
var _hand_idx := 0                # OpenXRInterface.HAND_LEFT
var _pointer := false             # right hand: panel ray, bench select, measure, teleport
var _origin: XROrigin3D
var _rig: LocoRig
var _ctrl_marker: Node3D
var _ctrl_laser: Node3D

var _tracker: XRHandTracker
var _active := false
var _motion_range_set := false

# pinch state machine (driven by _pinch_step so tests can feed it synthetic data)
var _pinched := false
var _cand_state := false
var _cand_since := 0
var _smooth_thumb := Vector3.ZERO
var _smooth_index := Vector3.ZERO
var _have_smooth := false
var _wrist := Vector3.ZERO

# interaction state (mirrors hand.gd's, same seams)
var _held: Node = null
var _grab_anchor := Vector3.ZERO
var _pressing := false
var _press_target: Node = null
var _pointer_target: Node = null
var _last := Vector2.ZERO
var _hover_model: Node = null
var _ptt_held := false
var _tap_prev := Vector3(0, -10, 0)
var _tap_cd := 0.0
var _palm_ms := 0.0
var _palm_armed := true

# feedback + rendering (created lazily on first activation — never in headless runs)
var _flash := 0.0
var _last_tick_ms := 0
var _tip_ball: MeshInstance3D
var _tip_mat: StandardMaterial3D
var _fb_mesh: OpenXRFbHandTrackingMesh
var _fallback_mi: MeshInstance3D
var _using_fallback := false
var _fb_wait_frames := 0
var _sphere_tpl: Array = []
var _box_tpl: Array = []
var _marker: MeshInstance3D
var _teleport_ok := false
var _teleport_point := Vector2.ZERO

const BONES := [
	[1, 2], [2, 3], [3, 4], [4, 5],          # wrist + thumb chain
	[1, 6], [6, 7], [7, 8], [8, 9], [9, 10], # index
	[1, 11], [11, 12], [12, 13], [13, 14], [14, 15],  # middle
	[1, 16], [16, 17], [17, 18], [18, 19], [19, 20],  # ring
	[1, 21], [21, 22], [22, 23], [23, 24], [24, 25],  # pinky
	[6, 11], [11, 16], [16, 21],             # knuckle bar
]

func _init() -> void:
	process_priority = -10   # pose/pinch settle before grabbables step (priority 0)

func setup(side: String, origin: XROrigin3D, rig: LocoRig, ctrl_marker: Node3D, ctrl_laser: Node3D) -> void:
	_side = side
	_pointer = side == "right"
	_hand_idx = 1 if _pointer else 0
	_origin = origin
	_rig = rig
	_ctrl_marker = ctrl_marker
	_ctrl_laser = ctrl_laser
	# teleport landing marker: flat ring on the floor, world-parented, hidden unless aiming at a legal point
	_marker = MeshInstance3D.new()
	_marker.name = "TeleportMarker"
	var torus := TorusMesh.new()
	torus.inner_radius = 0.085
	torus.outer_radius = 0.11
	torus.rings = 24
	torus.ring_segments = 6
	_marker.mesh = torus
	var mm := StandardMaterial3D.new()
	mm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mm.albedo_color = Tokens.a(Tokens.HOLO_LINE, 0.8)
	mm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_marker.material_override = mm
	_marker.visible = false   # TorusMesh already lies flat in the XZ plane
	origin.get_parent().add_child(_marker)

## The contract's confirmation channel. Bare hands have no actuator, so buzz()
## becomes a fingertip flash + an Sfx tick — never a silent no-op.
func buzz(duration := 0.03, amplitude := 0.4) -> void:
	_flash = clampf(0.35 + amplitude, 0.0, 1.0)
	var now := Time.get_ticks_msec()
	if now - _last_tick_ms >= 60:
		_last_tick_ms = now
		Sfx.play(self, "tick")
	if duration <= 0.0:
		_flash = 0.0

# ---------------------------------------------------------------- pinch logic

## Pure pinch state machine: feed (tip distance, msec clock); returns 0 = no
## change, 1 = pinch pressed, 2 = pinch released. Hysteresis between the press
## and release thresholds, and a crossing must persist PINCH_DEBOUNCE_MS.
func _pinch_step(dist: float, now: int) -> int:
	var cand := _pinched
	if _pinched:
		cand = dist <= PINCH_RELEASE_M
	else:
		cand = dist < PINCH_PRESS_M
	if cand == _pinched:
		_cand_state = _pinched
		return 0
	if cand != _cand_state:
		_cand_state = cand
		_cand_since = now
		return 0
	if now - _cand_since >= PINCH_DEBOUNCE_MS:
		_pinched = cand
		return 1 if cand else 2
	return 0

# ---------------------------------------------------------------- main loop

func _process(dt: float) -> void:
	if _tracker == null:
		var t := XRServer.get_tracker(StringName(_side + "_hand"))
		if t is XRHandTracker:
			_tracker = t
		else:
			return
	var source: int = _tracker.hand_tracking_source
	var now_active := _tracker.has_tracking_data and source == XRHandTracker.HAND_TRACKING_SOURCE_UNOBSTRUCTED
	if now_active and not _active:
		_activate()
	elif not now_active and _active:
		_deactivate()
	if not _active:
		return
	_update_pose()
	_update_joints(dt)
	# palm-up dwell (chrome toggle) — only while not pinching
	if not _pinched and _palm_up():
		_palm_ms += dt * 1000.0
		if _palm_armed and _palm_ms >= PALM_HOLD_MS:
			_palm_armed = false
			get_tree().call_group("holodeck_main", "toggle_chrome")
			buzz(0.05, 0.5)
	else:
		_palm_ms = 0.0
		if not _palm_up():
			_palm_armed = true
	# pinch edges
	var dist := _smooth_thumb.distance_to(_smooth_index)
	match _pinch_step(dist, Time.get_ticks_msec()):
		1: _on_pinch_press()
		2: _on_pinch_release()
	# grab deadzone: while holding, the reported position is the real palm
	# position with a radial deadzone around the grab anchor (no creep, no jump)
	if _held and is_instance_valid(_held):
		var real := global_position
		var delta := real - _grab_anchor
		var d := delta.length()
		if d <= GRAB_DEADZONE_M:
			global_position = _grab_anchor
		elif d > 0.0001:
			global_position = _grab_anchor + delta * ((d - GRAB_DEADZONE_M) / d)
	# pointer-hand continuous feeds (panel motion, hover, teleport aim)
	if _pointer:
		_pointer_frame()
	# tabletop tap (wrist crossing, ported from hand.gd)
	_tap_cd = maxf(0.0, _tap_cd - dt)
	if _tap_cd <= 0.0 and _tap_prev.y > -5.0:
		var table := get_tree().get_first_node_in_group("holo_table")
		if table and table.tap_at(_tap_prev, _wrist):
			_tap_cd = 0.3
			buzz(0.02, 0.35)
	_tap_prev = _wrist
	# feedback + render upkeep
	if _flash > 0.0:
		_flash = maxf(0.0, _flash - dt * 5.0)
		if _tip_ball:
			_tip_ball.visible = _flash > 0.02
			_tip_ball.global_position = _smooth_index
			_tip_mat.albedo_color = Tokens.a(Tokens.HOLO_CORE, _flash)
	if _using_fallback:
		_build_fallback()
	elif _fb_mesh and _fb_wait_frames >= 0:
		_fb_wait_frames += 1
		if _fb_wait_frames == 45:
			_check_fb_mesh()

func _activate() -> void:
	_active = true
	add_to_group("hand")
	_ensure_render_nodes()
	if _ctrl_marker:
		_ctrl_marker.visible = false
	if _ctrl_laser:
		_ctrl_laser.visible = false
	if not _motion_range_set:
		# via the tree, not the autoload identifier: scripts pulled in as class
		# dependencies (tool scripts) compile before autoloads are in scope
		var xb := get_tree().root.get_node_or_null("XrBoot")
		var iface: Variant = xb.get("interface") if xb else null
		if iface is OpenXRInterface:
			(iface as OpenXRInterface).set_motion_range(_hand_idx, OpenXRInterface.HAND_MOTION_RANGE_UNOBSTRUCTED)
			_motion_range_set = true
	print("[XR] TrackedHand %s active (unobstructed hand tracking)" % _side)

func _deactivate() -> void:
	_active = false
	remove_from_group("hand")
	_cancel_interaction()
	if _fb_mesh:
		_fb_mesh.visible = false
	if _fallback_mi:
		_fallback_mi.visible = false
	if _tip_ball:
		_tip_ball.visible = false
	if _marker:
		_marker.visible = false
	_teleport_ok = false
	if _ctrl_marker:
		_ctrl_marker.visible = true
	if _ctrl_laser:
		_ctrl_laser.visible = true
	print("[XR] TrackedHand %s standing down (source no longer unobstructed)" % _side)

## Tracking lost or controller picked up mid-gesture: end everything cleanly.
func _cancel_interaction() -> void:
	if _held:
		if is_instance_valid(_held):
			_held.end_grab(self)
		_held = null
	if _pressing:
		_pressing = false
		_send_button(_last, false)
		_press_target = null
	if _ptt_held:
		_ptt_held = false
		var v := get_tree().get_first_node_in_group("voice") as VoiceLink
		if v:
			v.ptt_end()
	_pinched = false
	_cand_state = false
	_have_smooth = false
	if _hover_model and is_instance_valid(_hover_model):
		_hover_model.clear_highlight(true)
		if _hover_model.has_method("set_all_hot"):
			_hover_model.set_all_hot(false)
	_hover_model = null

# ---------------------------------------------------------------- tracking

func _update_pose() -> void:
	# aim pose first (XR_FB_hand_tracking_aim): -basis.z is the pointing ray,
	# exactly the semantics hand.gd gets from its aim pose. Palm pose, then the
	# palm joint, are the fallbacks for runtimes without the aim extension.
	var pose := _tracker.get_pose(&"aim")
	if pose and pose.has_tracking_data:
		global_transform = _origin.global_transform * pose.transform
		return
	pose = _tracker.get_pose(&"palm")
	if pose and pose.has_tracking_data:
		global_transform = _origin.global_transform * pose.transform
		return
	var flags: int = _tracker.get_hand_joint_flags(XRHandTracker.HAND_JOINT_PALM)
	if flags & XRHandTracker.HAND_JOINT_FLAG_POSITION_VALID:
		global_transform = _origin.global_transform * _tracker.get_hand_joint_transform(XRHandTracker.HAND_JOINT_PALM)

func _joint_global(j: int) -> Vector3:
	return _origin.global_transform * _tracker.get_hand_joint_transform(j).origin

func _update_joints(dt: float) -> void:
	_wrist = _joint_global(XRHandTracker.HAND_JOINT_WRIST)
	var thumb := _joint_global(XRHandTracker.HAND_JOINT_THUMB_TIP)
	var index := _joint_global(XRHandTracker.HAND_JOINT_INDEX_FINGER_TIP)
	if not _have_smooth:
		_smooth_thumb = thumb
		_smooth_index = index
		_have_smooth = true
		return
	var k := 1.0 - exp(-dt / JOINT_SMOOTH_TAU) if dt > 0.0 else 1.0
	_smooth_thumb = _smooth_thumb.lerp(thumb, k)
	_smooth_index = _smooth_index.lerp(index, k)

func _palm_up() -> bool:
	var wrist := _joint_global(XRHandTracker.HAND_JOINT_WRIST)
	var a := _joint_global(XRHandTracker.HAND_JOINT_INDEX_FINGER_METACARPAL) - wrist
	var b := _joint_global(XRHandTracker.HAND_JOINT_PINKY_FINGER_METACARPAL) - wrist
	var n := a.cross(b)
	if n.length() < 0.000001:
		return false
	n = n.normalized()
	var sign := 1.0 if _pointer else -1.0   # mirrored anatomy: right palm-up => n.y > 0, left => n.y < 0
	return sign * n.y > PALM_UP_DOT

# ---------------------------------------------------------------- pinch actions

func _on_pinch_press() -> void:
	get_tree().call_group("holodeck_main", "_on_any_controller_button", "pinch")
	if _pointer:
		# teleport first: the marker is on the floor and the user can see it —
		# pinching now means "go there", not "talk" or "grab".
		if _teleport_ok:
			_do_teleport()
			return
		var hit = _hit()
		var parked: Node = _hover_model if _hover_model and is_instance_valid(_hover_model) and _hover_model.is_parked() else null
		if hit == null and parked != null:
			get_tree().get_first_node_in_group("cad_bench").select(parked)
			buzz(0.04, 0.45)
			return
		if hit != null:
			_pressing = true
			_press_target = _pointer_target
			_send_button(Vector2(hit.x, hit.y), true)
			buzz(0.015, 0.25)
			return
		if _measure_click():
			buzz(0.02, 0.4)
			return
	if _grab_nearest():
		return
	# free-space pinch = push-to-talk (left primary; right when it hit nothing)
	var v := get_tree().get_first_node_in_group("voice") as VoiceLink
	if v:
		_ptt_held = true
		v.ptt_begin()

func _on_pinch_release() -> void:
	if _held:
		if is_instance_valid(_held):
			_held.end_grab(self)
		_held = null
	elif _pressing:
		_pressing = false
		_send_button(_last, false)
		_press_target = null
	elif _ptt_held:
		_ptt_held = false
		var v := get_tree().get_first_node_in_group("voice") as VoiceLink
		if v:
			v.ptt_end()

func _grab_nearest() -> bool:
	var best: Node = null
	var best_d := INF
	for m in get_tree().get_nodes_in_group("grabbable"):
		if m.can_grab(self):
			var d: float = global_position.distance_to(m.global_transform * m.center_local)
			if d < best_d:
				best_d = d
				best = m
	if best:
		_held = best
		_grab_anchor = global_position
		best.begin_grab(self)
		return true
	return false

func _measure_click() -> bool:
	var bench := get_tree().get_first_node_in_group("cad_bench")
	if bench and bench.has_method("measure_armed") and bench.measure_armed():
		return bench.measure_pick(global_position, -global_basis.z)
	return false

func _do_teleport() -> void:
	var target := _teleport_point
	_teleport_ok = false
	_marker.visible = false
	if _rig and _rig.has_method("teleport_to"):
		if _rig.get("_blink"):
			(_rig.get("_blink") as Blink).blink(func() -> void: _rig.teleport_to(target))
		else:
			_rig.teleport_to(target)
	buzz(0.04, 0.5)

# ---------------------------------------------------------------- pointer frame

func _pointer_frame() -> void:
	# teleport aim: only while free (not pinching, holding, or pressing)
	if not _pinched and _held == null and not _pressing:
		_update_teleport_aim()
	else:
		_teleport_ok = false
		_marker.visible = false
	# panel motion feed + hover, mirroring hand.gd's pointer behaviour
	var hit = _hit()
	_update_hover(hit == null)
	if hit != null:
		var pos := Vector2(hit.x, hit.y)
		var ev := InputEventMouseMotion.new()
		ev.position = pos
		ev.global_position = pos
		ev.relative = pos - _last
		ev.button_mask = MOUSE_BUTTON_MASK_LEFT if _pressing else 0
		if _pointer_target and is_instance_valid(_pointer_target):
			_pointer_target.push(ev)
		_last = pos

func _update_teleport_aim() -> void:
	_teleport_ok = false
	_marker.visible = false
	if _rig == null:
		return
	var dir := -global_basis.z
	if dir.y >= -TELEPORT_MIN_DOWN:
		return
	var t := -global_position.y / dir.y
	if t < TELEPORT_MIN_DIST or t > TELEPORT_MAX_DIST:
		return
	var hit := global_position + dir * t
	var resolved: Variant = _rig.teleport_target(Vector2(hit.x, hit.z))
	if resolved == null:
		return
	_teleport_point = resolved
	_teleport_ok = true
	_marker.global_position = Vector3(_teleport_point.x, 0.012, _teleport_point.y)
	_marker.visible = true

func _hit() -> Variant:
	_pointer_target = null
	var best_hit: Variant = null
	var best_dist := INF
	for grp in ["ui_panel", "tv_panel"]:
		var panel: Node = get_tree().get_first_node_in_group(grp)
		if panel and panel.has_method("pick"):
			var h: Variant = panel.pick(global_position, -global_basis.z)
			if h != null and float(h.z) < best_dist:
				best_dist = float(h.z)
				best_hit = h
				_pointer_target = panel
	return best_hit

func _send_button(pos: Vector2, down: bool) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = down
	ev.position = pos
	ev.global_position = pos
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	var target: Node = _press_target if (_press_target and is_instance_valid(_press_target)) else _pointer_target
	if target == null:
		target = get_tree().get_first_node_in_group("ui_panel")
	if target:
		target.push(ev)

## Hover affordance, mirroring hand.gd: a parked model under the ray glows as
## one selectable object; an on-stage model names the part under the ray.
func _update_hover(active: bool) -> void:
	var found: Node = null
	var part: MeshInstance3D = null
	if active:
		var best := INF
		for m in get_tree().get_nodes_in_group("grabbable"):
			if not m.has_method("pick_part"):
				continue
			var p: MeshInstance3D = m.pick_part(global_position, -global_basis.z)
			if p:
				var d := global_position.distance_to(p.global_position)
				if d < best:
					best = d
					found = m
					part = p
	if _hover_model and _hover_model != found and is_instance_valid(_hover_model):
		_hover_model.clear_highlight(true)
		if _hover_model.has_method("set_all_hot"):
			_hover_model.set_all_hot(false)
	_hover_model = found
	if found:
		if found.has_method("is_parked") and found.is_parked():
			found.set_all_hot(true)
		else:
			found.highlight_part(part)

# ---------------------------------------------------------------- rendering

func _hand_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Tokens.TITANIUM.lightened(0.3)
	m.metallic = 0.55
	m.roughness = 0.42
	m.emission_enabled = true
	m.emission = Tokens.HOLO_DEEP
	m.emission_energy_multiplier = 0.35
	return m

func _ensure_render_nodes() -> void:
	if _fb_mesh:
		_fb_mesh.visible = not _using_fallback
		if _fallback_mi:
			_fallback_mi.visible = _using_fallback
		return
	# runtime hand mesh (preferred): the Quest's own skinned mesh of the user's hand
	_fb_mesh = OpenXRFbHandTrackingMesh.new()
	_fb_mesh.name = "FbHandMesh" + _side.capitalize()
	_fb_mesh.set_hand(_hand_idx)
	_fb_mesh.set_material(_hand_material())
	_fb_mesh.visible = true
	_origin.add_child(_fb_mesh)
	_fb_wait_frames = 0
	# fingertip flash ball (buzz feedback) — origin-parented, positioned per frame
	_tip_ball = MeshInstance3D.new()
	var ball := SphereMesh.new()
	ball.radius = 0.009
	ball.height = 0.018
	ball.radial_segments = 12
	ball.rings = 6
	_tip_ball.mesh = ball
	_tip_mat = StandardMaterial3D.new()
	_tip_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_tip_mat.albedo_color = Tokens.a(Tokens.HOLO_CORE, 0.0)
	_tip_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_tip_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_tip_ball.material_override = _tip_mat
	_tip_ball.visible = false
	_origin.add_child(_tip_ball)

func _check_fb_mesh() -> void:
	# 45 active frames in, the runtime mesh must exist; if it never materialised
	# on this device runtime, switch to the joint-built merged mesh for good.
	_fb_wait_frames = -1
	var mi := _fb_mesh.get_mesh_instance()
	if mi and mi.mesh:
		return
	_using_fallback = true
	_fb_mesh.visible = false
	_fallback_mi = MeshInstance3D.new()
	_fallback_mi.name = "FallbackHandMesh" + _side.capitalize()
	_fallback_mi.material_override = _hand_material()
	_origin.add_child(_fallback_mi)
	push_warning("TrackedHand %s: runtime hand mesh unavailable, using joint-built fallback" % _side)

## Fallback render path (brief §3, path 3): all 26 joint spheres + bone boxes
## merged into ONE ArrayMesh per hand, rebuilt per frame in origin space.
func _build_fallback() -> void:
	if _sphere_tpl.is_empty():
		var sm := SphereMesh.new()
		sm.radius = 1.0
		sm.height = 2.0
		sm.radial_segments = 8
		sm.rings = 4
		_sphere_tpl = sm.get_mesh_arrays()
		var bm := BoxMesh.new()
		bm.size = Vector3.ONE
		_box_tpl = bm.get_mesh_arrays()
	var joints: Array[Vector3] = []
	joints.resize(26)
	for j in 26:
		joints[j] = _tracker.get_hand_joint_transform(j).origin
	var verts: PackedVector3Array = []
	var normals: PackedVector3Array = []
	var idx: PackedInt32Array = []
	for j in 26:
		var r: float = _tracker.get_hand_joint_radius(j)
		if r <= 0.0:
			r = 0.011
		_append_part(_sphere_tpl, Transform3D(Basis.from_scale(Vector3.ONE * r), joints[j]), verts, normals, idx)
	for pair in BONES:
		var a: Vector3 = joints[pair[0]]
		var b: Vector3 = joints[pair[1]]
		var mid := (a + b) * 0.5
		var dir := b - a
		var len := dir.length()
		if len < 0.0001:
			continue
		var up := Vector3.UP if absf(dir.normalized().y) < 0.9 else Vector3.RIGHT
		var basis := Basis.looking_at(dir / len, up)   # -Z along the bone
		var ra: float = _tracker.get_hand_joint_radius(pair[0])
		var rb: float = _tracker.get_hand_joint_radius(pair[1])
		var rad := maxf(minf(ra if ra > 0.0 else 0.011, rb if rb > 0.0 else 0.011) * 0.85, 0.004)
		basis = basis * Basis.from_scale(Vector3(rad, rad, len))
		_append_part(_box_tpl, Transform3D(basis, mid), verts, normals, idx)
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_fallback_mi.mesh = mesh

func _append_part(tpl: Array, xf: Transform3D, verts: PackedVector3Array, normals: PackedVector3Array, idx: PackedInt32Array) -> void:
	var tv: PackedVector3Array = tpl[Mesh.ARRAY_VERTEX]
	var tn: PackedVector3Array = tpl[Mesh.ARRAY_NORMAL]
	var ti: PackedInt32Array = tpl[Mesh.ARRAY_INDEX]
	var base := verts.size()
	var nxf := xf.basis.inverse().transposed()
	for i in tv.size():
		verts.append(xf * tv[i])
		normals.append((nxf * tn[i]).normalized())
	for i in ti.size():
		idx.append(base + ti[i])
