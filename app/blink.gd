class_name Blink
extends MeshInstance3D
## Full-screen black fade attached to the XR camera (Phase: hand tracking).
## The app had no camera fade before this — boot fade is per-material. Two
## independent levels combine: a HOLD level (head inside geometry while
## physically walking — rig.gd drives it) and a BLINK level (teleport: fade
## out ~60 ms, origin shifts at full black, fade back; ~120 ms total).
## Alpha 0 keeps the node invisible, so it costs no draw call at rest.

const FADE_RATE := 17.0        # alpha units per second toward a target (~60 ms to full; blink ≈ 120 ms round trip)

var _mat: StandardMaterial3D
var _hold := 0.0
var _hold_target := 0.0
var _blink_level := 0.0
var _blink_target := 0.0
var _mid: Callable
var _mid_pending := false

func _ready() -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2(2.0, 2.0)
	mesh = quad
	position = Vector3(0, 0, -0.08)   # just in front of the lenses; parent is the camera
	_mat = StandardMaterial3D.new()
	_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat.albedo_color = Color(0, 0, 0, 0)
	_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_mat.render_priority = 10
	material_override = _mat
	visible = false
	set_process(true)

## Persistent fade level 0..1 (head-in-geometry). Eased toward, never snapped.
func set_hold(v: float) -> void:
	_hold_target = clampf(v, 0.0, 1.0)

func hold_level() -> float:
	return _hold

## Fade to black, run `mid` at full black (the teleport origin shift), fade back.
func blink(mid: Callable) -> void:
	if _mid_pending:
		return
	_mid = mid
	_mid_pending = true
	_blink_target = 1.0

func _process(dt: float) -> void:
	var step := FADE_RATE * dt
	_hold = move_toward(_hold, _hold_target, step)
	_blink_level = move_toward(_blink_level, _blink_target, step)
	if _mid_pending and _blink_target >= 1.0 and _blink_level >= 0.999:
		_mid_pending = false
		_blink_target = 0.0
		if _mid.is_valid():
			_mid.call()
	var a := maxf(_hold, _blink_level)
	visible = a > 0.003
	if visible:
		_mat.albedo_color = Color(0, 0, 0, a)
