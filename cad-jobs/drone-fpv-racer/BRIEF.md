# BRIEF — FPV Racing Drone, 5-inch printable frame (Athena run, 2026-11-30)

You are the Builder Brain builder, running on Athena. Working root:
`C:\Users\jon\mediastack\3d-work\builder-brain` (the build123d Docker
container mounts this tree at `/work/builder-brain`). This job lives in
`jobs/fpv-drone/`.

## Procedure (mandatory)
1. Read `BUILDER.md`, `KNOWLEDGE.md`, and `jobs/fpv-drone/CLIENT-SPEC.md`
   in full before modelling. Follow BUILDER.md's procedure end to end:
   spec → model in passes → printability gate → renders + aesthetic
   gate → deliver with gate report → log feedback. No delivery on FAIL.
2. **Engine: SolidCraft first.** You have a `solidcraft` MCP server
   connected. Model all parts in SolidCraft, keeping every CLIENT-SPEC
   dimension a named parameter (wheelbase, stack pattern, motor pattern,
   camera width, plate thicknesses, standoff height). Save the design
   files into `jobs/fpv-drone/`. Export each part's STL into
   `jobs/fpv-drone/` named exactly `<PartName>.stl` (BottomPlate,
   TopPlate, CameraPlateL, CameraPlateR, AntennaMount, StandoffSet,
   MotorSet, PropSet).
3. **Fallback rule:** if a spec feature genuinely cannot be built in
   SolidCraft after real attempts, build that part with build123d
   inside the container instead and state the swap + reason in the
   gate report. Never silently swap engines, never drop a spec
   feature without flagging it.
4. **Gate:** run `verify_model.py` (in the `build123d` container:
   `docker exec build123d python /work/builder-brain/verify_model.py
   <part.stl>`) on every part. Iterate until PASS; any WARN must be
   dispositioned in writing in the gate report. Also confirm each STL
   is a single watertight solid via trimesh in the container.
5. **Assembly + Holodeck export:** using the container's Python
   (trimesh), assemble the part STLs into the built-drone arrangement
   from CLIENT-SPEC and write `jobs/fpv-drone/model.glb` (glTF Y-up,
   metres, one named node per part, names exactly as in CLIENT-SPEC)
   and `jobs/fpv-drone/manifest.json` in the exact shape CLIENT-SPEC
   specifies. Measure and record in the manifest "checks" string:
   wheelbase motor-centre to motor-centre (target 220 mm), prop disc
   Ø (127 mm), adjacent prop gap (>20 mm), overall dims.
6. **Renders:** produce PNG renders of the assembled drone (≥3 views:
   front 3/4, top, side) using the container's Python
   (trimesh/matplotlib, as in earlier jobs' render.py). Save into
   `jobs/fpv-drone/`.
7. **Deliverables in `jobs/fpv-drone/`:** all 8 part STLs, the
   SolidCraft design files (or build123d sources for any fallback
   part), model.glb, manifest.json, `BUILD-NOTES.md` (per printable
   part: material, print orientation, one-line note; plus the
   buy-list: motors, stack, camera, VTX, props, standoffs, battery),
   `GATE-REPORT.md` (verdicts, measurements vs spec, engine-swap
   disclosures).
8. Append a FEEDBACK.md entry per BUILDER.md's learning procedure —
   including anything SolidCraft did well or badly at multi-part
   assembly work.

## Reminders
- Datum = the stack-pattern centre; everything references it.
- PLA/PETG + Kobra S1 rules in KNOWLEDGE.md govern walls, chamfers,
  overhangs. The frame must not assume carbon-fibre stiffness.
- Do not restart Athena. Do not touch anything outside the
  builder-brain tree and the build123d container.
