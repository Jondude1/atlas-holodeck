# BUILD-NOTES — FPV racing drone, 5-inch printable frame

Status: **NOT DELIVERABLE YET** — the printability gate has not been run (see GATE-REPORT.md). These notes are the intended print/build plan.

Design source of truth: `fpv-drone.sc` (SolidCraft, timeline-only save; reopens to identical volumes). Assembled-pose STLs in `assembled/`; the printable parts' top-level STLs are laid on their print faces by SolidCraft (`body.print_face` + `lay_on_print_faces`).

Frame datum = stack-pattern centre; nose toward -Y; bottom of bottom plate at z=0.

## Printable parts (Kobra S1, PETG, 0.2 mm layers, 4 walls, 15 % gyroid, no supports unless noted)

| Part | Material | Print orientation | Note |
|---|---|---|---|
| BottomPlate | PETG | Flat, bottom face down (as assembled) | Unibody 4 mm body + four 5 mm arms (8.5-11 mm half-width taper, 15 mm-radius motor pads). 185.6 x 185.6 mm, inside the 230 mm preferred envelope. 0.5 x 45 deg chamfer on the bed outline and every bed-face hole rim. |
| TopPlate | PETG | Flat, as assembled underside down | 3 mm, 50 x 95 mm. Two 22 x 4 mm strap slots (y=-24, +20) and a 16 x 22 mm cable/lightening window. |
| CameraPlateR / CameraPlateL | PETG | Lie on the INNER face (x = +/-10 plane); the foot then stands up as a 3 mm rib | 3 mm plates, 20 mm camera gap (19 mm camera + 0.5/side), pivot hole 3.2, 40 deg tilt-arc slot (r 8.8). Foot holes are teardrops with the apex up in the print orientation. The foot is a 3 mm rib standing 12 mm tall: print slow and do not use it as a handle. |
| AntennaMount | PETG for the test fit (TPU in service; modelled solid) | Flat on its base | Two 4.6 mm tube bores tilted ~40 deg from vertical (inside the 45 deg limit), XT60 cradle open at the top, two M3 flange holes. |

## Hardware (not printed)

StandoffSet: six M3 standoffs, 25 mm, 5.5 mm OD, modelled hollow. MotorSet: four 2207/2306-class motors (25 mm base, 28 mm bell, 5 mm shaft), 32 mm overall. PropSet: four 5-inch props modelled as flat hub + two-blade bars, 127 mm disc, as a visual stand-in only.

## Fastening (as designed)

- Standoffs stand on the bottom plate and take M3 screws from below (counterbore-free, standard pan head under the plate) and from above through the top plate.
- Camera plates: the foot is located by the front standoff (6.0 mm hole round a 5.5 mm standoff) and clamped by an M3 x 10 screw from under the bottom plate (6.2 mm counterbore) with a nut on top of the foot.
- AntennaMount: two M3 x 10 screws from under the bottom plate (counterbored), nut on top of the flange.
- Motors: M2 x 6, 16 x 16 pattern, 2.2 mm holes; 9 mm centre bore for the bell/shaft.

## Buy list

| Item | Spec | Qty |
|---|---|---|
| Motors | 2207 or 2306, 16 x 16 mm M2 pattern, 28 mm bell | 4 |
| Flight stack | 30.5 x 30.5 mm M3 (FC + 4-in-1 ESC) | 1 |
| Camera | micro FPV, 19 mm wide | 1 |
| VTX | 30.5 x 30.5 stack-mount or small tower VTX | 1 |
| Props | 5-inch (127 mm), 3-blade, 5 mm shaft | 4 (+ spares) |
| Standoffs | M3, 25 mm, 5.5 mm hex (steel/alu) | 6 |
| Battery | 4S/6S 1300-1500 mAh, ~76 x 35 x 42 mm, XT60 | 1 |
| Fasteners | M3 x 10 pan head + nyloc (camera plate feet and antenna mount) x 4; M3 x 8 for standoffs x 12; M2 x 6 for motors x 16 | as listed |
| Misc | battery strap 16-20 mm, antenna tubes/coax, XT60 pigtail | 1 each |

## Honest caveats

- No slicer run and no test print has happened. Print time and filament are not estimated.
- Carbon-fibre stiffness is NOT assumed: arms are 5 mm PETG, 17-22 mm wide at root. Expect a flexy, crash-prone frame compared with a carbon one; fly it gently first.
- A tolerance coupon (KNOWLEDGE.md section 2, mandatory for assemblies of 2+ printed parts) was **not** generated; run `coupons.py` before relying on the 0.2 mm slip fits.
- The body-top outline edge of the bottom plate has no edge break (see GATE-REPORT deviation 3).
