extends Node3D
## Boots OpenXR; if no HMD/runtime is available, falls back to a plain camera so the
## scene still loads and renders (desktop / headless validation). Then runs the boot
## sequence (SPEC §2.6): black -> ring draws in -> arc fills -> pulse -> room/table fade up
## -> greeting, panel reveal, model materializes.

const RING_DISTANCE := 1.3

@onready var _fallback: Camera3D = $FallbackCamera
@onready var _table: Node3D = $HoloTable
@onready var _model: Node3D = $HoloTable/TestBracket
@onready var _panel: Node3D = $UIPanel
@onready var _room: Room = $Room
@onready var _hud: Hud = $Hud

var _voice: VoiceLink
var _bench: CadBench
var _vista: VistaDeck
var _tv: TvPanel
var _chrome := true

## The floating panel + HUD dials: hidden by default so the room stays a clean space.
## Left-hand Y summons or dismisses them; a confirmation card summons them itself,
## because a question you cannot see is a question you cannot answer.
func toggle_chrome() -> void:
	_chrome = not _chrome
	_apply_chrome()

func show_chrome() -> void:
	_chrome = true
	_apply_chrome()

func _apply_chrome() -> void:
	_hud.set_chrome(_chrome)
	_panel.visible = _chrome

var _xr_ok := false
var _ring_mat: ShaderMaterial
var _ring: MeshInstance3D

## Round 2 (R2-8): the boot ring sequence is skippable — any controller
## button press jumps to the normal completion path (materialize +
## greeting still happen). _boot_finished guards against double-running
## the completion when the killed tweens' coroutine is abandoned.
var _booting := false
var _boot_finished := false
var _boot_tweens: Array[Tween] = []

func _ready() -> void:
	add_to_group("holodeck_main")
	add_child(Sfx.new())
	_apply_tokens()
	# XR startup lives in the XrBoot autoload (retries ~5 s, logs session signals, and
	# arbitrates cameras). If it hasn't come up yet we run on the fallback camera and
	# switch over if a retry succeeds.
	_xr_ok = XrBoot.ready_ok
	if not _xr_ok:
		push_warning("OpenXR unavailable - using fallback camera")
		_fallback.current = true
		_fallback.look_at($HoloTable.global_position + Vector3.UP * 1.0)
		for hp in ["XROrigin3D/LeftHand/Marker", "XROrigin3D/RightHand/Marker", "XROrigin3D/RightHand/Laser"]:
			var hn := get_node_or_null(hp) as Node3D
			if hn:
				hn.visible = false
		if not XrBoot.gave_up:
			XrBoot.xr_started.connect(_on_xr_started, CONNECT_ONE_SHOT)
	_voice = VoiceLink.new()
	_voice.name = "Voice"
	add_child(_voice)
	_voice.attach_speaker(_panel)
	_panel.bind_voice(_voice)
	_hud.bind_voice(_voice)
	_bench = CadBench.new()
	_bench.name = "CadBench"
	add_child(_bench)
	_bundled_demo_swap()
	_bench.setup(_table, _model, _panel, _hud, _voice)
	_bench.bind_presence(_room.presence())
	# R6-2: the wall widgets (movable readouts/pictures on the side walls)
	var widgets := WallWidgets.new()
	widgets.name = "WallWidgets"
	add_child(widgets)
	widgets.build(_bench)
	# R7-1: resizable, placeable Jellyfin TV wall panel (default FRONT wall, behind spawn)
	_tv = TvPanel.new()
	_tv.name = "TvPanel"
	add_child(_tv)
	_tv.build()
	_panel.bind_tv(_tv)
	# Round 5: the world outside the open wall — resident vistas, mood bound to the
	# Environment + the table's light rig; the panel's VIEW button cycles them.
	_vista = VistaDeck.new()
	_vista.name = "VistaDeck"
	add_child(_vista)
	_vista.rotation.y = -PI / 2.0   # R6: the deck was built facing the old left opening; the opening is on the back wall now
	_vista.bind($WorldEnvironment.environment, _table.mood_lights(), _room.spill_material())
	_panel.bind_vista(_vista)
	# Round 5B: the locomotion rig owns the XR origin (stick move + snap turn, clamped
	# to the room/doorway/terrace). Inert without controllers; never touches the fallback cam.
	var rig := LocoRig.new()
	rig.name = "LocoRig"
	add_child(rig)
	rig.setup($XROrigin3D, $XROrigin3D/XRCamera3D, $XROrigin3D/LeftHand, $XROrigin3D/RightHand)
	# Hand tracking (BRIEF-hand-tracking): a camera blink quad (teleport fade +
	# head-in-geometry fade for physical walking), and one TrackedHand proxy per
	# side. The proxies stay inert until the runtime reports bare-hand tracking;
	# the controllers keep working and take over when picked up.
	var blink := Blink.new()
	blink.name = "Blink"
	$XROrigin3D/XRCamera3D.add_child(blink)
	rig.bind_blink(blink)
	for side in ["left", "right"]:
		var th := TrackedHand.new()
		th.name = "TrackedHand" + side.capitalize()
		$XROrigin3D.add_child(th)
		var ctrl: Node3D = $XROrigin3D/LeftHand if side == "left" else $XROrigin3D/RightHand
		th.setup(side, $XROrigin3D, rig, ctrl.get_node_or_null("Marker"), ctrl.get_node_or_null("Laser"))
	var print_flow := PrintFlow.new()          # confirmation-gated send-to-print (dry run only in this build)
	print_flow.name = "PrintFlow"
	add_child(print_flow)
	print_flow.bind_voice(_voice)
	_panel.bind_print(print_flow)
	_bench.bind_print(print_flow)
	_table.set_link("LINK — LOCAL (XR)" if _xr_ok else "LINK — FALLBACK")
	_table.set_parts(_model.part_names().size())
	_table.set_dims(_model.dims_text())
	_boot()

func _on_xr_started() -> void:
	_xr_ok = true
	_fallback.current = false
	for hp in ["XROrigin3D/LeftHand/Marker", "XROrigin3D/RightHand/Marker", "XROrigin3D/RightHand/Laser"]:
		var hn := get_node_or_null(hp) as Node3D
		if hn:
			hn.visible = true
	_table.set_link("LINK — LOCAL (XR)")

## Colours come from Tokens only; the scene file carries geometry, not colour.
func _apply_tokens() -> void:
	var env: Environment = $WorldEnvironment.environment
	# Static procedural sky: never seen (the room hides it), exists so metals/floor reflect a
	# readable neutral-charcoal horizon instead of a bright blue wash or crushed black.
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.22, 0.23, 0.25)
	sky_mat.sky_horizon_color = Color(0.46, 0.48, 0.51)
	sky_mat.ground_horizon_color = Color(0.38, 0.40, 0.43)
	sky_mat.ground_bottom_color = Color(0.12, 0.13, 0.15)
	var sky := Sky.new()
	sky.sky_material = sky_mat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.ambient_light_energy = 0.46
	env.fog_enabled = true
	env.fog_light_color = Color(0.14, 0.15, 0.17)
	env.fog_light_energy = 0.55
	env.fog_density = 0.006
	env.fog_sky_affect = 0.0
	_room.build(Vector2($HoloTable.position.x, $HoloTable.position.z))
	_hud.build(_model, _table)
	var laser := StandardMaterial3D.new()
	laser.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	laser.albedo_color = Tokens.HOLO_LINE
	for path in ["XROrigin3D/LeftHand/Marker", "XROrigin3D/RightHand/Marker", "XROrigin3D/RightHand/Laser"]:
		get_node(path).material_override = laser

func _tween(setter: Callable, from: float, to: float, dur: float,
		trans := Tween.TRANS_CUBIC, ease_type := Tween.EASE_OUT) -> Signal:
	var tw := create_tween()
	tw.tween_method(setter, from, to, dur).set_trans(trans).set_ease(ease_type)
	if _booting:
		_boot_tweens.append(tw)
	return tw.finished

func _skip_boot() -> void:
	if not _booting or _boot_finished:
		return
	for tw in _boot_tweens:
		if tw and tw.is_valid():
			tw.kill()
	_boot_tweens.clear()
	# Final visual state of the ring sequence, then the normal path.
	_set_ring(1.0, &"reveal")
	_set_ring(1.0, &"progress")
	_set_ring(0.0, &"pulse")
	_set_ring(0.0, &"fade")
	_set_fade(1.0)
	if _ring:
		_ring.queue_free()
		_ring = null
	print("boot skipped by input")
	_finish_boot()

func _finish_boot() -> void:
	if _boot_finished:
		return
	_boot_finished = true
	Sfx.start_hum(self)
	_chrome = false   # clean space by default (Jon, 2026-11-24): panel + dials summon on demand
	_apply_chrome()
	_booting = false
	_on_boot_complete()

func _on_any_controller_button(_name: String) -> void:
	if _booting:
		_skip_boot()

func _input(event: InputEvent) -> void:
	# Desktop/headless convenience: a physical key also skips.
	if _booting and event is InputEventKey and (event as InputEventKey).pressed:
		_skip_boot()

func _set_ring(v: float, param: StringName) -> void:
	_ring_mat.set_shader_parameter(param, v)

## Iterate round 5 (P5): the boot fade is a cascade, not one uniform ramp —
## the North Star room powers up in layers: shell and ceiling bars first,
## then the table (and with it the 3-light rig, whose energy table.set_fade
## drives), then the HUD dials last and lightest. boot_phases maps the
## single boot progress v to (room, table, hud) phases through overlapping
## smoothstep windows. Endpoints are exact (v=0 -> all 0, v=1 -> all 1), so
## the skip path and the resting state are unchanged; duration stays 1.5 s.
static func boot_phases(v: float) -> Vector3:
	return Vector3(
			smoothstep(0.0, 0.55, v),
			smoothstep(0.30, 0.85, v),
			smoothstep(0.65, 1.0, v))

func _set_fade(v: float) -> void:
	var p := boot_phases(v)
	_room.set_fade(p.x)
	_hud.set_fade(p.z)
	_table.set_fade(p.y)
	_table.scale = Vector3.ONE * lerpf(0.94, 1.0, p.y)

func _boot() -> void:
	_booting = true
	for hand_path in ["XROrigin3D/LeftHand", "XROrigin3D/RightHand"]:
		var c := get_node_or_null(hand_path) as XRController3D
		if c and not c.button_pressed.is_connected(_on_any_controller_button):
			c.button_pressed.connect(_on_any_controller_button)
	_set_fade(0.0)
	_model.hide_all()
	_ring = MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * 0.9
	_ring.mesh = quad
	_ring_mat = Fx.ring_material()
	_ring_mat.set_shader_parameter("reveal", 0.0)
	_ring_mat.set_shader_parameter("progress", 0.0)
	_ring.material_override = _ring_mat
	_ring.position = Vector3(0, 1.6, -RING_DISTANCE)
	add_child(_ring)
	Sfx.play(self, "boot")

	await _tween(_set_ring.bind(&"reveal"), 0.0, 1.0, 0.6)          # draw in
	await _tween(_set_ring.bind(&"progress"), 0.0, 1.0, 1.7,
			Tween.TRANS_SINE, Tween.EASE_IN_OUT)                                          # fill
	await _tween(_set_ring.bind(&"pulse"), 0.0, 1.0, 0.2)           # pulse at 100%
	_tween(_set_ring.bind(&"pulse"), 1.0, 0.0, 0.2)
	_tween(_set_ring.bind(&"fade"), 1.0, 0.0, 0.5)
	await _tween(_set_fade, 0.0, 1.0, 1.5)                                              # room + table up
	if _boot_finished:
		return  # a skip already ran the completion path; the ring is freed there
	_ring.queue_free()
	_finish_boot()

func _on_boot_complete() -> void:
	print("boot complete")
	_check_hub()
	if _tv and _tv.visible:
		_tv.fetch_libraries_if_idle()
	_table.start_motes()
	_room.start_dust()
	_panel.reveal()
	_model.labels_beat.connect(_on_labels_beat, CONNECT_ONE_SHOT)
	await _model.materialize()
	print("materialize complete")
	await _greet()
	_voice.start()  # brief #11: the mic opens only after the recorded lines, so the greeting is never "heard"

## Round 2 (R2-9): hub-driven greeting. If the hub answered the boot
## probe, Atlas greets through the hub's own voice with real context
## (time of day); the recorded clips remain the offline fallback —
## never an error screen, never silence.
func _greet() -> void:
	# The boot probe runs un-awaited; give it a short grace window so a
	# slow-but-alive hub still gets to speak the greeting.
	var waited := 0.0
	while Hub.link == "" and waited < 4.0:
		await get_tree().create_timer(0.25).timeout
		waited += 0.25
	if Hub.base_url != "":
		var hour := int(Time.get_datetime_dict_from_system().get("hour", 12))
		var part := "morning" if hour < 12 else ("afternoon" if hour < 18 else "evening")
		await _voice.say("Good %s, Jon. The holodeck is ready. Hold the left trigger and ask me to make something." % part)
	else:
		await Sfx.play_and_wait(self, "greeting")
	await Sfx.play_and_wait(self, "confirm_render")  # never overlaps the greeting

func _on_labels_beat() -> void:
	_tween(_table.set_readout_alpha, 0.0, 1.0, 0.2)
	_tween(_model.set_tether_alpha, 0.0, 1.0, 0.3)

## Tries the LAN hub first, then the tailnet (Hub.probe). Result only changes the LINK readout and
## Hub.base_url; failure is never an error screen.
func _check_hub() -> void:
	var ok: bool = await Hub.probe(self)
	_table.set_link("LINK — HUB OK · %s" % Hub.link if ok else "LINK — LOCAL ONLY")

## Jon (2026-11-24): the Star Destroyer demos the table, not the bracket. When
## its converted GLB is bundled under res://demo/, it takes the stage spot and
## the bracket retires (hidden, never benched). No bundle -> the bracket, as before.
func _bundled_demo_swap() -> void:
	if not ResourceLoader.exists("res://demo/stardestroyer.glb"):
		return
	var bytes := FileAccess.get_file_as_bytes("res://demo/stardestroyer.glb")
	var f := FileAccess.open("res://demo/stardestroyer.json", FileAccess.READ)
	if bytes.is_empty() or f == null:
		return
	var manifest: Variant = JSON.parse_string(f.get_as_text())
	if not (manifest is Dictionary):
		return
	var m := Node3D.new()
	m.set_script(preload("res://cad_model.gd"))
	m.name = "DemoDestroyer"
	m.setup(bytes, manifest)   # BEFORE add_child: CadModel loads its parts in _ready()
	_table.add_child(m)
	if not m.load_ok:
		m.queue_free()
		return
	m.position = _model.position
	# Centre the part on the table: imported meshes carry a corner origin, unlike
	# the authored bracket — shift so the merged part AABB centres on the table.
	var merged := AABB()
	var first := true
	for p in m.get("_parts"):
		var pa: AABB = (p as MeshInstance3D).global_transform * (p as MeshInstance3D).get_aabb()
		if first:
			merged = pa
			first = false
		else:
			merged = merged.merge(pa)
	if not first:
		var c := merged.get_center()
		m.position.x += _table.global_position.x - c.x
		m.position.z += _table.global_position.z - c.z
	_model.visible = false
	_model = m
