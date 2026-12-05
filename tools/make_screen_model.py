"""
Build models/tf2c/dispenser_screen.mdl: TF2's dispenser metal meter (blue
background and needle) as a model that sits on the TF2 dispenser's two screens.

    python tools/make_screen_model.py <L4D2 folder> <output addon folder>

TF2 draws this with a VGUI control panel that L4D2's client doesn't have, so
it's rebuilt as geometry instead. Positions come from the dispenser_light
model's controlpanel0/1 attachments (lower-left / upper-right corners), after
its root bone rotation, so the model is spawned at the dispenser's origin and
angles. The needle is driven by the "metal" pose parameter (0 = empty, 1 = full),
sweeping -85..85 degrees like TF2's RotatingProgressBar.

studiomdl turns SMD geometry 90 degrees about Z; "$origin 0 0 0 -90" undoes that so
the model lines up with the dispenser.
"""
import math
import os
import shutil
import subprocess
import sys
import tempfile

# Screen corners in dispenser model space (from controlpanel0/1_ll/_ur).
FRONT = dict(ll=(7.07, -9.04, 36.74), width_axis=(0, 1, 0), normal=(1, 0, 0))
BACK = dict(ll=(-6.93, 10.96, 36.74), width_axis=(0, -1, 0), normal=(-1, 0, 0))
WIDTH, HEIGHT = 20.0, 11.0
BG_OFFSET, NEEDLE_OFFSET = 0.15, 0.3      # out from the face, to avoid z-fighting

# TF2 layout (480x240 panel): needle image 50x200 at (215, 40), pivot at (0.5, 0.90625).
PIVOT_U = 0.5
PIVOT_UP = HEIGHT * (1 - 0.90625)                        # from the bottom edge
NEEDLE_HALF_W = WIDTH * 50 / 480 / 2
NEEDLE_BOTTOM = 0.0 - PIVOT_UP                           # relative to pivot
NEEDLE_TOP = HEIGHT * (1 - 40 / 240) - PIVOT_UP
SWEEP = 85.0


def add(a, b, s=1.0):
    return tuple(a[i] + b[i] * s for i in range(3))


def screen_frame(side, offset):
    origin = add(side["ll"], side["normal"], offset)
    return origin, side["width_axis"], (0, 0, 1), side["normal"]


def tri_lines(material, bone, corners, normal):
    """Two triangles for a quad; corners = (ll, lr, ur, ul) with uvs."""
    (p0, uv0), (p1, uv1), (p2, uv2), (p3, uv3) = corners
    out = []
    for tri in ((p0, uv0, p1, uv1, p2, uv2), (p0, uv0, p2, uv2, p3, uv3)):
        out.append(material)
        for k in range(3):
            p, uv = tri[2 * k], tri[2 * k + 1]
            out.append(f"{bone} {p[0]:.4f} {p[1]:.4f} {p[2]:.4f} {normal[0]} {normal[1]} {normal[2]} {uv[0]:.4f} {uv[1]:.4f}")
    return out


def pivot(side):
    origin, w, up, _n = screen_frame(side, NEEDLE_OFFSET)
    return add(add(origin, w, WIDTH * PIVOT_U), up, PIVOT_UP)


def reference_smd():
    lines = ["version 1", "nodes", '0 "root" -1', '1 "needle_front" 0', '2 "needle_back" 0', "end",
             "skeleton", "time 0", "0 0 0 0 0 0 0"]
    for i, side in ((1, FRONT), (2, BACK)):
        p = pivot(side)
        lines.append(f"{i} {p[0]:.4f} {p[1]:.4f} {p[2]:.4f} 0 0 0")
    lines += ["end", "triangles"]
    for bone, side in ((1, FRONT), (2, BACK)):
        # background, on the root bone
        o, w, up, n = screen_frame(side, BG_OFFSET)
        ll, lr = o, add(o, w, WIDTH)
        ur, ul = add(lr, up, HEIGHT), add(ll, up, HEIGHT)
        lines += tri_lines("dispenser_meter_bg_blue", 0, ((ll, (0, 0)), (lr, (1, 0)), (ur, (1, 1)), (ul, (0, 1))), n)
        # needle, on its own bone, pointing straight up at rest
        p = pivot(side)
        _o, w, up, n = screen_frame(side, NEEDLE_OFFSET)
        nll = add(add(p, w, -NEEDLE_HALF_W), up, NEEDLE_BOTTOM)
        nlr = add(add(p, w, NEEDLE_HALF_W), up, NEEDLE_BOTTOM)
        nur = add(add(p, w, NEEDLE_HALF_W), up, NEEDLE_TOP)
        nul = add(add(p, w, -NEEDLE_HALF_W), up, NEEDLE_TOP)
        lines += tri_lines("dispenser_meter_arrow", bone, ((nll, (0, 0)), (nlr, (1, 0)), (nur, (1, 1)), (nul, (0, 1))), n)
    lines.append("end")
    return "\n".join(lines) + "\n"


def anim_smd(clockwise_deg):
    """Needles turned clockwise (as seen by someone facing that screen)."""
    lines = ["version 1", "nodes", '0 "root" -1', '1 "needle_front" 0', '2 "needle_back" 0', "end",
             "skeleton", "time 0", "0 0 0 0 0 0 0"]
    for i, side in ((1, FRONT), (2, BACK)):
        p = pivot(side)
        # Right-hand rule about +X: positive is counter-clockwise seen from +X (the front),
        # clockwise seen from -X (the back).
        rx = -clockwise_deg if side is FRONT else clockwise_deg
        lines.append(f"{i} {p[0]:.4f} {p[1]:.4f} {p[2]:.4f} {math.radians(rx):.6f} 0 0")
    lines.append("end")
    return "\n".join(lines) + "\n"


QC = """$modelname "tf2c/dispenser_screen.mdl"
$cdmaterials "models/tf2c/"
$surfaceprop "default"
$origin 0 0 0 -90
$body screen "screen_ref.smd"
$poseparameter "metal" 0 1
$sequence "idle" {
	"needle_empty.smd"
	"needle_half.smd"
	"needle_full.smd"
	blendwidth 3
	blend "metal" 0 1
	fps 30
	loop
}
"""


def main():
    l4d2, out_dir = sys.argv[1], sys.argv[2]
    studiomdl = os.path.join(l4d2, "bin", "studiomdl.exe")
    work = tempfile.mkdtemp(prefix="tf2c_mdl_")
    try:
        src = os.path.join(work, "src")
        game = os.path.join(work, "game")
        os.makedirs(src)
        os.makedirs(game)
        shutil.copy(os.path.join(l4d2, "left4dead2", "gameinfo.txt"), game)
        files = {
            "screen_ref.smd": reference_smd(),
            "needle_empty.smd": anim_smd(-SWEEP),
            "needle_half.smd": anim_smd(0.0),
            "needle_full.smd": anim_smd(SWEEP),
            "dispenser_screen.qc": QC,
        }
        for name, text in files.items():
            with open(os.path.join(src, name), "w", newline="\n") as f:
                f.write(text)
        result = subprocess.run([studiomdl, "-game", game, "-nop4", os.path.join(src, "dispenser_screen.qc")],
                                cwd=os.path.dirname(studiomdl), capture_output=True, text=True, errors="replace")
        built = os.path.join(game, "models", "tf2c")
        if not os.path.isfile(os.path.join(built, "dispenser_screen.mdl")):
            print(result.stdout[-3000:])
            print(result.stderr[-2000:])
            sys.exit("studiomdl failed")
        dest = os.path.join(out_dir, "models", "tf2c")
        os.makedirs(dest, exist_ok=True)
        for fn in os.listdir(built):
            shutil.copy(os.path.join(built, fn), dest)
        warnings = [l for l in result.stdout.splitlines() if "WARNING" in l.upper() or "ERROR" in l.upper()]
        print(f"built {sorted(os.listdir(built))}")
        for w in warnings[:10]:
            print("  ", w)
    finally:
        shutil.rmtree(work, ignore_errors=True)

    # Materials: UnlitGeneric so the screen glows like TF2's, without TF2's $ignorez (which
    # would draw it through walls in a world model).
    mat_dir = os.path.join(out_dir, "materials", "models", "tf2c")
    os.makedirs(mat_dir, exist_ok=True)
    for name in ("dispenser_meter_bg_blue", "dispenser_meter_arrow"):
        with open(os.path.join(mat_dir, name + ".vmt"), "w", newline="\n") as f:
            f.write('"UnlitGeneric"\n{\n'
                    f'\t"$basetexture"\t"vgui/{name}"\n'
                    '\t"$translucent"\t"1"\n'
                    '\t"$model"\t"1"\n'
                    '\t"$nocull"\t"1"\n'
                    '}\n')


main()
