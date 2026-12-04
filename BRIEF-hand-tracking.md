# BRIEF — Hand Tracking (controller-free Holodeck)

Investigation spike, 2026-12-04. No product code changed. Engine facts verified against the
actual binary (`Godot_v4.7.2-stable_linux.x86_64`, ClassDB dump run headless against
`app/project.godot`), not documentation memory. Decisions folded in: locomotion is
**point-and-pinch teleport for distance + room-scale physical walking for nearby movement**
(Jon, 2026-12-04); hands must **occlude and be occluded** (Jon, 2026-12-04); quality bar is
"best achievable on Quest 2" (Jon, 2026-12-04).

---

## 1. Current input architecture — everything the controllers own today

Scene: `app/main.tscn` — `LeftHand`/`RightHand` are `XRController3D` (tracker `left_hand` /
`right_hand`, pose `aim`, script `app/hand.gd`); each has a `Marker` mesh child; the right
hand also has the `Laser` mesh. `LocoRig` is wired in `app/main.gd:100-103`
(`rig.setup(origin, camera, LeftHand, RightHand)`).

### The hand contract (this is the seam the hand-tracking build plugs into)

`app/hand.gd` (extends `XRController3D`):

- Groups: `"hand"` and `"holodeck_hands"` (`hand.gd:22-23`). Group `"hand"` is consumed by
  world actors for proximity: `robot_arm.gd:179` and `bench_arm.gd:98` iterate
  `get_nodes_in_group("hand")` and call `poke(hand)` when a hand comes within 0.3 / 0.32 m.
- `buzz(duration, amplitude)` (`hand.gd:32`) — `trigger_haptic_pulse("haptic", …)`, no-op
  unless `XrBoot.ready_ok`. Called by `grabbable.gd:71` (`begin_grab`), panel pokes, bench
  select, table taps, materialize. **Bare hands have no haptic actuator — every one of these
  confirmations silently dies in hand mode unless replaced (visual/audio).**
- Grabbables only ever ask a hand for three things: membership of group `"grabbable"`
  targets via `can_grab(hand)` (`grabbable.gd:56`, `prop.gd:22` — distance from
  `hand.global_position` to the model centre ≤ `grab_radius` 0.4 m × scale),
  `begin_grab(hand)` / `end_grab(hand)` (`grabbable.gd:71/79`, `prop.gd:25/34`), and
  `hand.buzz()` if present. Two-hand scale/rotate is driven from the two holding hands'
  positions inside `grabbable.gd`'s `step()`. **Any `Node3D` with the right position and a
  `buzz()` satisfies the contract** — nothing requires an `XRController3D`.

### Interaction inventory (all in `hand.gd` unless noted)

| Interaction | Controller source today | Where |
|---|---|---|
| Grab / plane-drag / freehand / two-hand scale-rotate | `grip_click` press+release → `_nearest_grabbable()` → `begin/end_grab` | `hand.gd:37` (`_on_pressed`), release in `_on_released` (`hand.gd:89`) |
| Panel click (UI + TV panel) | Right `trigger_click` with ray on panel: `_hit()` queries groups `ui_panel`/`tv_panel` `pick(origin, -basis.z)`, then synthetic `InputEventMouseButton/Motion` via `panel.push(ev)` | `hand.gd:132` (`_hit`), `_process` motion feed, `_send_button` |
| Bench select (pull parked model to centre) | Right `trigger_click` while ray hovers a parked model (`_update_hover`, `hand.gd:206`) | `hand.gd:37` |
| Tape-measure pin | Right `trigger_click` in measure mode (`_measure_click`, `hand.gd:83`) | `hand.gd:83` |
| PTT (voice) — primary | **Left** `trigger_click` hold (works aimed anywhere) | `hand.gd:37` |
| PTT — secondary | Right `trigger_click` hold aimed off-panel | `hand.gd:37` |
| PTT — alternate | `ax_button` (A/X) hold, either hand | `hand.gd:37/89` |
| Reset model | Left `menu_button` **tap** (< 800 ms) → `cad_bench.reset_active()` | `hand.gd:89` |
| Reset floor | Left `menu_button` **long-press** ≥ `RESET_HOLD_MS` 800 (`hand.gd:15`) → `XrBoot.reset_floor()` (`xr_boot.gd:141`). A panel FIX FLOOR HEIGHT button also exists. | `hand.gd:166` |
| Chrome toggle (summon/dismiss UI) | Left `by_button` (Y) release → `call_group("holodeck_main", "toggle_chrome")` (`main.gd:25`) | `hand.gd:89` |
| Panel list scroll | Either stick Y while that hand's ray is on the panel → wheel events (`_stick_scroll`, `hand.gd:237`); the rig defers via `stick_claimed()` (`hand.gd:150`) | `hand.gd:237`, `rig.gd:81` |
| Tabletop tap (knock) | Hand position crossing the table surface band downward in `_process` (position-only, no button) | `hand.gd:161` |
| Boot skip | Any controller button → `main.gd:191` (`_on_any_controller_button`, connected at `main.gd:227-228`) | `main.gd:224-228` |
| Locomotion | Left stick = smooth move, right stick X = 30° snap turn on the head pivot | `rig.gd:53` (`_process`) |

Action map (`app/openxr_action_map.tres`): `grip_click`, `trigger_click`, `ax_button`,
`by_button`, `menu_button`, `primary` (stick vector), `haptic`, poses `aim`/`grip`/`palm`/
`default`. **Every one of these is controller-sourced. In hand-tracking mode the stick reads
zero and the button signals never fire** (see §2) — `rig.gd` is already inert with no
controllers, and `hand.gd`'s dispatch simply never triggers.

---

## 2. Godot 4.7.2 hand-tracking API — verified from ClassDB

Current state: **nothing is enabled.** `app/project.godot` `[xr]` has only
`openxr/enabled`, `reference_space=1`, refresh 90, foveation 2. The engine default
`xr/openxr/extensions/hand_tracking` is `false`. Export preset
(`app/export_presets.cfg:49-59`): `xr_features/xr_mode=1`, `enable_meta_plugin=true`,
`meta_xr_features/hand_tracking=0` (vendors-plugin tri-state: 0 off / 1 optional /
2 required). The generated manifest (`app/android/build/src/main/AndroidManifest.xml:14`)
currently declares only the GLES `uses-feature` — no hand-tracking feature until the preset
changes (the vendors plugin injects `oculus.software.handtracking` as a `uses-feature`,
`required` following the tri-state; **no runtime permission is involved** — hand tracking is
a headset system setting + app feature declaration, not an Android permission).

### What the engine exposes (all confirmed present in this build)

- **`XRHandTracker`** (extends `XRPositionalTracker`): the `left_hand`/`right_hand` trackers
  *become* this class when the extension is on. 26 joints (`HandJoint`: PALM, WRIST, and
  metacarpal / proximal / intermediate / distal / tip for all five fingers).
  Per joint: `get_hand_joint_transform`, `get_hand_joint_flags` (position/orientation
  valid+tracked bits), `get_hand_joint_radius`, linear + angular velocity.
  Properties: `has_tracking_data`, `hand_tracking_source`
  (`UNKNOWN / UNOBSTRUCTED / CONTROLLER / NOT_TRACKED`) — the app can tell live whether a
  tracker is driven by a real hand or by a held controller.
- **`OpenXRInterface`**: `is_hand_tracking_supported()`, `is_hand_interaction_supported()`,
  `get_hand_joint_position/rotation(hand, joint)`, `get_hand_joint_radius`,
  `get_hand_tracking_source(hand)`, and `set_motion_range()` / `get_motion_range()` with
  `HandMotionRange` = `UNOBSTRUCTED` vs `CONFORM_TO_CONTROLLER` (see §4).
- **Project settings to flip** (all exist, all currently `false`):
  `xr/openxr/extensions/hand_tracking` (core XR_EXT_hand_tracking),
  `…/hand_tracking_unobstructed_data_source`, `…/hand_tracking_controller_data_source`,
  `…/extensions/hand_interaction_profile` (XR_EXT_hand_interaction: pinch = select on the
  hand interaction profile),
  `…/extensions/meta/hand_tracking_aim` (XR_FB_hand_tracking_aim: proper aim pose + pinch
  state surfaced through the standard hand-tracker actions),
  `…/extensions/meta/hand_tracking_mesh` (XR_FB_hand_tracking_mesh),
  `…/extensions/meta/hand_tracking_capsules` (XR_FB_hand_tracking_capsules),
  `…/extensions/meta/simultaneous_hands_and_controllers` (exists; only needed if
  hands+controllers coexistence is ever wanted — not the goal here).
- **`OpenXRHand`** (`Node3D`): `hand`, `hand_skeleton`, `motion_range`, `skeleton_rig`
  (OPENXR / HUMANOID), `bone_update` — drives a `Skeleton3D` from the tracker.
- **`XRHandModifier3D`** (`SkeletonModifier3D`): `hand_tracker` + `bone_update`
  (FULL / ROTATION_ONLY) — same job as a skeleton modifier.
- **`OpenXRFbHandTrackingMesh`** (`Skeleton3D`): `hand`, **`material`** (`set_material()` —
  an override material slot), `use_scale_override` / `scale_override`,
  `get_mesh_instance()`. **The runtime's own skinned hand mesh is available in this engine
  build** — this is the preferred render path (§3, §4).
- **`OpenXRFbHandTrackingCapsulesExtension`**: `get_hand_capsule_count/transform/height/
  radius/joint` — the runtime's per-joint collision capsules (19/hand), for interaction
  volumes if ever needed; not a render path.

Key architectural consequence: the existing `XRController3D` hand nodes keep following the
trackers' aim pose in hand mode (with `hand_tracking_aim`, the aim pose is the hand's aim),
but buttons, sticks and haptics have no hand source. So the clean design is a **parallel
hand-proxy node** (below), not surgery on `hand.gd`.

---

## 3. Occlusion — hands as real geometry in a hologram room

Requirement (Jon): fingers disappear behind the model and the table; hands hide the model
where they pass in front. That means **opaque, depth-writing, lit** hand geometry — the
opposite of the model's materials:

- Both CAD hologram shaders are `render_mode unshaded, blend_mix, cull_disabled,
  depth_draw_never` (`app/holo.gdshader`, `app/holo_mesh.gdshader`). The model never writes
  depth. With an opaque hand in the scene the depth test still resolves correctly both
  ways: hand in front → the hologram fragments behind the hand fail the depth test and the
  hand wins; hand behind → the hologram blends over the fingers with its normal translucent
  fill, which is the desired look. Opaque room geometry (table, benches, suits) already
  writes depth, so hands occlude/are occluded by the room exactly like any solid object.
  **Do not dress the hands in any `Fx` hologram material.**
- Render path, in preference order:
  1. **`OpenXRFbHandTrackingMesh`** — the Quest runtime's own skinned mesh, generated from
     the user's actual hand (size-correct by construction; `scale_override` exists if it
     ever needs a nudge). One `MeshInstance3D` per hand = **+2 draw calls**. Give it an
     opaque `StandardMaterial3D` via `set_material()` (room titanium with a cyan trim tint;
     lit by the existing 3 lights, no new lights).
  2. Fallback if the FB mesh extension is unavailable on the device runtime:
     `OpenXRHand`/`XRHandModifier3D` driving a bundled skinned hand model (+1 call/hand),
     scaled from the wrist→middle-metacarpal joint distance.
  3. Last resort: joint-built geometry (spheres/capsules from the 26 joints, radii from
     `get_hand_joint_radius`) **merged into one `ArrayMesh` per hand** rebuilt per frame
     (+1 call/hand, some CPU). Per-joint individual meshes would be 26 × 2 = **+52 draw
     calls — over budget, never do this.**
- Budget: resting scene is **85 draw calls** (cap ≤ 90, exactly 3 lights). Hands via path 1
  or 2 → **87**. The teleport marker (§5) is +1 while aiming → 88 peak. Fits, with no room
  for per-joint rendering.

---

## 4. QUALITY BAR — "the best hand tracking we can make it"

Non-negotiables for the build, in the plan's own terms:

1. **Full 26-joint fidelity.** Every joint of `XRHandTracker.HandJoint` drives the rendered
   hand — no mitten, no pointer-only fake. The FB runtime mesh (path 1) is skinned from the
   full joint set by the runtime itself; fallbacks must consume all 26 joints too.
2. **Real hand size.** The FB mesh is generated per-user by the runtime, so it matches
   Jon's hand dimensions natively. Fallback paths scale from measured joint distances
   (wrist→middle metacarpal) and per-joint radii — never a fixed one-size hand.
3. **Unobstructed motion range.** Set `OpenXRInterface.set_motion_range(
   HAND_MOTION_RANGE_UNOBSTRUCTED)` (and `OpenXRHand.motion_range` on the render nodes).
   `CONFORM_TO_CONTROLLER` curls the fingers as if gripping an invisible controller — that
   is the approximation mode and is explicitly not acceptable here. Also enable the
   `hand_tracking_unobstructed_data_source` project setting. Quest-side, hand tracking must
   be on in the headset's system settings (and its high-fidelity mode where offered) — the
   app cannot flip that; it is a one-time device setup step for Jon.
4. **Jitter control as first-class tuning knobs** (constants at the top of the hand-proxy
   script, tuned on device):
   - `JOINT_SMOOTH_TAU` — time-constant (s) of exponential smoothing on joint poses used
     for *interaction* (the render mesh follows the runtime skeleton directly; smoothing
     applies to pinch/grab logic so logic jitter ≠ visual jitter).
   - `PINCH_PRESS_M` / `PINCH_RELEASE_M` — thumb-tip↔index-tip distance thresholds with
     **hysteresis** (release strictly larger than press; starting values ≈ 0.018 / 0.028 m,
     tuned on device). Pinch state changes only on threshold crossing, never on a single
     sample: `PINCH_DEBOUNCE_MS` minimum state hold.
   - `GRAB_DEADZONE_M` — while pinched but not yet committed to a drag, hand translation
     below this is ignored, so a resting pinch doesn't creep the model.
   - `REST_ARM` rules — gestures only arm when the tracker reports
     `hand_tracking_source == UNOBSTRUCTED` **and** `has_tracking_data`, the hand is inside
     the tracking volume in front of the user, and (for PTT/teleport) the pinch begins
     *after* the hand enters that state. Hands resting in the lap, at the sides, or leaving
     camera view must produce **no** actions: on `NOT_TRACKED`/source change, any held
     pinch is cancelled cleanly (grab released via `end_grab`, PTT ended) rather than
     stuck on.
5. **Two-hand pinch stability.** `grabbable.gd` already handles two holders (grab order,
   midpoint, `_recapture` on join/leave). The proxies must deliver independent,
   hysteresis-filtered pinch state per hand so scale/rotate doesn't shudder: both pinches
   filtered with the same constants; releasing one pinch degrades to one-hand mode through
   the existing `end_grab` path — no special-case code in the grabbable.
6. **Frame rate.** App renders at 90 Hz (`project.godot`: `openxr/display_refresh_rate=
   90.0`). Runtime hand-joint updates arrive at the runtime's own tracking cadence, which
   can be lower than the render rate — smoothing/filtering must be **time-based**
   (`delta`-scaled), never per-frame constants, and some rendered frames will reuse the
   previous joint sample. Cost of the chosen path is small: 2 skinned meshes and 52 joint
   reads/frame. The DIY merged-mesh fallback is the only path with real CPU cost and is
   another reason it's last resort.

### Honest bounds on Quest 2 (state these to Jon, don't oversell)

- Tracking is **camera-based** (four monochrome headset cameras). Fingers occlude each
  other; a pinch viewed edge-on is estimated, not measured. Expect centimetre-scale jitter
  at arm's length — hysteresis hides it from the *logic*, not from physics.
- **No tracking outside the camera frustum**: hands at the sides, behind, or too close to
  the face report `NOT_TRACKED`. Any design that requires always-on hand state is dead on
  arrival; everything must be moment-to-moment opt-in (pinch to act).
- Poor light degrades or kills tracking. There are **no haptics** on bare hands — `buzz()`
  confirmations must be replaced with visual (marker flash, part highlight) and audio
  (existing `Sfx` ticks) feedback.
- The runtime mesh + joint fidelity are whatever the Quest system software provides; the
  app cannot exceed it. "Best" here means: unobstructed range, runtime mesh, full joints,
  disciplined filtering — not parity with a controller's deterministic buttons.

---

## 5. Phased build plan

### Phase 0 — enablement spike (device-gated, throwaway branch)

- Flip: `xr/openxr/extensions/hand_tracking=true`,
  `hand_tracking_unobstructed_data_source=true`, `hand_interaction_profile=true`,
  `meta/hand_tracking_aim=true`, `meta/hand_tracking_mesh=true`,
  `meta/hand_tracking_capsules=true`; export preset `meta_xr_features/hand_tracking=1`
  (optional — app still installs/runs for controller users).
- Prove on the headset: `is_hand_tracking_supported()` true; trackers report
  `XRHandTracker` with source `UNOBSTRUCTED`; all 26 joint transforms valid; an
  `OpenXRFbHandTrackingMesh` renders and follows. **None of this is verifiable headless** —
  the sandbox has no XR runtime (ClassDB confirms the API exists; only the Quest confirms
  the runtime honours it).

### Phase 1 — hands visible + pinch wired into the existing hand contract

New node type (working name `TrackedHand`, one per side, children of `XROrigin3D` beside
the existing controller nodes):

- **Pose**: follows its `XRHandTracker`. Aim ray = index-finger direction
  (index metacarpal → tip), matching the pointer semantics `hand.gd` gets from the `aim`
  pose. Joins group `"hand"` (proximity poke of both bench arms comes free) — and *leaves*
  the group / goes inert whenever its source isn't `UNOBSTRUCTED`, so a held controller
  never double-registers (the `XRController3D` node stays the active hand then, unchanged).
- **Rendering**: `OpenXRFbHandTrackingMesh` child with the opaque occlusion material (§3).
- **`buzz()`**: kept as the contract method, reimplemented as a fingertip marker flash +
  `Sfx` tick (no haptics exist). All existing callers (`grabbable`, panel, bench, table)
  work unmodified.
- **Pinch state machine** (§4 knobs) emitting the same decisions `hand.gd` makes today:
  - Pinch press with the ray on a panel → panel press (reuse the `_hit()`/`pick`/`push`
    path — factor it out of `hand.gd` or duplicate the ~20 lines); pinch held + dragged =
    mouse-motion with button mask (the panel already consumes this); release = button up.
  - Pinch press while hovering a parked model → bench select.
  - Pinch press near a grabbable (the `can_grab` distance test) → `begin_grab(proxy)`;
    pinch release → `end_grab(proxy)`. One-hand plane drag / freehand / two-hand
    scale-rotate all ride the existing `grabbable.step()` unchanged.
  - Pinch in free space: **left hand = PTT hold** (`ptt_begin`/`ptt_end` on the `voice`
    group, same precedence as today's left trigger), right hand = PTT when not on a panel
    or model (mirrors the right-trigger rule).
  - Measure-mode pinch → tape pin (same `_measure_click` seam).
  - Tabletop tap: port the position-crossing test (`hand.gd:161`) using the wrist joint —
    position-only, works as-is.
  - Any pinch → boot skip (the `_on_any_controller_button` equivalent).
- Controllers keep working throughout: picking one up flips the tracker source to
  `CONTROLLER` and the proxy stands down. This is the safety net for every Phase 1 feel
  problem.

### Phase 2 — locomotion hybrid + the remaining button replacements

**Teleport (point-and-pinch, Jon's pick).** Pointer hand aims; the ray is intersected with
the floor plane and the candidate point is tested against the rig's own rules:

- Valid ⇔ `rig._free(point)` is true — the point is inside the `AREAS` union
  (`rig.gd:24`: room / doorway / terrace, exactly as coded) and outside every `BLOCKS`
  rectangle (`rig.gd:30`: table, both bench slabs) and `PADS` circle (`rig.gd:36`: suit
  pads). `_free` is currently private — the build adds thin wrappers on `LocoRig`
  (`can_stand(p)`, `teleport_to(p)`) that reuse `_free` + `_push_out` (a target within a
  small slide distance of an obstacle edge may be pushed out to the nearest legal point;
  beyond that, invalid).
- Landing marker: a flat ring on the floor at the candidate point, visible only while
  aiming at a valid point (dim/hidden when invalid — no red, per house colour law).
  +1 draw call while aiming.
- Commit on pinch: **blink** — fade to black ≈ 120 ms (a camera-attached quad; note the app
  has *no* full-screen fade today — boot fade is per-material, `main.gd` `_set_fade`), shift
  the origin by `target − rig.head_xz()` in one step, fade back. Teleport validates the
  *landing point only*, never the path — crossing the room is the point — but the landing
  rules are exactly the walking rules, so you can never materialise inside the table, a
  wall (outside `AREAS`), or a suit pad. Terrace targets follow the same `AREAS` entries
  that govern walking out the doorway today.

**Physical walking (already room-scale — keep, and guard it).** With the reference-space
priority STAGE → LOCAL_FLOOR → LOCAL (`xr_boot.gd:13`), the camera already moves inside
the origin as Jon walks; `rig.gd` never sees it. **Today, nothing stops the physical head
from entering a `BLOCKS` volume**: `rig._process` only clamps *stick-driven* deltas through
`apply_move`; real steps are unclamped, so Jon can lean/walk into the table and the camera
clips inside the model with no feedback. You cannot (and must not) hard-block real legs.
The hand build adds a **head-in-geometry fade**: each frame, test the head point against
the obstacle volumes (XZ inside a `BLOCKS` rect or `PADS` circle **and** head height below
that obstacle's top — table/bench ≈ 0.95 m, suits ≈ 1.86 m — so *leaning over* the table,
which is normal work, does **not** trigger it); while inside, hold the same blink quad at
full black; it clears the moment the head is back in free space. Teleport and walking share
the one `AREAS`/`BLOCKS`/`PADS` model — no second rule set.

**Snap turn: dropped in hand mode.** Room-scale walking makes turning physical — you turn
your body, the STAGE/LOCAL_FLOOR space follows, no code path needed. `rig.apply_turn`
stays for controller mode. A seated-play turn gesture is *not* invented here; if Jon wants
one later it's a separate decision (candidates: two-hand twist, gaze dwell).

**Remaining controller-only functions and their hand replacements:**

| Function | Hand replacement |
|---|---|
| Panel scroll (stick) | Pinch-drag on the panel (motion events with button mask — the panel already eats these) |
| Reset model (menu tap) | Panel button (already exists) — no gesture |
| Reset floor (menu long-press) | Panel FIX FLOOR HEIGHT button (already exists) — no gesture; do **not** overload the PTT pinch-hold |
| Chrome toggle (Y) | **Open decision for Jon.** Default proposal: palm-up hold ≈ 600 ms (palm joint orientation + dwell, filtered like pinch) toggles chrome — it's the summon gesture, so it must work when the panel is dismissed. Alternatives: a small always-visible summon tab at the table edge. |
| Boot skip | Any pinch (Phase 1) |

### Verification split

- **Headless-provable**: import cleanliness; pinch state machine + hysteresis against
  synthetic joint data; teleport validation against `AREAS`/`BLOCKS`/`PADS` (point-in /
  point-out cases incl. doorway, terrace, table, pads); head-in-geometry fade logic;
  draw-call count with hands + marker (SUITPERF-style probe, target ≤ 88 resting/aiming);
  grab contract via a proxy stand-in in the existing interaction suites.
- **Device-only (flagged, never claimed from the sandbox)**: runtime support + FB mesh
  availability on Jon's Quest 2; joint fidelity and jitter in the real room/light; pinch
  feel and threshold tuning; hand-size match; source switching when controllers are picked
  up/put down; teleport comfort and the blink timing; 90 Hz frame rate with skinned hands;
  PTT-by-pinch ergonomics over a real CAD session.
