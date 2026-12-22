"""Blender background build of the Station 66 records hall kit. Units are studs, front is -Y."""

import json
from math import cos, pi, sin
from pathlib import Path
from random import Random

import bpy
import numpy as np
from mathutils import Matrix
from mathutils import Vector as V

assert bpy.app.background
bpy.ops.wm.read_factory_settings(use_empty=True)
root = Path(__file__).resolve().parent
out = root / "fbx"
scene = bpy.context.scene
rng = Random(6602)
R = rng.uniform
U = 0.28
# A common, worn atlas for the relay post
(
    coal,
    steel,
    tin,
    gold,
    bark,
    oak,
    pine,
    paint,
    brick,
    plaster,
    leaf,
    snow,
    red,
    paper,
    pattern,
    glass,
) = range(16)
palette = [
    "242327",
    "464646",
    "93928a",
    "d29b55",
    "594137",
    "70513d",
    "a28059",
    "476761",
    "9c5440",
    "b1a48f",
    "258453",
    "ddecf4",
    "923b2a",
    "f6daa4",
    "6a5045",
    "729299",
]
noise = np.random.default_rng(584)
n = 256
v, u = np.mgrid[:n, :n] / n


def rough(s, t=None):
    t = t or s
    a = noise.normal(0, 1, (s + 1, t + 1))
    x = u * t
    y = v * s
    i = x.astype(int)
    j = y.astype(int)
    x -= i
    y -= j
    return (1 - y) * ((1 - x) * a[j, i] + x * a[j, i + 1]) + y * (
        (1 - x) * a[j + 1, i] + x * a[j + 1, i + 1]
    )


atlas = np.ones((4 * n, 4 * n, 4), "f")
normal = atlas.copy()
orm = atlas.copy()
for k, h in enumerate(palette):
    base = np.array(list(bytes.fromhex(h))) / 255
    grain = 0.1 * rough(6) + 0.085 * rough(24) + 0.05 * rough(100) + 0.053 * rough(n)
    if k in (oak, bark, pine, paint):
        grain += 0.15 * rough(90, 4) + 0.062 * np.sin(
            440 * v + 9 * np.sin(12 * v + 4 * u) + 2 * rough(10)
        )
    if k in (snow, leaf):
        grain *= 0.45
    patina = rough(5) + 0.52 * rough(27) + 0.26 * rough(120)
    pigment = base * (1 + grain[:, :, None])
    if k in (steel, tin, gold, paint):
        pigment[patina > 1.55] = pigment[patina > 1.55] * 0.45 + [0.23, 0.12, 0.06]
    if k == pattern:
        a = np.cos(u * 8 * pi) + np.cos(v * 6 * pi)
        grain -= 0.13 * (abs(a) < 0.22) + 0.22 * (abs(a) > 1.38)
        pigment = base * (1 + grain[:, :, None])
    if k == plaster:
        pigment[patina > 1.28] *= [0.72, 0.65, 0.62]
        grain -= (patina > 1.28) * 0.3
    if k in (steel, gold, paint, bark, oak, plaster):
        for j in range(96):
            y = rng.randrange(n)
            x = rng.randrange(n)
            pigment[y : y + rng.randint(1, 3), x : x + rng.randint(2, 52)] *= R(
                0.45, 1.8
            )
    region = np.s_[k // 4 * n : k // 4 * n + n, k % 4 * n : k % 4 * n + n, :3]
    atlas[region] = np.clip(pigment, 0, 1)
    dy, dx = np.gradient(grain)
    norm = np.dstack([-dx * 1.3, -dy * 1.3, np.ones_like(u)])
    normal[region] = 0.5 + 0.5 * norm / np.linalg.norm(norm, axis=2, keepdims=True)
    orm[region] = np.dstack(
        [
            np.ones_like(u),
            np.clip(
                (0.45 if k in (steel, tin, gold, glass) else 0.8) + grain * 0.48,
                0.2,
                0.99,
            ),
            np.full_like(u, 0.66 if k in (steel, tin, gold) else 0.02),
        ]
    )
mat = bpy.data.materials.new("Archive")
mat.use_nodes = True
nt = mat.node_tree
shader = next(a for a in nt.nodes if a.type == "BSDF_PRINCIPLED")


def texture(name, pixels):
    fn = str(out / ("Archive" + name + ".png"))
    im = bpy.data.images.new(
        "Archive" + name, 4 * n, 4 * n, alpha=False, float_buffer=False
    )
    if name != "Color":
        im.colorspace_settings.name = "Non-Color"
    im.pixels.foreach_set(pixels.ravel())
    im.filepath_raw = fn
    im.save()
    im = bpy.data.images.load(fn)
    if name != "Color":
        im.colorspace_settings.name = "Non-Color"
    im.pack()
    node = nt.nodes.new("ShaderNodeTexImage")
    node.image = im
    return node.outputs[0]


link = nt.links.new
link(texture("Color", atlas), shader.inputs["Base Color"])
nm = nt.nodes.new("ShaderNodeNormalMap")
link(texture("Normal", normal), nm.inputs["Color"])
link(nm.outputs[0], shader.inputs["Normal"])
sp = nt.nodes.new("ShaderNodeSeparateColor")
link(texture("ORM", orm), sp.inputs[0])
link(sp.outputs[1], shader.inputs["Roughness"])
link(sp.outputs[2], shader.inputs["Metallic"])
vert = []
pol = []
colors = []
stats = {}


def geo(points, faces, c):
    i = len(vert)
    vert.extend(map(V, points))
    for f in faces:
        pol.append(tuple(i + j for j in f))
        colors.append(c)


def shell(points, n, c):
    geo(
        points,
        [list(reversed(range(n))), list(range(n, n * 2))]
        + [(i, (i + 1) % n, (i + 1) % n + n, i + n) for i in range(n)],
        c,
    )


def box(p, d, c, rot=None):
    r = (
        Matrix.Identity(3)
        if rot is None
        else Matrix.Rotation(rot, 3, "Z")
        if isinstance(rot, (int, float))
        else rot
    )
    shell(
        [
            V(p) + r @ V((x * d[0] * 0.5, y * d[1] * 0.5, z * d[2] * 0.5))
            for z in (-1, 1)
            for x, y in [(-1, -1), (1, -1), (1, 1), (-1, 1)]
        ],
        4,
        c,
    )


def beam(a, b, w, d, c):
    a = V(a)
    b = V(b)
    r = (b - a).to_track_quat("Z", "Y").to_matrix()
    box((a + b) / 2, (w, d, (b - a).length), c, r)


def rod(a, b, r, c, n=8, end=None):
    a = V(a)
    b = V(b)
    q = (b - a).to_track_quat("Z", "Y")
    shell(
        [
            p + q @ V((cos(j * 2 * pi / n) * s, sin(j * 2 * pi / n) * s, 0))
            for p, s in ((a, r), (b, r if end is None else end))
            for j in range(n)
        ],
        n,
        c,
    )


def ring(x, y, z, r, h, c, n=12, end=None):
    rod((x, y, z), (x, y, z + h), r, c, n, end)


def finish(name):
    mesh = bpy.data.meshes.new(name)
    pts = np.array(vert)
    lo, hi = pts.min(0), pts.max(0)
    offset = (hi + lo) / 2
    mesh.from_pydata((pts - offset) * U, [], pol)
    mesh.update()
    mesh.materials.append(mat)
    uv = mesh.uv_layers.new()
    for f, c in zip(mesh.polygons, colors):
        points = [vert[i] for i in f.vertices]
        ax = max(
            [b - a for a, b in zip(points, points[1:] + points[:1])],
            key=lambda d: d.length,
        ).normalized()
        for j, axis in enumerate((ax, f.normal.cross(ax))):
            v = [p.dot(axis) for p in points]
            span = max(0.0001, max(v) - min(v))
            tile = c % 4 if j == 0 else c // 4
            length = 0.93 if j == 0 else max(0.21, min(0.93, span / 5))
            off = R(0.026, 0.974 - length)
            for loop, val in zip(f.loop_indices, v):
                uv.data[loop].uv[j] = (tile + off + length * (val - min(v)) / span) / 4
    obj = bpy.data.objects.new(name, mesh)
    scene.collection.objects.link(obj)
    obj.location = V(((len(stats) % 6) * 32, (len(stats) // 6) * 27, offset[2])) * U
    mesh.calc_loop_triangles()
    count = len(mesh.loop_triangles)
    assert 0 < count <= 20000 and all(hi > lo)
    stats[name] = [
        count,
        *np.round((hi - lo)[[0, 2, 1]], 4),
        *np.round([offset[0], offset[2], -offset[1]], 4),
    ]
    vert.clear()
    pol.clear()
    colors.clear()


# Enamel shade, turned brass cap, cable
for z, r, r2, h, c in [
    (0, 1.54, 1.58, 0.11, tin),
    (0.11, 1.58, 0.55, 0.6, paint),
    (0.71, 0.55, 0.38, 0.24, steel),
    (0.95, 0.31, 0.32, 0.46, gold),
    (1.41, 0.16, 0.16, 0.23, coal),
    (1.64, 0.046, 0.046, 3.6, coal),
    (5.24, 0.5, 0.45, 0.2, steel),
]:
    ring(0, 0, z, r, h, c, 16, r2)
finish("Pendant")


def rot(axis, d):
    return Matrix.Rotation(d, 3, axis)


def file(x, y, z, w, d, h, c, tilt=0):
    box((x, y, z + h / 2), (w, d, h), c, rot("Y", tilt))
    box((x, y - d / 2 - 0.012, z + h * 0.67), (w * 0.77, 0.035, h * 0.29), paper)
    box((x, y - d / 2 - 0.023, z + h * 0.26), (w * 0.38, 0.04, 0.075), coal)


for v in range(3):
    # back closed, two faces. Vary densities and the spine labels.
    box((0, 0, 5.45), (12, 0.21, 10.9), bark)
    for x in [-5.94, 0, 5.94]:
        box((x, 0, 5.43), (0.23, 3.1, 10.86), oak)
    for i in range(6):
        z = 0.35 + i * 2.06
        box((0, 0, z), (12.2, 3.14, 0.19), oak)
        if i == 5:
            break
        for side in [-1, 1]:
            for a in [-5.74, 0.19]:
                x = a
                while x < a + 4.95:
                    w = R(0.37, 0.91)
                    if x + w > a + 5.49:
                        break
                    x += w / 2
                    d = R(1, 1.35)
                    c = rng.choice(
                        [steel, pine, tin, bark, paint, plaster, red, oak, pattern, oak]
                    )
                    h = R(1.38, 1.84)
                    if R(0, 1) > 0.14:
                        y = side * R(0.78, 0.87)
                        box((x, y, z + 0.1 + h / 2), (w - 0.035, d, h), c)
                        if R(0, 1) > 0.34:
                            box(
                                (x, y + side * (d / 2 + 0.01), z + h * 0.71),
                                (w * 0.74, 0.037, 0.34),
                                paper if c != plaster else bark,
                            )
                    x += w / 2
    for z in [0.17, 10.91]:
        box((0, 0, z), (12.54, 3.36, 0.32), bark)
    for side in [-1, 1]:
        for x in [-5.91, 5.91]:
            box((x, side * 1.57, 5.41), (0.15, 0.11, 10.52), pine)
        box((0, side * 1.6, 10.64), (12.37, 0.1, 0.09), gold)
    finish("Stack" + str(v))
# desk with drawers, chair and documents
for x in [-3.35, 3.35]:
    box((x, 0, 1.52), (2.08, 3.6, 3.04), bark)
    for z in [0.61, 1.54, 2.47]:
        box((x, -1.83, z), (1.94, 0.16, 0.83), oak)
        rod((x - 0.33, -1.99, z), (x + 0.33, -1.99, z), 0.06, gold)
        box((x, -1.93, z), (0.88, 0.1, 0.23), steel)
box((0, 0.98, 2.16), (8.21, 0.46, 1.55), oak)
box((0, 0, 3.14), (9.4, 4.31, 0.29), oak)
box((0, 0, 3.305), (5.1, 3, 0.045), paint)
for i in range(9):
    box(
        (R(-1.35, 1.1), R(-0.65, 0.4), 3.35 + i * 0.018),
        (1.4, 1.81, 0.021),
        paper if i % 3 else pine,
        R(-0.7, 0.7),
    )
for i in range(4):
    box(
        (-3.44, 1, 3.46 + 0.33 * i),
        (1.86, 1.61, 0.31),
        [plaster, pine, red, bark][i],
        R(-0.16, 0.16),
    )
ring(-2.38, -1, 3.28, 0.26, 0.72, steel)
for i in range(5):
    rod(
        (-2.4, -1, 3.83),
        (-2.4 + R(-0.4, 0.38), -1 + R(-0.37, 0.31), R(4.3, 4.8)),
        0.04,
        pine,
    )
finish("Bureau")
for x in [-1, 1]:
    for y in [-1, 1]:
        box((x, y, 1), (0.21, 0.21, 2), bark)
    box((x, 1, 3), (0.22, 0.22, 3.7), oak)
for z in [3.4, 4, 4.6]:
    box((0, 1, z), (2.1, 0.2, 0.48), oak)
box((0, 0, 2), (2.38, 2.36, 0.23), oak)
finish("Chair")
for z, r, h, e in [
    (0, 0.69, 0.14, 0.67),
    (0.14, 0.57, 0.12, 0.29),
    (0.26, 0.23, 0.33, 0.11),
    (0.59, 0.086, 1.18, 0.09),
    (1.77, 0.19, 0.18, 0.11),
]:
    ring(0, 0, z, r, h, gold, 14, e)
for s in [-1, 1]:
    rod((0, 0, 1.82), (s * 0.98, 0, 2.25), 0.061, gold)
    rod((s * 0.98, 0, 2.25), (s * 0.98, -0.48, 2.33), 0.07, gold)
for i in range(8):
    a = pi * i / 8
    b = a + pi / 8
    box(
        (0, -0.51 + 0.6 * cos((a + b) / 2), 2.16 + 0.55 * sin((a + b) / 2)),
        (2, 0.1, 0.26),
        leaf,
        rot("X", (a + b) / 2),
    )
box((0, -0.5, 2.14), (2.05, 1.33, 0.07), gold)
finish("Banker")
# Telephone
box((0, 0, 0.13), (1.82, 1.65, 0.26), coal)
box((0, 0.04, 0.44), (1.64, 1.36, 0.57), coal, rot("X", 0.36))
ring(0, -0.19, 0.67, 0.595, 0.09, gold, 20)
ring(0, -0.19, 0.76, 0.53, 0.06, steel, 20)
ring(0, -0.19, 0.82, 0.237, 0.026, paper, 12)
for i in range(10):
    a = 2 * pi * i / 11
    ring(0.395 * sin(a), -0.19 + 0.395 * cos(a), 0.819, 0.094, 0.03, coal, 7)
rod((-0.97, 0.52, 1.21), (0.97, 0.52, 1.21), 0.144, coal, 10)
for s in [-1, 1]:
    ring(0.84 * s, 0.52, 0.79, 0.361, 0.45, coal, 12, 0.23)
    ring(0.84 * s, 0.52, 0.79, 0.372, 0.059, gold, 12)
    ring(0.67 * s, 0.52, 0.47, 0.13, 0.66, steel)
for i in range(14):
    x = 1.08 + i * 0.06
    rod(
        (x, 0.55 + 0.12 * sin(i * 2), 1.11 - 0.073 * i),
        (x + 0.06, 0.55 + 0.12 * sin(i * 2 + 2), 1.037 - 0.073 * i),
        0.045,
        coal,
        5,
    )
rod((1.92, 0.49, 0.09), (1, 0.07, 0.09), 0.051, coal)
finish("Rotary")
# Locker skin
box((0, 0, 4.6), (4.94, 4, 9.2), paint)
box((0, -2.03, 4.61), (4.5, 0.11, 8.74), coal)
box((0, -2.1, 4.62), (4.32, 0.09, 8.57), glass)
for i in range(5):
    box((0, -2.19, 7.1 + i * 0.28), (2.58, 0.14, 0.14), steel, rot("X", 0.4))
for z in [0.6, 4, 8.15]:
    box((2.21, -2.19, z), (0.18, 0.15, 0.55), tin)
box((-1.66, -2.21, 4.57), (0.45, 0.17, 1.69), steel)
rod((-1.66, -2.36, 4.13), (-1.66, -2.36, 5.1), 0.119, gold)
box((0, -2.18, 6.2), (1.86, 0.11, 0.84), gold)
box((0, -2.25, 6.2), (1.67, 0.05, 0.69), paper)
box((0, 0, 9.24), (5.1, 4.32, 0.16), tin)
finish("Locker")

# Rail and steel gallery supports
for z, w, c in [(0.16, 0.22, steel), (3.19, 0.17, steel), (3.62, 0.25, oak)]:
    box((0, 0, z), (12, w, w), c)
for x in range(-6, 7):
    box((x, 0, 1.82), (0.1 if x % 6 else 0.21, 0.16, 3.6), steel)
    if not x % 6:
        ring(x, 0, 3.68, 0.18, 0.15, gold)
finish("Rail")
for z, h, w, c in [
    (0, 0.57, 3.51, steel),
    (0.57, 5.2, 2.97, paint),
    (5.77, 0.22, 3.08, tin),
    (5.99, 9, 2.77, plaster),
    (14.97, 1.03, 3.49, steel),
]:
    box((0, 0, z + h / 2), (w, w, h), c)
for s in [-1, 1]:
    for axis in [0, 1]:
        v = V((1 - axis, axis, 0)) * s
        beam(v * 1.3 + V((0, 0, 11.36)), v * 5.6 + V((0, 0, 15.65)), 0.38, 0.46, steel)
        for t in [1.62, 2.05, 2.56, 3.14, 3.7, 4.2, 4.7]:
            beam(
                v * t + V((0, 0, t + 10.21)), v * t + V((0, 0, 15.63)), 0.13, 0.14, tin
            )
finish("Pier")
# Truss
for z in [0.12, 2.85]:
    box((0, 0, z), (24, 0.52, 0.29), steel)
for i in range(12):
    beam(
        (-12 + 2 * i, 0, 0.23 + 2.5 * (i % 2)),
        (-10 + 2 * i, 0, 2.73 - 2.5 * (i % 2)),
        0.17,
        0.18,
        tin,
    )
finish("Truss")
# bronze dial, broken time
for r, y, c in [
    (3.4, 0, steel),
    (3.19, -0.21, gold),
    (3.06, -0.41, coal),
    (2.93, -0.46, paper),
]:
    rod((0, y, 0), (0, y - 0.23, 0), r, c, 36)
for i in range(60):
    a = i * pi / 30
    box(
        (2.57 * sin(a), -0.72, 2.57 * cos(a)),
        (0.12 if not i % 5 else 0.048, 0.08, 0.51 if not i % 5 else 0.18),
        coal,
        rot("Y", a),
    )
for x, z in [(1.5, 1.13), (-1.13, 2.23)]:
    beam((0, -0.79, 0), (x, -0.79, z), 0.19, 0.14, coal)
rod((0, -0.79, 0), (0, -1, 0), 0.21, gold)
finish("Dial")
for i in range(12):
    box(
        (R(-2.6, 2.6), R(-1.6, 1.6), 0.02 + i * 0.011),
        (R(0.9, 1.65), R(1.28, 2), 0.026),
        rng.choice([paper, pine, plaster, red]),
        R(-3, 3),
    )
finish("Scatter")
for i in range(25):
    x, y = R(-2.9, 2.9), R(-1.6, 1.6)
    a = R(-3, 3)
    shell(
        [
            (x + cos(a + j * 2.094) * d, y + sin(a + j * 2.094) * d, z)
            for z in [0.01, 0.069]
            for j, d in enumerate([0.64, 0.24, 0.29])
        ],
        3,
        rng.choice([snow, tin, glass]),
    )
finish("Shards")
# card index
box((0, 0, 3), (8, 3.8, 6), bark)
for i in range(4):
    for j in range(5):
        x, z = i * 1.95 - 2.925, 0.69 + j * 1.15
        y = -2.0 if R(0, 1) < 0.9 else -2.58
        box((x, y + 0.4, z), (1.88, 1, 0.99), oak)
        box((x, y - 0.55, z), (0.95, 0.12, 0.46), gold)
        box((x, y - 0.62, z + 0.04), (0.78, 0.05, 0.26), paper)
        rod(
            (x - 0.36, y - 0.73, z - 0.19), (x + 0.36, y - 0.73, z - 0.19), 0.062, steel
        )
box((0, 0, 6.13), (8.35, 4.14, 0.27), pine)
finish("Catalogue")
# heavy pressure door
box((0, 0, 6.1), (12, 1.2, 12.2), steel)
for x in [-5.69, 5.69, 0]:
    box((x, -0.68, 6), (0.41, 0.34, 12), tin)
for z in [0.42, 3.3, 8.7, 11.8]:
    box((0, -0.68, z), (12, 0.34, 0.52), tin)
    for i in range(-5, 6):
        rod((i, -0.86, z), (i, -0.96, z), 0.113, steel, 7)
for x in [-2.84, 2.84]:
    box((x, -0.63, 6), (4.66, 0.15, 4.67), paint)
    for z in [2, 10]:
        box((x, -0.9, z), (1.1, 0.61, 1), steel)
for i in range(20):
    a = i * pi / 10
    b = a + pi / 10
    rod(
        (2 * sin(a), -1.52, 6 + 2 * cos(a)),
        (2 * sin(b), -1.52, 6 + 2 * cos(b)),
        0.14,
        red,
    )
    if i % 4 == 0:
        rod((0, -1.52, 6), (2 * sin(a), -1.52, 6 + 2 * cos(a)), 0.12, steel)
rod((0, -0.7, 6), (0, -1.79, 6), 0.53, gold, 12)
finish("Vault")
for o in scene.objects:
    o.select_set(True)
bpy.context.view_layer.update()
(out / "Fonds66.json").write_text(json.dumps(stats, indent=1, default=float))
bpy.ops.export_scene.gltf(
    filepath=str(out / "Fonds66.glb"), export_format="GLB", use_selection=True
)
bpy.ops.wm.save_as_mainfile(filepath=str(root / "blend" / "Fonds66.blend"))
