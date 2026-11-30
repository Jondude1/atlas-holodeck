#!/usr/bin/env python3
"""finish_fpv.py - the container-side finish steps for the FPV drone job.

STATUS: WRITTEN BUT NOT YET RUN. The builder session that produced this job
was non-interactive and every `docker exec` was held for an approval it could
not grant (same blockage as the CYD ereader job, FEEDBACK 2026-11-30 TEACHING).
Run it from outside:

    docker exec build123d python /work/builder-brain/jobs/fpv-drone/finish_fpv.py

What it does (BRIEF steps 4-6), in order:
  1. verify_model.py on all 8 print/hardware STLs  -> gate/<Part>.txt
  2. trimesh: watertight / volume-valid / component count / volume per part
  3. assembly from assembled/<Part>.stl -> model.glb (glTF Y-up, metres,
     one named node per part) + manifest.json (inches) with MEASURED checks
  4. interference sampling between assembled parts -> gate/interference.txt
  5. renders: render_front34.png, render_top.png, render_side.png

Nothing here edits geometry; STLs are only read. Outputs go to this folder.
"""
import json, os, subprocess, sys
import numpy as np
import trimesh

ROOT = "/work/builder-brain"
JOB = f"{ROOT}/jobs/fpv-drone"
GATE = f"{JOB}/gate"
os.makedirs(GATE, exist_ok=True)

PARTS = ["BottomPlate", "TopPlate", "CameraPlateL", "CameraPlateR",
         "AntennaMount", "StandoffSet", "MotorSet", "PropSet"]
# glTF node names the CLIENT-SPEC requires (CameraPlateR is also exported)
GLB_NODES = PARTS

# SolidCraft kernel volumes (mm3) and expected shell counts, from `measure`
KERNEL_VOL = {"BottomPlate": 62119.86, "TopPlate": 12417.77,
              "CameraPlateL": 2291.94, "CameraPlateR": 2291.94,
              "AntennaMount": 11817.42, "StandoffSet": 2503.46,
              "MotorSet": 50496.47, "PropSet": 13445.58}
EXPECT_BODIES = {"StandoffSet": 6, "MotorSet": 4, "PropSet": 4}


def run_gate():
    summary = {}
    for p in PARTS:
        spec = {"name": p, "volume_mm3": KERNEL_VOL[p], "volume_tolerance_pct": 1.0,
                "expected_bodies": EXPECT_BODIES.get(p, 1)}
        if p == "BottomPlate":
            spec["holes"] = [{"axis": "z", "count": 16, "diameter_mm": 2.2, "tolerance_mm": 0.35},
                             {"axis": "z", "count": 4, "diameter_mm": 9.0, "tolerance_mm": 0.35}]
        sp = f"{GATE}/spec_{p}.json"
        json.dump(spec, open(sp, "w"), indent=1)
        r = subprocess.run([sys.executable, f"{ROOT}/verify_model.py", f"{JOB}/{p}.stl",
                            "--spec", sp], capture_output=True, text=True)
        open(f"{GATE}/{p}.txt", "w").write(r.stdout + "\n" + r.stderr)
        summary[p] = r.returncode
        print(f"[gate] {p}: exit {r.returncode}")
    return summary


def mesh_checks():
    out = []
    for p in PARTS:
        m = trimesh.load(f"{JOB}/{p}.stl", process=True)
        comps = m.split(only_watertight=False)
        vols = [round(float(c.volume), 2) for c in comps]
        dv = (float(m.volume) - KERNEL_VOL[p]) / KERNEL_VOL[p] * 100
        out.append(f"{p}: watertight={m.is_watertight} is_volume={m.is_volume} "
                   f"winding_consistent={m.is_winding_consistent} tris={len(m.faces)} "
                   f"components={len(comps)} comp_volumes={vols} "
                   f"vol={m.volume:.2f} (kernel {KERNEL_VOL[p]}, delta {dv:+.4f}%) "
                   f"bbox={np.round(m.extents, 2).tolist()}")
    open(f"{GATE}/trimesh_checks.txt", "w").write("\n".join(out) + "\n")
    print("\n".join(out))


def load_assembled():
    return {p: trimesh.load(f"{JOB}/assembled/{p}.stl", process=True) for p in PARTS}


def cad_to_gltf(m):
    """CAD Z-up mm (x,y,z) -> glTF Y-up metres (x, z, -y)."""
    v = m.vertices.copy() * 0.001
    v = np.column_stack([v[:, 0], v[:, 2], -v[:, 1]])
    # (x, z, -y) is a proper rotation (det +1), so winding is preserved.
    return trimesh.Trimesh(v, m.faces.copy(), process=False)


def measure_assembly(asm):
    allv = np.vstack([m.vertices for m in asm.values()])
    mn, mx = allv.min(0), allv.max(0)
    overall = (mx - mn)
    motors = [c for c in asm["MotorSet"].split(only_watertight=False)]
    props = [c for c in asm["PropSet"].split(only_watertight=False)]
    # motor centre = bell axis: xy centre of the component bbox
    mc = np.array([(c.bounds[0][:2] + c.bounds[1][:2]) / 2 for c in motors])
    diag = []
    for i in range(len(mc)):
        for j in range(i + 1, len(mc)):
            d = np.linalg.norm(mc[i] - mc[j])
            if abs(abs(mc[i][0] - mc[j][0]) - abs(mc[i][1] - mc[j][1])) < 1.0 and \
               abs(mc[i][0] - mc[j][0]) > 10:
                diag.append(d)
    wheelbase = float(np.mean(diag)) if diag else float("nan")
    # prop disc diameter: max in-plane extent of each prop component
    pd = [float(max(c.extents[:2])) for c in props]
    # adjacent prop gap: min vertex distance between neighbouring props
    try:
        from scipy.spatial import cKDTree
        gaps = []
        for i in range(len(props)):
            for j in range(i + 1, len(props)):
                cen_i = (props[i].bounds[0] + props[i].bounds[1]) / 2
                cen_j = (props[j].bounds[0] + props[j].bounds[1]) / 2
                if np.linalg.norm(cen_i[:2] - cen_j[:2]) < 170:  # adjacent, not diagonal
                    d, _ = cKDTree(props[i].vertices).query(props[j].vertices)
                    gaps.append(float(d.min()))
        gap = min(gaps)
    except Exception as e:  # scipy missing -> centre distance minus disc diameter
        gap = float("nan")
        print("gap fallback failed:", e)
    return mn, mx, overall, wheelbase, pd, gap


def build_glb_manifest(asm):
    mn, mx, overall, wb, pd, gap = measure_assembly(asm)
    scene = trimesh.Scene()
    for p in GLB_NODES:
        scene.add_geometry(cad_to_gltf(asm[p]), node_name=p, geom_name=p)
    scene.export(f"{JOB}/model.glb")
    ins = lambda a: [round(float(x) / 25.4, 3) for x in a]
    checks = (f"trimesh/numpy on SolidCraft assembled-pose STLs: wheelbase motor-centre to "
              f"motor-centre {wb:.2f} mm (target 220); prop disc diameter "
              f"{np.mean(pd):.2f} mm (target 127); min adjacent prop gap {gap:.2f} mm "
              f"(target >20); overall {overall[0]:.1f} x {overall[1]:.1f} x {overall[2]:.1f} mm "
              f"= {overall[0]/25.4:.2f} x {overall[1]/25.4:.2f} x {overall[2]/25.4:.2f} in. "
              f"See gate/ for per-part watertight/volume checks.")
    man = {
        "name": "FPV Racing Drone — 5 inch (printable frame)",
        "units": "in",
        "true_dims_in": ins(overall),
        "dims_note": "Overall assembled envelope incl. props and antenna-tube tips; frame "
                     "plates alone are ~7.3 in across the arm pads. Datum = stack-pattern centre.",
        "frame": "CAD Z-up, model sits on z=0 centred on x=y=0; GLB nodes are glTF Y-up "
                 "metres (x, y, z)cad -> (x, z, -y)",
        "parts": [{"name": p, "dims_in": ins(asm[p].extents)} for p in GLB_NODES],
        "checks": checks,
    }
    json.dump(man, open(f"{JOB}/manifest.json", "w"), indent=1, ensure_ascii=False)
    print(checks)


def interference(asm):
    """Sampled penetration test: surface points of B inside A (>0.05 mm deep)."""
    pairs = [("PropSet", "TopPlate"), ("PropSet", "AntennaMount"), ("PropSet", "CameraPlateL"),
             ("PropSet", "CameraPlateR"), ("PropSet", "BottomPlate"), ("PropSet", "MotorSet"),
             ("MotorSet", "BottomPlate"), ("StandoffSet", "TopPlate"), ("StandoffSet", "BottomPlate"),
             ("StandoffSet", "CameraPlateL"), ("StandoffSet", "CameraPlateR"),
             ("AntennaMount", "BottomPlate"), ("AntennaMount", "TopPlate"),
             ("CameraPlateL", "BottomPlate"), ("CameraPlateR", "BottomPlate")]
    lines = []
    for a, b in pairs:
        pts = asm[b].sample(6000)
        try:
            inside = asm[a].contains(pts)
        except Exception as e:
            lines.append(f"{a} vs {b}: contains() failed: {e}")
            continue
        lines.append(f"{a} contains {int(inside.sum())}/6000 surface samples of {b}")
    open(f"{GATE}/interference.txt", "w").write("\n".join(lines) + "\n")
    print("\n".join(lines))


def render(asm):
    import matplotlib
    matplotlib.use("Agg")
    import matplotlib.pyplot as plt
    from mpl_toolkits.mplot3d.art3d import Poly3DCollection
    colors = {"BottomPlate": "#2b2f36", "TopPlate": "#3a4048", "CameraPlateL": "#e8590c",
              "CameraPlateR": "#e8590c", "AntennaMount": "#e8590c", "StandoffSet": "#c0c4cc",
              "MotorSet": "#868e96", "PropSet": "#4dabf7"}
    views = {"front34": (24, -55), "top": (90, -90), "side": (0, -90)}
    light = np.array([0.4, -0.5, 0.75]); light /= np.linalg.norm(light)
    for name, (elev, azim) in views.items():
        fig = plt.figure(figsize=(11, 8), dpi=130)
        ax = fig.add_subplot(111, projection="3d")
        for p, m in asm.items():
            tri = m.triangles
            n = m.face_normals
            shade = 0.45 + 0.55 * np.clip(n @ light, 0, 1)
            base = np.array(matplotlib.colors.to_rgb(colors[p]))
            fc = np.clip(base[None, :] * shade[:, None], 0, 1)
            pc = Poly3DCollection(tri, facecolors=fc, edgecolors="none", linewidths=0)
            ax.add_collection3d(pc)
        allv = np.vstack([m.vertices for m in asm.values()])
        c = (allv.max(0) + allv.min(0)) / 2; r = (allv.max(0) - allv.min(0)).max() / 2
        ax.set_xlim(c[0] - r, c[0] + r); ax.set_ylim(c[1] - r, c[1] + r)
        ax.set_zlim(c[2] - r, c[2] + r)
        ax.set_box_aspect((1, 1, 1)); ax.view_init(elev=elev, azim=azim); ax.set_axis_off()
        fig.savefig(f"{JOB}/render_{name}.png", bbox_inches="tight", facecolor="white")
        plt.close(fig)
        print("rendered", name)


if __name__ == "__main__":
    run_gate()
    mesh_checks()
    asm = load_assembled()
    build_glb_manifest(asm)
    interference(asm)
    render(asm)
    print("done - now read gate/*.txt and write the verdicts into GATE-REPORT.md")
