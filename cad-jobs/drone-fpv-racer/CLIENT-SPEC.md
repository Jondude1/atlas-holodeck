# CLIENT-SPEC — FPV Racing Drone, 5-inch, mostly 3D-printable (2026-11-30)

Jon's ask: "make something, maybe a fpv racing drone that I can 3d print
most of, and have it render on the table" (the table = the Atlas Holodeck
VR holotable; the assembly GLB + manifest below are for it).

## Class and pinned dimensions
- 5-inch FPV racer/freestyle quad, true-X layout.
- Wheelbase 220 mm (motor centre to motor centre, diagonal). Adjacent
  motor distance = 220/sqrt(2) ≈ 155.6 mm; prop disc Ø127 mm; adjacent
  prop gap ≈ 28 mm — verify from the built geometry.
- Flight stack mounting: 30.5 x 30.5 mm, M3, in the body centre.
- Motors: 2207/2306 class — mount pattern 16 x 16 mm M2, bell Ø28 mm,
  overall motor height ~32 mm incl. base and shaft.
- FPV camera: micro, 19 mm wide, between the front camera plates; plates
  carry a pivot hole + tilt arc slot (camera ~30°).
- Battery: 4S/6S 1300-1500 mAh on the top plate, ~76 x 35 x 42 mm; top
  plate needs two battery-strap slots.
- Standoffs: 25 mm, M3, 4-6 between the plates.
- Frame datum: centre of the stack pattern; model sits on z=0 (bottom of
  the bottom plate), centred on x=y=0, nose toward -Y (CAD frame).

## Printability (Kobra S1; KNOWLEDGE.md governs)
- Frame plates print FLAT. Bottom plate: arms 5 mm thick, body 4 mm.
  Top plate 3 mm. Camera plates 3 mm. Min wall 2 mm anywhere.
- 0.5 mm x 45° chamfer on bottom edges. Holes with real clearance
  (M3 = 3.2 mm, M2 = 2.2 mm). No overhangs beyond 45° flat.
- Material intent: PETG for the frame parts (PLA too brittle at arm
  roots); geometry must not assume carbon stiffness — arms deep and
  tapered, lightening pockets only where they don't gut strength.
- AntennaMount is a TPU part in real life; model it solid.

## Parts (names are exact — the Holodeck manifest/GLB use them)
Printable:
1. BottomPlate — unibody centre body + 4 integrated arms, motor pads
   with 16x16 M2 pattern, 30.5x30.5 M3 stack holes, standoff holes.
2. TopPlate — battery-strap slots + standoff holes.
3. CameraPlateL, CameraPlateR — front side plates, camera pivot + tilt
   arc, tied into the bottom plate and one standoff each.
4. AntennaMount — rear mount: two angled antenna tube guides + XT60 slot.
Hardware (NOT printed; include so the assembly reads as a whole drone):
5. StandoffSet — all standoffs, one merged part.
6. MotorSet — 4 motors merged (base + bell + shaft, honest simple shapes).
7. PropSet — 4 five-inch props merged (hub + two blades each, light).

Assembly: parts positioned as a built drone — props on motors, camera
plates up front, antenna mount at the rear, battery area clear on top.

## Holodeck deliverables (in this job folder)
- model.glb — the assembly, glTF Y-up in METRES, one node per part with
  the exact names above (CAD Z-up (x, y, z) -> glTF (x, z, -y)).
- manifest.json — exactly this shape (inches):
  {"name": "FPV Racing Drone — 5 inch (printable frame)", "units": "in",
   "true_dims_in": [X, Y, Z overall], "dims_note": "...",
   "frame": "CAD Z-up, model sits on z=0 centred on x=y=0; GLB nodes are
   glTF Y-up metres (x, y, z)cad -> (x, z, -y)",
   "parts": [{"name": ..., "dims_in": [x, y, z]}, ...],
   "checks": "<verification summary>"}
