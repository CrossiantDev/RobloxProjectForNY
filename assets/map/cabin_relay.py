"""Blender background build of the Station 66 winter relay kit. Units are studs, front is -Y."""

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
    "8c6250",
    "ba8b63",
    "42645d",
    "9c5440",
    "d5c4a4",
    "203c3d",
    "ddecf4",
    "923b2a",
    "f6daa4",
    "b29b76",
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
mat = bpy.data.materials.new("WinterRelay")
mat.use_nodes = True
nt = mat.node_tree
shader = next(a for a in nt.nodes if a.type == "BSDF_PRINCIPLED")


def texture(name, pixels):
    fn = str(out / ("Relay" + name + ".png"))
    im = bpy.data.images.new(
        "Relay" + name, 4 * n, 4 * n, alpha=False, float_buffer=False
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


# Winter fir. Ragged radial branch fans with snow on the upper sides.
ring(0, 0, 0, 0.75, 38, bark, 8, 0.13)
for i in range(9):
    z = 7 + 3.55 * i
    for j in range(10):
        a = (j + 0.42 * i) * pi / 5
        t = V((cos(a), sin(a), 0))
        q = V((-sin(a), cos(a), 0))
        length = (10 - i * 0.95) * R(0.78, 1.13)
        b = t * length + V((0, 0, z - R(1, 3)))
        start = V((0, 0, z + 3))
        for dz, scale, col in [(0, 1, leaf), (0.47, 0.87, snow)]:
            p = [
                start,
                start.lerp(b, 0.55) + q * length * 0.215 * scale,
                b - q * 0.11,
                b - t * length * 0.22 - q * length * 0.21 * scale,
            ]
            p.reverse()
            # counterclockwise viewed from above
            p = [x + V((0, 0, dz)) for x in p]
            shell([x - V((0, 0, 0.68 * scale)) for x in p] + p, 4, col)
ring(0, 0, 34, 2.3, 6, leaf, 7, 0.06)
ring(0, 0, 36, 1.75, 4.4, snow, 7, 0.04)
finish("Spruce")
for j in range(14):
    x = j * 1.44 - 9.36
    h = R(5.3, 6.4)
    a = Matrix.Rotation(R(-0.08, 0.08), 3, "Y")
    box((x, 0, h / 2), (1.1, 0.35, h), rng.choice((oak, bark)), a)
    box((x + a[0][2] * h * 0.5, 0, h), (1.18, 0.51, 0.32), snow, a)
for h in (1.5, 4.25):
    box((0, 0.31, h), (20, 0.45, 0.49), bark)
box((-9.85, 0.4, 3.5), (0.85, 0.84, 7), oak)
box((-9.85, 0.4, 7.07), (1.04, 1, 0.44), snow)
finish("Palisade")
for j in range(18):
    h = R(0.45, 3.3) if j % 5 else R(2.6, 4.4)
    ring(R(-6, 6), R(-0.29, 0.29), -h, 0.033, h, snow, 5, 0.09 + h * 0.04)
finish("Rime")
# Drift made from distorted, flattened mounds
for j in range(4):
    x = R(-6, 6)
    y = R(-2, 2)
    r = R(4, 8)
    h = R(1, 3)
    for i in range(3):
        widths = [1, 0.82, 0.51, 0.19]
        heights = [-0.15, 0.48, 0.84, 1]
        shell(
            [
                (
                    x + r * widths[k] * cos(a * pi / 5),
                    y + 0.71 * r * widths[k] * sin(a * pi / 5),
                    h * heights[k],
                )
                for k in [i, i + 1]
                for a in range(10)
            ],
            10,
            snow,
        )
finish("Drift")
for j in range(7):
    z = j * 1.22 + 0.61
    box((0, 0, z), (14, 0.45, 1.21), bark)
    for side in (-1, 1):
        rod(
            (-7, 0.05 * side, z), (7, 0.05 * side, z), 0.651, rng.choice([oak, bark]), 8
        )
finish("Logwall")
# Geometric wallpaper, wainscot and scuffed dado
for x in (-4, 0, 4):
    for y in (-0.06, 0.06):
        box((x, y, 10.98), (4, 0.105, 13.94), pattern)
box((0, 0, 2), (12, 0.28, 4), paint)
for i in range(9):
    box((-5.96 + i * 1.49, 0, 2), (0.088, 0.38, 4), bark)
for h, d, w, c in [
    (0.28, 0.56, 0.51, bark),
    (4, 0.27, 0.52, oak),
    (4.23, 0.13, 0.48, pine),
    (17.61, 0.78, 0.54, oak),
]:
    box((0, 0, h), (12, w, d), c)
finish("Paperwall")
for i in range(12):
    x = -7.33 + 1.333 * i
    seam = R(-5, 5)
    for a, b in [(-8, seam), (seam, 8)]:
        box(
            (x, (a + b) * 0.5, -0.1),
            (1.319, b - a - 0.018, 0.2),
            rng.choice([oak, oak, bark]),
        )
    for y in (seam - 0.17, seam + 0.17):
        ring(x + 0.37, y, -0.01, 0.043, 0.017, coal, 5)
finish("Parquet")
# Ceramic stove with exposed running bond, two openings and cast iron doors.
for z, w, h, c in [
    (0.21, 8, 0.42, steel),
    (0.59, 7.63, 0.34, brick),
    (0.9, 7.25, 0.3, plaster),
    (9.6, 7.3, 0.36, plaster),
    (9.91, 7.73, 0.26, oak),
    (10.26, 8, 0.42, plaster),
    (10.59, 7.4, 0.23, tin),
]:
    box((0, 0, z), (w, w, h), c)
box((0, 0, 5.13), (6.84, 5.35, 8.54), plaster)
for s in (-1, 1):
    box((0, s * 3.03, 7.77), (6.83, 0.79, 3.6), plaster)
    box((0, s * 3.03, 1.79), (6.83, 0.79, 1.75), plaster)
    for side in (-1, 1):
        box((side * 2.56, s * 3.03, 4.28), (1.72, 0.79, 3.59), plaster)
        for i in range(15):
            if R(0, 1) < 0.35:
                continue
            w = R(0.56, 1.45)
            box(
                (side * (3.47 - w / 2), s * 3.39, 1.33 + i * 0.54),
                (w, 0.2, 0.474),
                rng.choice([brick, brick, bark]),
            )
        box((side * 1.86, s * 3.5, 4.22), (0.34, 0.42, 3.96), coal)
        for j in range(5):
            rod(
                (side * 1.85, s * 3.69, 2.5 + j * 0.84),
                (side * 1.85, s * 3.76, 2.5 + j * 0.84),
                0.086,
                tin,
            )
        for j in range(3):
            box((side * 3.43, R(-2.3, 2.3), R(1.4, 8.9)), (0.1, 1.32, 0.47), brick)
    for h in [2.36, 6.05]:
        box((0, s * 3.5, h), (3.99, 0.48, 0.32), steel)
    for h in [2.68, 2.91]:
        box((0, s * 3.35, h), (3.6, 0.12, 0.095), coal)
    box((0, s * 3.49, 1.56), (2.5, 0.3, 1.1), steel)
    for i in range(7):
        box(((i - 3) * 0.29, s * 3.66, 1.56), (0.146, 0.05, 0.68), coal)
    for i in range(7):
        x = R(-1.4, 1.4)
        rod((x, s * 3.6, 2.75), (-x * 0.86, s * 3.27, R(3.15, 3.99)), 0.21, bark, 7)
    for j in range(9):
        a = pi * j / 8
        box(
            (1.52 * cos(a), s * 3.63, 5.01 + 0.75 * sin(a)),
            (0.58, 0.28, 0.31),
            steel,
            Matrix.Rotation(-a + pi / 2, 3, "Y"),
        )
    hinge = V((-1.97 * s, 3.67 * s, 4.22))
    q = Matrix.Rotation(-0.74, 3, "Z")
    for x, y, w, d, h, c in [
        (1.6, 0, 3.29, 0.2, 3.8, coal),
        (1.6, -0.15, 2.96, 0.14, 3.46, steel),
        (1.6, -0.24, 2.61, 0.12, 3.13, bark),
        (2.88, -0.44, 0.18, 0.43, 1.1, gold),
    ]:
        box(hinge + q @ V((-s * x, s * y, 0)), (w, d, h), c, q)
    for i in range(6):
        box(
            hinge + q @ V((-s * (0.65 + i * 0.37), -s * 0.33, 0)),
            (0.131, 0.12, 2.48),
            coal,
            q,
        )
finish("Stove")
for s in (-1, 1):
    for t in (-1, 1):
        ring(s * 2.48, t * 1.16, 0, 0.114, 4.72, steel)
    for z in (0.3, 3.94):
        box((s * 2.48, 0, z), (0.24, 2.45, 0.22), steel)
    box((0, s * 1.16, 0.27), (5.1, 0.21, 0.27), steel)
for j in range(5):
    for i in range(6 - j % 2):
        x = (i - 2.5 + j % 2 * 0.5) * 0.8
        z = 0.79 + j * 0.693
        y = R(1.31, 1.57)
        rod((x, -y, z), (x, 1.39, z), 0.399, rng.choice([bark, oak, plaster]), 7)
        for t in (-1, 1):
            end = -y if t < 0 else 1.39
            rod((x, end, z), (x, end + t * 0.035, z), R(0.26, 0.349), pine, 7)
finish("Birch")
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
# Shortwave set, split meters, dial, tuning drums, porcelain keys
box((0, 0, 1.43), (7.6, 3.13, 2.69), paint)
for s in (-1, 1):
    for y in (-1.18, 1.18):
        ring(3.3 * s, y, 0, 0.21, 0.23, coal)
    box((3.68 * s, 0, 1.43), (0.25, 3.22, 2.73), tin)
    for z in (0.46, 2.42):
        rod((s * 3.41, -1.55, z), (s * 3.41, -2, z), 0.074, gold)
    rod((s * 3.41, -2, 0.46), (s * 3.41, -2, 2.42), 0.08, tin)
    for j in range(10):
        box((s * (2.04 + j * 0.14), 0.18, 2.793), (0.08, 1.96, 0.05), coal)
box((0, -1.59, 1.42), (6.54, 0.09, 2.55), steel)
for x, w in [(-2.32, 1.34), (0, 2.91), (2.32, 1.34)]:
    box((x, -1.67, 2.016), (w, 0.14, 1.01), coal)
    if x:
        box((x, -1.756, 2.016), (w - 0.17, 0.039, 0.79), paper)
        for j in range(11):
            a = (j - 5) * 0.147
            box(
                (x + 0.69 * sin(a), -1.786, 1.62 + 0.66 * cos(a)),
                (0.03, 0.04, 0.12),
                coal,
                Matrix.Rotation(a, 3, "Y"),
            )
        beam((x, -1.81, 1.67), (x + 0.24, -1.81, 2.18), 0.039, 0.038, red)
    else:
        for j in range(29):
            box(
                ((j - 14) * 0.091, -1.87, 2.13),
                (0.026, 0.025, 0.41 if j % 4 == 0 else 0.21),
                paper,
            )
        for z in (1.8, 1.93, 2.33):
            box((0, -1.86, z), (2.69, 0.025, 0.025), gold)
        box((-0.26, -1.9, 2), (0.046, 0.03, 0.87), red)
for i in range(7):
    x = (i - 3) * 0.92
    r = 0.455 if i == 3 else 0.26
    for y, t, c, scale in [
        (-1.62, -1.77, gold, 1.12),
        (-1.77, -2.03, coal, 1),
        (-2.03, -2.08, tin, 0.71),
    ]:
        rod((x, y, 0.76), (x, t, 0.76), r * scale, c, 16)
    box((x, -2.099, 0.76 + r * 0.4), (0.041, 0.029, r * 0.62), coal)
    for j in range(7):
        a = (j - 3) * 0.48
        box(
            (x + r * 1.35 * sin(a), -1.66, 0.76 + r * 1.35 * cos(a)),
            (0.028, 0.034, 0.074),
            paper,
        )
finish("Receiver")
# Writing desk, brass lamp and headset
for s in (-1, 1):
    for t in (-1, 1):
        box((s * 5.35, t * 2.35, 1.52), (0.49, 0.52, 3.04), oak)
        box((s * 5.35, t * 2.35, 0.24), (0.55, 0.6, 0.45), steel)
    box((s * 5.36, 0, 0.74), (0.38, 4.89, 0.34), bark)
    box((s * 2.75, 0, 2.53), (5.46, 5.21, 0.95), bark)
    box((s * 2.75, -2.64, 2.52), (5.09, 0.18, 0.72), oak)
    box((s * 2.75, -2.81, 2.52), (1.34, 0.22, 0.13), gold)
for j in range(6):
    box((0, j - 2.5, 3.19), (12, 0.99, 0.38), rng.choice([oak, oak, bark]))
for j in range(7):
    x = R(-5.2, 4.6)
    y = R(-2.23, -1.7)
    box(
        (x, y, 3.41 + j * 0.016),
        (1.75, 1.13, 0.017),
        rng.choice([paper, plaster]),
        R(-0.56, 0.56),
    )
ring(-4.91, 0.33, 3.38, 0.74, 0.21, steel, 16, 0.59)
p = (-4.91, 0.33, 3.51)
for pt in [(-5.36, 0.32, 5.23), (-4.79, 0.28, 6.99), (-3.85, 0.18, 7.22)]:
    rod(p, pt, 0.079, gold)
    ring(*pt, 0.165, 0.18, steel)
    p = pt
rod(p, (-3.56, -0.14, 6.53), 0.26, paint, 16, 0.91)
for i in range(2):
    x = 3.62 + i * 1.5
    ring(x, -2.14, 3.54, 0.49, 0.41, coal)
    ring(x, -2.14, 3.95, 0.4, 0.16, steel)
rod((3.62, -2.14, 4.13), (5.12, -2.14, 4.13), 0.19, coal)
p = (4, -2, 4.09)
for j in range(22):
    a = 2 * pi * j / 21
    pt = (3.8 + 1.97 * cos(a), -1.68 + 1.76 * sin(a), 3.58)
    rod(p, pt, 0.055, coal, 5)
    p = pt
finish("Desk")
for j in range(6):
    box((0, 0, 0.19 + j * 2.09), (9, 2.69, 0.29), oak)
    if j == 5:
        break
    x = -4.18
    while x < 3.67:
        w = R(0.26, 0.79)
        h = R(1.16, 1.76)
        box(
            (x + w / 2, R(-0.51, -0.25), 0.34 + h / 2 + j * 2.09),
            (w, 1.46, h),
            rng.choice([red, paint, bark, steel, oak]),
        )
        box((x + w / 2, -1.26, 0.78 + j * 2.09), (w * 0.7, 0.038, 0.22), paper)
        x += w + 0.047
for s in (-1, 1):
    box((s * 4.45, 0, 5.47), (0.36, 2.78, 10.95), bark)
box((0, 1.22, 5.47), (9, 0.34, 10.95), bark)
finish("Ledger")
for z in (0.3, 1, 1.7, 2.4):
    box((0, 0, z), (5.52, 3.14, 0.68), oak)
box((0, 0, 2.98), (5.74, 3.32, 0.45), paint)
for s in (-1, 1):
    box((s * 1.97, 0, 1.61), (0.28, 3.36, 3.27), steel)
    box((s * 2.64, 0, 1.61), (0.35, 3.25, 3.27), bark)
    for z in (0.26, 2.43, 2.92):
        rod((s * 1.97, -1.62, z), (s * 1.97, -1.74, z), 0.079, tin)
box((0, -1.68, 2.56), (0.76, 0.21, 1.08), gold)
box((0, -1.8, 2.38), (0.37, 0.11, 0.39), coal)
finish("Trunk")
# Cast iron radiator
for i in range(13):
    x = (i - 6) * 0.58
    box((x, 0, 2.39), (0.41, 1.36, 3.69), paint)
    for z in (0.64, 4.15):
        rod((x - 0.21, 0, z), (x + 0.21, 0, z), 0.68, paint, 10)
    for y in (-0.69, 0.69):
        box((x, y, 2.37), (0.16, 0.1, 3.36), steel)
for z in (0.61, 4.17):
    rod((-4.08, 0, z), (4.09, 0, z), 0.26, steel)
ring(4.08, 0, 0.39, 0.17, 4.37, tin)
ring(4.08, 0, 4.76, 0.42, 0.17, red)
finish("Radiator")
# Field telegraph post
ring(0, 0, 0, 0.66, 26, oak, 9, 0.46)
for h in (20, 23.5):
    box((0, 0, h), (11, 0.54, 0.55), bark)
    box((0, 0, h + 0.36), (11, 0.56, 0.19), snow)
    for x in (-4.6, -3, 3, 4.6):
        ring(x, 0, h, 0.13, 1.46, steel)
        for z in (0.66, 1.04, 1.41):
            ring(x, 0, h + z, 0.319, 0.23, glass, 8, 0.22)
for s in (-1, 1):
    beam((s * 3, 0, 20), (0, 0, 17.1), 0.23, 0.2, steel)
for h in (2, 2.6, 18.5, 22):
    ring(0, 0, h, 0.68, 0.16, coal)
finish("Telegraph")
for j in range(8):
    box((0, j * 2 - 7, 0.17), (9, 0.64, 0.34), bark, R(-0.04, 0.04))
for s in (-1, 1):
    for h, w, c in [(0.38, 0.55, steel), (0.59, 0.21, brick), (0.82, 0.38, tin)]:
        box((3 * s, 0, h), (w, 16, 0.21), c)
finish("Track")
for j in range(5):
    box((0, 0, 0.25 + j * 0.47), (3.78, 3.75, 0.439), oak)
for x in (-1.67, 1.67):
    for y in (-1.86, 1.86):
        box((x, y, 1.26), (0.34, 0.32, 2.48), pine)
for y in (-1.97, 1.97):
    beam((-1.57, y, 0.18), (1.57, y, 2.31), 0.21, 0.25, pine)
finish("Case")
for o in scene.objects:
    o.select_set(True)
bpy.context.view_layer.update()
(out / "Relay66.json").write_text(json.dumps(stats, indent=1, default=float))
bpy.ops.export_scene.gltf(
    filepath=str(out / "Relay66.glb"), export_format="GLB", use_selection=True
)
bpy.ops.wm.save_as_mainfile(filepath=str(root / "blend" / "Relay66.blend"))
