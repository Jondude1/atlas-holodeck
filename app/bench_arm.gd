class_name BenchArm
extends Node3D
## Jon 2026-11-30: the bench display arm is now Jon's Fletcher 6DOF design — the SolidCraft
## model built by the MacBook Claude (STEP -> 8-part GLB in cad-jobs/fletcher-6dof-arm).
## It replaces the R3-11 procedural RobotArm at the same spot on the right workbench.
## The GLB's parts share the model origin (no joint pivots), so it presents as a static
## display piece: a barely-there idle sway, and the old arm's poke contract is kept —
## poke() (or a hand coming close) makes it droop in a "sulk" for 2.2 s and buzz the hand.
## Rigging the real joints is a separate job if Jon asks for it.

const GLB_PATH := "res://models/fletcher_arm.glb"
const MODEL_SCALE := 1.9

var _model: Node3D
var _cur_name := "idle"
var _poke_cd := 0.0
var _sulk_t := -1.0
var _t := 0.0

func _ready() -> void:
	var packed := load(GLB_PATH) as PackedScene
	if packed == null:
		push_warning("BenchArm: could not load " + GLB_PATH)
		return
	_model = packed.instantiate() as Node3D
	_model.rotation.y = PI
	_model.scale = Vector3.ONE * MODEL_SCALE
	add_child(_model)
	var body := StandardMaterial3D.new()
	body.albedo_color = Color(0.42, 0.46, 0.52)
	body.metallic = 0.7
	body.roughness = 0.35
	body.emission_enabled = true
	body.emission = Color(0.22, 0.48, 0.62)
	body.emission_energy_multiplier = 0.35
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.20, 0.22, 0.26)
	dark.metallic = 0.7
	dark.roughness = 0.45
	dark.emission_enabled = true
	dark.emission = Color(0.22, 0.48, 0.62)
	dark.emission_energy_multiplier = 0.18
	var accent := StandardMaterial3D.new()
	accent.albedo_color = Color(0.10, 0.15, 0.19)
	accent.metallic = 0.6
	accent.roughness = 0.35
	accent.emission_enabled = true
	accent.emission = Color(0.35, 0.85, 1.0)
	accent.emission_energy_multiplier = 0.55
	_dress(_model, body, dark, accent)

func _dress(n: Node, body: Material, dark: Material, accent: Material) -> void:
	if n is MeshInstance3D:
		var mi := n as MeshInstance3D
		var mat := body
		if n.name == "Base" or n.name == "ControlBox":
			mat = dark
		elif n.name == "SensorHead":
			mat = accent
		if mi.mesh:
			for s in mi.mesh.get_surface_count():
				mi.set_surface_override_material(s, mat)
	for c in n.get_children():
		_dress(c, body, dark, accent)

func poke(hand: Node3D = null) -> void:
	if _poke_cd > 0.0 or _cur_name == "sulk":
		return
	_poke_cd = 6.0
	_cur_name = "sulk"
	_sulk_t = 0.0
	if hand and hand.has_method("buzz"):
		hand.buzz(0.03, 0.4)

func _process(delta: float) -> void:
	_t += delta
	if _poke_cd > 0.0:
		_poke_cd -= delta
	if _model == null:
		return
	if _cur_name == "sulk":
		_sulk_t += delta
		var k := 0.0
		if _sulk_t < 0.4:
			k = _sulk_t / 0.4
		elif _sulk_t < 1.6:
			k = 1.0
		elif _sulk_t < 2.2:
			k = 1.0 - (_sulk_t - 1.6) / 0.6
		else:
			_cur_name = "idle"
			_sulk_t = -1.0
		_model.rotation.z = deg_to_rad(3.5) * k
		_model.position.y = -0.012 * k
	else:
		_model.rotation.y = PI + deg_to_rad(1.0) * sin(_t * 0.45)
		_model.rotation.z = 0.0
		_model.position.y = 0.0
		for h in get_tree().get_nodes_in_group("hand"):
			if (h as Node3D).global_position.distance_to(global_position + Vector3(0, 0.3, 0)) < 0.32:
				poke(h as Node3D)
				break
