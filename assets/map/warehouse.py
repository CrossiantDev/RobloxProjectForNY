"""Run with blender -b --factory-startup -P assets/map/warehouse.py. Units: studs."""

import json
from math import cos, sin, pi
from pathlib import Path
from random import Random

import bpy
import numpy as np
from mathutils import Vector as V, Matrix

if not bpy.app.background:
    raise RuntimeError("Use a separate Blender background process")
root = Path(__file__).resolve().parent
out = root / "fbx"
out.mkdir(exist_ok=True)
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.world = bpy.data.worlds.new("North light")
scene.world.color = (0.11, 0.14, 0.17)
U = 0.28
rng = Random(66)
noise = np.random.default_rng(66)
(
    black,
    iron,
    steel,
    brass,
    rust,
    green,
    pale,
    yellow,
    wood,
    kraft,
    tape,
    canvas,
    red,
    glass,
    ink,
    dust,
) = range(16)
palette = "161918 393e3d 909493 b78946 794631 344f49 9daca2 ca913f 635040 937351 c6ad81 716f56 9b3624 c3d5cd 272b28 58574e".split()

# Shared atlas. Uneven primer, oxidised edges, soot streaks and exposed grain.
pixels = np.ones((1024, 1024, 4), dtype="f")
for i, hex_color in enumerate(palette):
    base = np.array(list(bytes.fromhex(hex_color))) / 255
    grain = noise.normal(1, 0.066, (256, 256, 1))
    for scale, weight in [(4, 0.1), (16, 0.09), (32, 0.06)]:
        n = noise.normal(0, weight, (256 // scale, 256 // scale, 1))
        grain += np.repeat(np.repeat(n, scale, 0), scale, 1)
    grain += noise.normal(0, 0.12 if i == wood else 0.028, (1, 256, 1))
    col = grain * base
    for j in range(150 if i in (rust, green, iron, yellow) else 30):
        x, y = rng.randrange(256), rng.randrange(256)
        col[y : y + rng.randint(2, 40), x : x + rng.randint(1, 2)] *= rng.uniform(
            0.32, 1.7
        )
    if i == canvas:
        col[::3] *= 0.8
        col[:, ::3] *= 0.88
    x, y = i % 4 * 256, i // 4 * 256
    pixels[y : y + 256, x : x + 256, :3] = np.clip(col, 0, 1) ** 2.2
im = bpy.data.images.new("W66Patina", 1024, 1024, alpha=False, float_buffer=True)
im.pixels.foreach_set(pixels.ravel())
im.filepath_raw = str(out / "W66Patina.png")
im.save()
im = bpy.data.images.load(im.filepath_raw)
im.pack()
mat = bpy.data.materials.new("W66Patina")
mat.use_nodes = True
nt = mat.node_tree
shader = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
tex = nt.nodes.new("ShaderNodeTexImage")
tex.image = im
nt.links.new(tex.outputs[0], shader.inputs["Base Color"])
shader.inputs["Metallic"].default_value = 0.24
shader.inputs["Roughness"].default_value = 0.61

vertices, faces, colors = [], [], []
kit, info = {}, {}


def piece(points, polygons, color):
    start = len(vertices)
    vertices.extend(V(point) * U for point in points)
    for poly in polygons:
        faces.append(tuple(start + j for j in poly))
        colors.append(color)


def box(p, d, color, yaw=0):
    rot = Matrix.Rotation(yaw, 3, "Z")
    piece(
        [
            V(p) + rot @ V((x * d[0] / 2, y * d[1] / 2, z * d[2] / 2))
            for z in (-1, 1)
            for x, y in ((-1, -1), (1, -1), (1, 1), (-1, 1))
        ],
        [(3, 2, 1, 0), (4, 5, 6, 7)]
        + [(i, (i + 1) % 4, (i + 1) % 4 + 4, i + 4) for i in range(4)],
        color,
    )


def pipe(a, b, r, color, n=8, end=None):
    a, b = V(a), V(b)
    rot = (b - a).to_track_quat("Z", "Y")
    piece(
        [
            p + rot @ V((radius * cos(2 * pi * j / n), radius * sin(2 * pi * j / n), 0))
            for p, radius in ((a, r), (b, end if end is not None else r))
            for j in range(n)
        ],
        [list(reversed(range(n))), list(range(n, 2 * n))]
        + [(j, (j + 1) % n, (j + 1) % n + n, j + n) for j in range(n)],
        color,
    )


def finish(name, position):
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(vertices, [], faces)
    mesh.update()
    mesh.materials.append(mat)
    uv = mesh.uv_layers.new()
    for f, color in zip(mesh.polygons, colors):
        axes = sorted(range(3), key=lambda i: abs(f.normal[i]))[:2]
        for channel, axis in enumerate(axes):
            values = [vertices[i][axis] for i in f.vertices]
            low = min(values)
            span = max(max(values) - low, 0.00001)
            tile = color % 4 if not channel else color // 4
            for loop, v in zip(f.loop_indices, values):
                uv.data[loop].uv[channel] = (
                    tile + 0.036 + 0.928 * (v - low) / span
                ) / 4
    obj = bpy.data.objects.new(name, mesh)
    scene.collection.objects.link(obj)
    obj.location = V(position) * U
    kit[name] = obj
    mesh.calc_loop_triangles()
    tris = len(mesh.loop_triangles)
    assert tris <= 20000
    dims = [
        round((max(v[i] for v in vertices) - min(v[i] for v in vertices)) / U, 4)
        for i in range(3)
    ]
    info[name] = dict(triangles=tris, studs_xyz=dims, origin=position)
    vertices.clear()
    faces.clear()
    colors.clear()


def parcel(x, y, floor, w, d, h):
    z = floor + h / 2
    box((x, y, z), (w, d, h), rng.choice([wood, kraft, kraft, canvas]))
    box((x, y, z), (0.17, d + 0.018, h + 0.015), tape)
    box((x + w * 0.22, y - d / 2 - 0.016, z + 0.1), (w * 0.24, 0.025, h * 0.3), pale)


def sack(x, y, base):
    rings = [
        (0, 0.68),
        (0.32, 0.87),
        (1.52, 0.76),
        (2.1, 0.49),
        (2.42, 0.16),
        (2.7, 0.32),
    ]
    points, polys = [], []
    for z, radius in rings:
        for i in range(10):
            a = pi * i / 5
            r = radius * rng.uniform(0.92, 1.06)
            points.append((x + cos(a) * r + 0.06 * z, y + sin(a) * r, base + z))
            k = len(points) - 1
            if k >= 10:
                m = k - 9 if i == 9 else k + 1
                polys.append((k - 10, m - 10, m, k))
    piece(points, polys + [tuple(range(50, 60))], canvas)
    pipe((x + 0.14, y, base + 2.34), (x + 0.14, y, base + 2.45), 0.22, ink)


# Rolling wire hamper with a dropped front gate, two mailbags and four castors.
box((0, 0, 0.62), (5, 4, 0.28), green)
for s in (-1, 1):
    for t in (-1, 1):
        x, y = 2.39 * s, 1.89 * t
        pipe((x - 0.13, y, 0.3), (x + 0.13, y, 0.3), 0.3, black)
        box((x, y, 3.69), (0.16, 0.16, 6.18), rust)
    for j in range(1, 8):
        box((2.39 * s, -1.9 + 0.475 * j, 3.65), (0.052, 0.052, 5.92), steel)
    for z in [1.1, 2.2, 3.3, 4.4, 5.5, 6.67]:
        box((2.39 * s, 0, z), (0.09, 3.85, 0.09), iron)
    for j in range(9):
        h = 5.94 if s > 0 else 2.47
        box((j * 0.5 - 2, s * 1.89, 0.76 + h / 2), (0.052, 0.07, h), steel)
    for z in [1.3, 2.3, 3.2, 4.4, 5.5, 6.68] if s > 0 else [1.3, 2.3, 3.2]:
        box((0, s * 1.89, z), (4.8, 0.09, 0.1), iron)
sack(-1, 0.45, 0.78)
sack(1, 0.76, 0.78)
parcel(0, -0.95, 0.77, 3.8, 1.25, 1.4)
box((1.4, -1.97, 2.7), (1.12, 0.08, 0.64), yellow)
finish("PostCage", (-12, 0, 0))

for x in (-2.73, 2.73):
    box((x, 0, 3.25), (0.34, 20, 0.82), green)
    for y in (-8.9, 0, 8.9):
        box((x, y, 1.6), (0.32, 0.42, 3.2), iron)
        box((x, y, 0.12), (0.72, 0.88, 0.24), rust)
        pipe((x, y, 1), (x, y + (-1.7 if y > 0 else 1.7), 3), 0.08, steel, 5)
    for y in (-8, -4, 0, 4, 8):
        box((x, y, 3.68), (0.37, 1, 0.05), yellow)
for j in range(28):
    y = -9.45 + j * 0.7
    pipe((-2.6, y, 3.3), (2.6, y, 3.3), 0.31, steel if j % 6 else rust, 8)
for y in (-6.2, 1.7, 4.5):
    parcel(rng.uniform(-0.6, 0.6), y, 3.63, 3.2, 2.1, rng.uniform(1.4, 2.6))
box((3.1, -6, 2.4), (1.1, 1.8, 1.5), yellow)
pipe((3.65, -6, 2.4), (3.79, -6, 2.4), 0.32, red, 12)
finish("Sorter", (0, 0, 0))

for x in (-5.82, 0, 5.82):
    for y in (-2.84, 2.84):
        box((x, y, 6.9), (0.32, 0.35, 13.8), green)
        box((x, y, 0.65), (0.46, 0.48, 1.3), yellow)
    for z in (1, 5, 9):
        pipe((x, -2.8, z), (x, 2.8, z + 4), 0.1, iron, 5)
for j in range(4):
    z = 0.55 + j * 3.95
    box((0, 0, z), (11.8, 5.6, 0.26), wood)
    for y in (-2.9, 2.9):
        box((0, y, z), (12, 0.32, 0.49), rust)
    for x in (-4.36, -1.48, 1.46, 4.34):
        if rng.random() < 0.18:
            continue
        parcel(x, -0.35, z + 0.14, 2.48, 4.36, rng.uniform(1.7, 3.45))
finish("DeadMail", (12, 0, 0))

for z in (0.2, 3.8):
    box((0, 0, z), (32, 1.36, 0.36), iron)
    box((0, 0, z), (32, 0.22, 0.72), rust)
for j in range(8):
    x = j * 4 - 16
    for side in (-0.5, 0.5):
        pipe(
            (x, side, 0.4 if j % 2 else 3.6),
            (x + 4, side, 3.6 if j % 2 else 0.4),
            0.18,
            green,
            4,
        )
for i in range(3):
    pipe(
        (-16, -0.6 + i * 0.6, 4.35),
        (16, -0.6 + i * 0.6, 4.35),
        0.19,
        steel if i else rust,
    )
finish("Gantry", (0, 18, 0))

for x in (-5.8, 5.8):
    box((x, 0, 5.5), (0.36, 0.6, 11), green)
    box((x, 0, 1.3), (0.48, 0.7, 2.6), rust)
for z in (0.35, 5.1, 10.8):
    box((0, 0, z), (11.6, 0.32, 0.32), iron)
for i in range(-9, 10):
    box((0.58 * i, 0, 5.5), (0.065, 0.08, 10.4), steel)
for i in range(1, 13):
    box((0, 0, 0.82 * i), (11.6, 0.08, 0.06), iron)
box((2, -0.16, 6.6), (3.6, 0.16, 1.75), yellow)
for x in (0.65, 1.33, 2.01, 2.69, 3.37):
    pipe((x, -0.27, 5.9), (x + 0.52, -0.27, 7.3), 0.13, black, 4)
finish("Screen", (0, 24, 0))


# Body runs along Blender +Y (Roblox -Z), with the raised slider on top.
def ring(y, length, radius, color, end=None):
    pipe((0, y, 0), (0, y + length, 0), radius, color, 32, end)


ring(-0.725, 0.092, 0.119, iron)
ring(-0.633, 0.92, 0.11, black)
for j in range(17):
    ring(-0.61 + j * 0.035, 0.016, 0.117, iron)
for j in range(20):
    a = pi * j / 10
    x, z = cos(a) * 0.111, sin(a) * 0.111
    pipe((x, -0.61, z), (x, -0.036, z), 0.006, ink, 5)
ring(-0.042, 0.032, 0.122, brass)
ring(0.267, 0.245, 0.118, iron, 0.194)
for j in range(4):
    ring(0.51 + j * 0.037, 0.036, 0.19, black)
    ring(0.51 + j * 0.037, 0.013, 0.197, iron)
ring(0.658, 0.044, 0.191, brass)
ring(0.702, 0.012, 0.184, ink)
ring(0.714, 0.011, 0.163, glass)
box((0, 0.12, 0.106), (0.125, 0.218, 0.039), iron)
box((0, 0.148, 0.134), (0.088, 0.106, 0.026), red)
for j in range(4):
    box((0, 0.115 + j * 0.022, 0.15), (0.083, 0.008, 0.01), ink)
finish("Flashlight", (0, -16, 0))

for obj in kit.values():
    obj.select_set(True)
bpy.context.view_layer.update()
print(json.dumps(info))
(out / "W66Kit.json").write_text(json.dumps(info, indent=2))
bpy.ops.export_scene.gltf(
    filepath=str(out / "W66Kit.glb"), export_format="GLB", use_selection=True
)
(root / "blend").mkdir(exist_ok=True)
bpy.ops.wm.save_as_mainfile(filepath=str(root / "blend/W66Kit.blend"))
