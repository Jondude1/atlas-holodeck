extends SceneTree
## Hand-tracking proof (NOT shipped) — the headless-provable half of
## BRIEF-hand-tracking §5: the pinch state machine against synthetic tip
## distances (hysteresis + debounce), teleport validation against the rig's
## AREAS/BLOCKS/PADS, the height-aware head-in-geometry test, and that the
## TrackedHand proxies sit inert (out of group "hand") with no XR runtime.
## Device-only and NOT proven here: runtime support, joint fidelity, pinch feel.
## Run: godot --headless --path app --script ../tools/hand_tracking_test.gd
var _fails := 0

func _check(cond: bool, label: String) -> void:
	print(("  ok  " if cond else "FAIL  ") + label)
	if not cond:
		_fails += 1

func _initialize() -> void:
	_run()

func _run() -> void:
	# ---- pinch state machine (synthetic distances, msec clock) -------------
	var th := TrackedHand.new()
	_check(th._pinch_step(0.050, 0) == 0 and th._pinch_step(0.050, 40) == 0, "open hand: no press")
	_check(th._pinch_step(0.010, 100) == 0, "pinch crossing starts the debounce, no instant press")
	_check(th._pinch_step(0.010, 120) == 0, "20 ms in: still debouncing")
	_check(th._pinch_step(0.010, 150) == 1, "50 ms held: press commits")
	_check(th._pinch_step(0.022, 200) == 0 and th._pinch_step(0.022, 300) == 0, "between thresholds: hysteresis holds the pinch")
	_check(th._pinch_step(0.040, 400) == 0, "release crossing starts the debounce")
	_check(th._pinch_step(0.040, 430) == 0, "30 ms in: still debouncing")
	_check(th._pinch_step(0.040, 450) == 2, "50 ms held open: release commits")
	var flick := 0
	for i in 20:
		flick += th._pinch_step(0.010 if i % 2 == 0 else 0.050, 1000 + i * 20)
	_check(flick == 0, "20 Hz flicker across the threshold never commits a press")
	_check(th._pinch_step(0.0181, 2000) == 0 and th._pinch_step(0.0181, 2100) == 0, "1.81 cm apart: above press threshold, no press")
	_check(th._pinch_step(0.0179, 2200) == 0 and th._pinch_step(0.0179, 2260) == 1, "1.79 cm apart: press commits after debounce")
	th.free()

	# ---- scene: proxies inert without a runtime -----------------------------
	var main: Node = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	main.call("_skip_boot")
	var left: Node = main.get_node("XROrigin3D/TrackedHandLeft")
	var right: Node = main.get_node("XROrigin3D/TrackedHandRight")
	_check(left != null and right != null, "both TrackedHand proxies exist")
	_check(not left.is_in_group("hand") and not right.is_in_group("hand"), "proxies stay out of group \"hand\" with no XR runtime")
	_check(main.get_node_or_null("XROrigin3D/XRCamera3D/Blink") != null, "blink quad is on the XR camera")

	# ---- teleport + walking rules on the real rig ---------------------------
	var rig: Node = main.get_node("LocoRig")
	var origin: Node3D = main.get_node("XROrigin3D")
	var cam: Node3D = main.get_node("XROrigin3D/XRCamera3D")
	origin.global_position = Vector3.ZERO
	cam.position = Vector3(0.3, 1.6, 0.2)
	_check(rig.can_stand(Vector2(0, 0.5)), "can_stand: open floor")
	_check(not rig.can_stand(Vector2(0, -1.55)), "can_stand: table centre refused")
	_check(rig.can_stand(Vector2(0, -5.0)), "can_stand: doorway")
	_check(rig.can_stand(Vector2(0, -8.0)), "can_stand: terrace")
	_check(not rig.can_stand(Vector2(5, 0)), "can_stand: outside the room refused")
	_check(not rig.can_stand(Vector2(2.5, -4.3)), "can_stand: suit pad refused")
	_check(rig.teleport_target(Vector2(0, -1.55)) == null, "teleport: aim at the table has no landing")
	var door: Variant = rig.teleport_target(Vector2(0, -5.0))
	_check(door != null and (door as Vector2).distance_to(Vector2(0, -5.0)) < 0.001, "teleport: doorway lands as aimed")
	var slid: Variant = rig.teleport_target(Vector2(1.50, -1.55))
	_check(slid != null and absf((slid as Vector2).x - 1.55) < 0.01, "teleport: 5 cm inside the table edge slides out to it")
	rig.teleport_to(Vector2(1.0, -5.0))
	_check((rig.head_xz() as Vector2).distance_to(Vector2(1.0, -5.0)) < 0.01, "teleport_to moves the head to the landing point")

	# ---- head-in-geometry fade logic ----------------------------------------
	origin.global_position = Vector3.ZERO
	cam.position = Vector3(0, 1.5, -1.55)
	_check(not rig.head_blocked(), "leaning over the table (head above its top) does not fade")
	cam.position = Vector3(0, 0.8, -1.55)
	_check(rig.head_blocked(), "head inside the table volume fades")
	cam.position = Vector3(2.5, 1.0, -4.3)
	_check(rig.head_blocked(), "head inside a suit pad volume fades")
	cam.position = Vector3(2.5, 1.95, -4.3)
	_check(not rig.head_blocked(), "head above the suits does not fade")
	cam.position = Vector3(0, 0.8, 0.5)
	_check(not rig.head_blocked(), "ducking in open floor does not fade")

	print("HAND_TRACKING_TEST ", "PASS" if _fails == 0 else "FAIL (%d)" % _fails)
	quit(0 if _fails == 0 else 1)
