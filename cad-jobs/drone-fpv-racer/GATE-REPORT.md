# GATE-REPORT — FPV racing drone, 5-inch printable frame (Athena run, 2026-11-30)

## VERDICT: NOT DELIVERABLE — gate not run (process blockage), plus one open design defect

**Nothing in this folder is gate-verified.** BUILDER.md says no delivery without a gate PASS, and the gate could not be run:

- This was a non-interactive session. Every `docker exec` (`verify_model.py`, trimesh, GLB/manifest assembly, renders) was held for an approval the session could not grant. `docker ps` works; `docker exec` does not. I did not look for another way to execute code in the container. Same blockage and same handling as the CYD ereader job (FEEDBACK 2026-11-30 TEACHING 1).
- So there is **no `verify_model.py` output, no trimesh check, no `model.glb`, no `manifest.json`, no renders, and no aesthetic-gate answer.** I have not written `manifest.json` because its `checks` string must be measured, and I won't invent measurements.
- `finish_fpv.py` is written and has **never been run**. It does gate, trimesh checks, GLB + manifest with measured checks, an interference sample and three renders. Expect to debug it.

### Exact finish command (run from outside the session)
```
docker exec build123d python /work/builder-brain/jobs/fpv-drone/finish_fpv.py
```
Then read `gate/*.txt`, disposition every WARN here, and look at the three renders before answering the aesthetic gate. If PASS, copy the STLs into `C:\Users\jon\mediastack\3d-work\library\`. Per-part manual form: `docker exec build123d python /work/builder-brain/verify_model.py /work/builder-brain/jobs/fpv-drone/<Part>.stl`.

## What was done (engine: SolidCraft, no engine swap)

All 8 parts were built in SolidCraft v0.52 (headless MCP). **No build123d fallback was used and no spec feature was dropped.** The deviations below are labelled as such.

Files: `fpv-drone.sc` (design; timeline-only save, reopened via `doc.open` to byte-identical volumes), `<Part>.stl` x8 (print orientation for the 5 printable parts via `body.print_face` + `lay_on_print_faces`; as-built for hardware), `assembled/<Part>.stl` x8 (assembled pose). Print STLs are at chord 0.005 mm, assembled at 0.01 mm. BottomPlate print STL is 11 MB.

Named parameters (all in the design): `wheelbase` 220, `stack_pat` 30.5, `motor_pat` 16, `cam_w` 19, `t_body` 4, `t_arm` 5, `t_top` 3, `t_cam` 3, `so_h` 25, `prop_d` 127, plus derived `mxy`, `top_z`, `body_hw`, arm/pad sizes, standoff/screw positions.

### Measurements vs spec (SolidCraft kernel `measure`, not the mesh gate)

| Item | Spec | Built |
|---|---|---|
| Wheelbase, motor centre to centre | 220 | 220.0 (motor centres at +/-77.782 on both axes, pad centres; MotorSet bbox +/-91.78 = 77.78 + 14) |
| Prop disc | 127 | 127.0 (blade bars +/-63.5) |
| Adjacent prop gap | >20, ~28 | 155.56 - 127 = **28.56** (centre-to-centre minus disc; blades point along X) |
| Stack pattern | 30.5 sq, M3 | holes at +/-15.25, 3.2 mm |
| Motor pattern | 16 sq, M2 | 4 x 2.2 mm at +/-8 from each pad centre + 9 mm centre bore |
| Plates | 4 / 5 / 3 / 3 mm | bottom body 4, arms 5, top 3, camera plates 3 (bbox z 0-5, 29-32) |
| Min wall | 2 mm | smallest designed: motor-hole rim to pad edge ~2.6; tube bore wall 2.2; XT60 cradle walls 2.1-2.3; tube-to-cradle web 2.3; camera foot hole web ~2.5. Not mesh-measured |
| Standoffs | 25 mm, 4-6 | 6 x 25 mm (4 on the stack pattern, 2 at x=+/-19, y=-46.5) |
| Camera gap | 19 + clearance | 20.0 (plate inner faces at x=+/-10) |
| Print envelope | <=230 mm | BottomPlate 185.6 x 185.6 x 5 |
| Overall assembled (CAD frame) | - | X 282.6 (props), Y 185.6 (plate arms), Z 43.6 (antenna tube tips); mesh-measure pending |

Volumes (mm3, kernel): BottomPlate 62119.86, TopPlate 12417.77, CameraPlateR/L 2291.94 each, AntennaMount 11817.42, StandoffSet 2503.46 (6 shells), MotorSet 50496.47 (4 shells), PropSet 13445.58 (4 shells).

Hand-derived volume checks (BUILDER section 2b), done at build time and matching to <0.01 %: TopPlate blank 12541.8 vs hand 12542.0; CameraPlate 2308.60 vs hand 2308.6 (plate 1813.0 + foot 612.0 - holes 116.4); BottomPlate hole set removed 498.88 vs hand 498.9; each standoff 417.24 = pi(2.75^2-1.5^2)*25.

Parameter-follow test (dry run, wheelbase 200): arms/pads moved to +/-85.71 (= 70.71 + 15), MotorSet +/-84.71, others unchanged. Restored afterwards.

### Print-facing checks done by design (not yet by gate)
Bed-face 0.5 x 45 deg chamfer on outline + every hole rim: BottomPlate (outline + 30 rims), TopPlate (outline + 6 rims; top edge R1.0, strap/window slot edges R0.8), camera plates (inner-face perimeter + pivot + arc slot), AntennaMount (outline + 2 rims). Holes: M3 = 3.2, M2 = 2.2 (spec). Tube bores 40 deg from vertical (<=45). Camera foot holes are teardrops (apex up in print). XT60 cradle opens upward (no ceiling). Strap slots, window and all holes are vertical-axis in print, so I expect no bridge events apart from the AntennaMount tube bores and the camera-foot holes; confirm in the layer audit and name each event (TEACHING 2 of the CYD job).

## Deviations from the request / spec, each with reason

1. **Job-spec steps were written after modelling.** The brief did not include them and I went straight to the SolidCraft build. The Load & Grain Manifest, part-type triage and hero/seam/scar faces were never written before modelling and `job_spec.json` was not written; `finish_fpv.py` generates per-part specs from the kernel numbers. After the fact: **triage** = mount/bracket assembly (frame plates + brackets); **load** = motor thrust enters at the pad (A), through the arm (B), into the body at x=+/-25 (C), so the bending axis lies in the layer plane and no tensile load runs within 45 deg of Z; crash loads are Z-peel and are not designed for. **Hero** = top face of the bottom plate and the arms; **seam** = the x=+/-25 arm/body step; **scar** = the bed faces.
2. **Camera plates are L-brackets with a foot** (3 mm plate + 3 mm foot, standoff passes through a 6.0 mm hole in the foot, M3 clamp screw through bottom plate and foot). The spec said "tied into the bottom plate and one standoff each"; this is my reading. The foot prints as a 3 mm rib standing 12 mm tall.
3. **Top outline edge breaks are missing on the BottomPlate body and on the non-bed edges of the camera plates and mount.** SolidCraft's fillet/chamfer refused the body-top outline (largest radius 0.264 mm at the 1 mm arm step, "face narrows to a point" for the chamfer). Only the pad/arm top edges got R0.8. This falls short of KNOWLEDGE section 6 R1 (>=0.5-0.8 mm breaks on Class D parts). A fix needs the step removed or the fillet done before the arm join.
4. **Prop blades are not parametric to `wheelbase`/`prop_d`** (hubs, motors, plates are). The blade slot sketch is numerically fixed at 220/127. I tried dimensioning it to the parameters, SolidCraft's solver flipped to a mirrored branch (bbox x to -256 mm), and I reverted by reopening the saved `.sc`. Props are flat bars (no twist or airfoil): visual stand-in only.
5. **AntennaMount XT60 is a vertical cradle open at the top**, not a through slot (avoids a 16 mm ceiling bridge). Antenna tube bores are 4.6 mm; the tubes are modelled solid in PETG, not TPU.
6. **Standoffs are round 5.5 mm hollow tubes**, not hex.
7. **No tolerance coupon** was generated (BUILDER requires one for 2+ printed parts that mate).
8. **Chord 0.005 mm for print STLs** (house practice is 0.01); files are large but finer.

## OPEN DESIGN DEFECT (found by hand, not by a tool)

Plan-view clearance between the spinning prop disc and the AntennaMount at prop height (z 26-30): the disc edge is 63.5 mm from the motor centre. Nearest antenna-tube surface point is ~63.2 mm (about **0.3 mm inside the swept disc**); the mount block corner (17.5, 56.5) is ~63.9 mm (0.4 mm clear). Blade tips would clip or nearly touch the rear tubes in flight. The props as modelled are static bars along X and miss by >8 mm, so the sampled interference test will not show it. Likely fix for rev 2: move the tube bases ~2.5 mm toward the centreline (which means narrowing the XT60 cradle or going to a stepped mount), or raise the prop plane above z 31. **Do not fly or promote this mount until resolved.**

## SolidCraft behaviour worth recording (also in FEEDBACK)

- **Server crashes (3 times, whole session state lost each time):** the default `file.save`/`save_as` (preview + cache on) crashes the headless MCP server and drops the session; `file.save` with `cache:false, preview:false` is safe (as the CYD entry already found). Save after every stage.
- `solid.extrude operation:join` auto-merges with every body it touches: a foot extrude fused the bottom plate and standoffs into one body. Use `operation:new` then `solid.combine`; `solid.combine` of disjoint bodies leaves one body with several shells (used for the sets).
- `measure` and `inspect_design` ignore the `bodies` / `measure:false` filters (use `inspect.measure {bodies}`); `inspect_design` costs ~25 KB per call once the timeline is long.
- Multi-part assembly: a single design with named bodies in assembled pose, per-body `file.export_stl`, and `body.print_face` + `lay_on_print_faces` for print orientation worked well. Parameters followed through patterns (`solid.pattern.rectangular` on features and bodies). Mirror of a body worked. Chains of fillet/chamfer picks across non-tangent outlines need one pick per tangent chain.
- Sketch-profile limits: slot/arc-slot points take numbers only (not expressions); `sketch.constraint.fix` is the way to reach dof 0 for those.

## Pending before delivery
1. Run `finish_fpv.py`; disposition gate output; view renders; answer aesthetic gate.
2. Fix or sign off the open defect above and deviations 3, 4 and 7.
3. Then copy gate-verified STLs to the library drop folder.
