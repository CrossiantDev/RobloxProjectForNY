import json
from math import ceil, cos, pi, sin, sqrt
from pathlib import Path

import bmesh
import bpy
import numpy as np
from mathutils import Matrix
from mathutils import Vector as V

ROOT = Path(__file__).resolve().parent
for d in ["blend", "fbx", "preview"]:
    (ROOT / d).mkdir(exist_ok=True)
if not bpy.app.background:
    raise RuntimeError("Run in a separate Blender background process")
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.context.preferences.filepaths.save_version = 0
scene = bpy.context.scene
scene.unit_settings.system = "METRIC"
scene.render.image_settings.file_format = "PNG"
scene.render.engine = "CYCLES"
scene.cycles.samples = 8
scene.cycles.use_denoising = True
scene.cycles.max_bounces = 3
scene.render.resolution_percentage = 100
scene.render.resolution_x, scene.render.resolution_y = 1560, 1040
scene.world = bpy.data.worlds.new("Studio")
scene.world.color = (0.36, 0.4, 0.48)
scene.view_settings.view_transform = "AgX"
U = 0.28
# Four by four swatches with subtle enamel grain, shared by all props.
(
    ink,
    iron,
    edge,
    steel,
    paint,
    teal,
    gold,
    amber,
    red,
    rust,
    white,
    cyan,
    wood,
    darkwood,
    copper,
    black,
) = range(16)
palette = [
    "19212a",
    "313b43",
    "566776",
    "9ba8a8",
    "154343",
    "24605c",
    "f3a52c",
    "fcd46b",
    "d03822",
    "76281b",
    "ffe5af",
    "43f3e9",
    "895538",
    "593825",
    "b96331",
    "090e14",
]
pixels = np.ones((1024, 1024, 4), dtype="f")
rng = np.random.default_rng(66)
for i, h in enumerate(palette):
    rgb = np.array(list(bytes.fromhex(h))) / 255
    rgb = np.where(rgb < 0.04045, rgb / 12.92, ((rgb + 0.055) / 1.055) ** 2.4)
    noise = np.repeat(np.repeat(rng.normal(1, 0.045, (64, 64, 1)), 4, 0), 4, 1)
    y, x = i // 4 * 256, i % 4 * 256
    pixels[y : y + 256, x : x + 256, :3] = np.clip(rgb * noise, 0, 1)
im = bpy.data.images.new("Station66", 1024, 1024, alpha=False, float_buffer=True)
im.pixels.foreach_set(pixels.ravel())
im.filepath_raw = str(ROOT / "fbx/Station66.png")
im.file_format = "PNG"
im.save()
bpy.data.images.remove(im)
im = bpy.data.images.load(str(ROOT / "fbx/Station66.png"))
mat = bpy.data.materials.new("Station66")
mat.use_nodes = True
nt = mat.node_tree
shader = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
tex = nt.nodes.new("ShaderNodeTexImage")
tex.image = im
tex.location = (-540, 350)
nt.links.new(tex.outputs[0], shader.inputs["Base Color"])
shader.inputs["Metallic"].default_value = 0.28
shader.inputs["Roughness"].default_value = 0.43


def piece(v, f, c, bevel=0):
    if bevel and level == 0:
        bm = bmesh.new()
        a = [bm.verts.new(p) for p in v]
        for face in f:
            bm.faces.new([a[i] for i in face])
        bmesh.ops.bevel(
            bm, geom=list(bm.edges), offset=bevel, segments=1, affect="EDGES"
        )
        bm.verts.index_update()
        v = [p.co.copy() for p in bm.verts]
        f = [[p.index for p in face.verts] for face in bm.faces]
        bm.free()
    base = len(verts)
    verts.extend([p * U for p in v])
    for face in f:
        for j in range(1, len(face) - 1):
            faces.append(tuple(base + face[k] for k in (0, j, j + 1)))
            colors.append(c)


def box(p, s, c, b=0, rot=0):
    R = Matrix.Rotation(rot, 3, "Y")
    piece(
        [
            V(p) + R @ V((x * s[0] / 2, y * s[1] / 2, z * s[2] / 2))
            for z in (-1, 1)
            for x, y in [(-1, -1), (1, -1), (1, 1), (-1, 1)]
        ],
        [(3, 2, 1, 0), (4, 5, 6, 7)]
        + [(j, (j + 1) % 4, (j + 1) % 4 + 4, j + 4) for j in range(4)],
        c,
        b,
    )


def rod(a, b, r, c, n=12, r2=None):
    a, b = V(a), V(b)
    R = (b - a).to_track_quat("Z", "Y")
    n = max(4, round(n * [1, 0.58, 0.32][level]))
    v = [
        p + R @ V((radius * cos(i * 2 * pi / n), radius * sin(i * 2 * pi / n), 0))
        for p, radius in [(a, r), (b, r if r2 is None else r2)]
        for i in range(n)
    ]
    piece(
        v,
        [list(reversed(range(n))), list(range(n, 2 * n))]
        + [(i, (i + 1) % n, (i + 1) % n + n, i + n) for i in range(n)],
        c,
    )


def disc(x, y, z, r, h, c, n=16):
    rod((x, y, z), (x, y - h, z), r, c, n)


def foot(w, d, h=0.24):
    box((0, 0, h / 2), (w, d, h), iron, 0.06)
    if level == 0:
        for a in [-1, 1]:
            for b in [-1, 1]:
                p = (a * (w / 2 - 0.2), b * (d / 2 - 0.2))
                rod((*p, h), (*p, h + 0.08), 0.092, steel, 6)


def cart():
    box((0, 0, 0.71), (7.4, 13.6, 0.52), iron, 0.085)
    for side in (-1, 1):
        box((side * 3.7, 0, 0.8), (0.4, 13.95, 0.76), gold, 0.065)
        box((side * 2, 0, 0.31), (0.42, 13, 0.62), ink, 0.05)
        box((0, side * 6.97, 0.8), (7.8, 0.56, 0.76), gold, 0.065)
        if level < 2:
            for y in (-4.4, 0, 4.4):
                box((side * 3.91, y, 0.8), (0.06, 1.1, 0.62), iron, 0.025)
                if not level:
                    for j in (-0.31, 0.31):
                        rod(
                            (side * 3.92, y + j, 0.8),
                            (side * 3.99, y + j, 0.8),
                            0.09,
                            steel,
                            6,
                        )
            for x in (-3, -2, -1, 0, 1, 2, 3):
                box((x, side * 7.24, 0.8), (0.42, 0.036, 0.76), ink, 0, 0.51)
    n = 11 if level < 2 else 1
    for i in range(n):
        box(
            ((i - (n - 1) / 2) * 7 / n, 0, 1.09),
            (7 / n - 0.012, 13.34, 0.24),
            wood if i % 3 else darkwood,
            0.024,
        )
    for y in (-4.6, 4.6):
        box((0, y, 1.215), (2.12, 1.84, 0.06), edge, 0.022)


def lever():
    foot(1.8, 1.48, 0.18)
    for s in (-1, 1):
        rod((s * 0.54, 0, 0.16), (s * 0.33, 0, 0.85), 0.21, paint, 8, 0.16)
        rod((s * 0.42, 0, 0.85), (s * 0.54, 0, 0.85), 0.13, steel, 8)
    rod((-0.44, 0, 0.85), (0.44, 0, 0.85), 0.22, edge)
    rod((0, 0, 0.85), (0, 0, 2.02), 0.165, iron, 10, 0.12)
    rod((-2.4, 0, 2.02), (2.4, 0, 2.02), 0.139, steel)
    for s in (-1, 1):
        rod((s * 1.04, 0, 2.02), (s * 2.35, 0, 2.02), 0.225, red)
        if level < 2:
            for x in (1.02, 2.32):
                rod((s * x, 0, 2.02), (s * (x + 0.08), 0, 2.02), 0.244, gold)
        if level == 0:
            for i in range(5):
                x = 1.25 + i * 0.195
                rod((s * x, 0, 2.02), (s * (x + 0.037), 0, 2.02), 0.232, rust, 12)
    box((0, 0, 2.02), (0.52, 0.42, 0.46), paint, 0.07)
    disc(0, -0.2, 2.02, 0.1, 0.06, steel, 6)


def breaker():
    box((0, 0, 2.2), (2.55, 1.36, 4.4), gold, 0.12)
    box((0, -0.69, 2.2), (2.36, 0.2, 4.2), paint, 0.088)
    box((0, -0.824, 1.74), (1.3, 0.14, 1.98), edge, 0.055)
    box((0, -0.91, 1.74), (1, 0.1, 1.7), black, 0.03)
    rod((0, -0.9, 2.13), (0, -1.37, 1.33), 0.19, rust, 8)
    rod((-0.48, -1.37, 1.33), (0.48, -1.37, 1.33), 0.23, red, 10)
    disc(0.77, -0.8, 3.7, 0.19, 0.09, ink)
    disc(0.77, -0.9, 3.7, 0.135, 0.05, cyan)
    if level < 2:
        rod((-0.68, -0.92, 3.2), (0.68, -0.92, 3.2), 0.16, white)
        for s in (-1, 1):
            box((s * 0.67, -0.88, 3.2), (0.23, 0.39, 0.55), copper, 0.05)
            for z in (0.35, 4.04):
                disc(s * 0.92, -0.78, z, 0.072, 0.06, steel, 6)
        for i in range(5):
            box((0, -0.795 - i * 0.002, 0.32 + i * 0.075), (1.06, 0.05, 0.039), ink)
    if not level:
        for z in (1, 3):
            rod((-1.22, -0.69, z - 0.33), (-1.22, -0.69, z + 0.33), 0.105, iron)


def switch():
    foot(3.62, 2.48)
    box((0, 0, 0.52), (3.12, 1.36, 0.56), paint, 0.09)
    disc(0.2, 0.48, 1.13, 0.72, 1.03, iron, 20)
    if level < 2:
        disc(0.2, -0.55, 1.13, 0.48, 0.09, edge)
    disc(0.2, -0.64, 1.13, 0.21, 0.14, gold, 8)
    rod((0.2, 0, 1.13), (1.48, 0, 4.18), 0.2, iron, 10, 0.115)
    if level < 2:
        rod((1.21, 0, 3.54), (1.55, 0, 4.35), 0.19, red)
    if level == 0:
        for j in range(6):
            a, b = [-0.5 * pi + k * pi / 6 for k in (j, j + 1)]
            rod(
                (1.5, 0, 4.26 + 0.34 * sin(a)),
                (1.5, 0, 4.26 + 0.34 * sin(b)),
                max(0.01, 0.34 * cos(a)),
                red,
                12,
                max(0.01, 0.34 * cos(b)),
            )
    else:
        rod((1.5, 0, 4.08), (1.5, 0, 4.6), 0.27, red, 12, 0.22)
    rod((-1.15, 0, 0.8), (-1.15, 0, 2.92), 0.095, steel, 8)
    disc(-1.15, 0.07, 2.68, 0.65, 0.16, ink, 24)
    disc(-1.15, -0.09, 2.68, 0.59, 0.04, gold, 24)
    box((-1.15, -0.13, 2.68), (1.13, 0.04, 0.155), black, 0, -0.72)
    if level < 2:
        rod((-1.24, -0.81, 0.7), (0.2, -0.81, 1.13), 0.084, copper, 8)
        disc(-1.24, -0.65, 0.7, 0.16, 0.26, steel, 8)


def radio():
    foot(3.82, 2.44)
    box((0, 0, 0.72), (2.64, 1.8, 1.05), iron, 0.12)
    box((0, 0, 2.49), (4.6, 2.36, 2.82), paint, 0.2)
    box((0, -1.18, 2.49), (4.26, 0.14, 2.48), teal, 0.055)
    box((0, -1.29, 2.99), (2.48, 0.18, 1.16), ink, 0.07)
    box((0, -1.39, 2.99), (2.23, 0.05, 0.93), white, 0.02)
    box((0.16, -1.43, 2.95), (0.059, 0.033, 0.83), red, 0, 0.42)
    if level < 2:
        for i in range(17):
            box(
                ((i - 8) * 0.12, -1.421, 3.32),
                (0.029, 0.02, 0.24 if i % 4 == 0 else 0.12),
                ink,
            )
    for s in (-1, 1):
        x = s * 1.19
        disc(x, -1.25, 1.93, 0.47, 0.09, gold, 20)
        disc(x, -1.34, 1.93, 0.401, 0.36, ink, 20)
        disc(x, -1.7, 1.93, 0.306, 0.04, edge)
        box((x, -1.75, 2.12), (0.043, 0.04, 0.27), white)
        if level < 2:
            for i in range(5):
                box((s * 1.68, -1.28, 2.68 + i * 0.16), (0.53, 0.09, 0.075), ink, 0.024)
    disc(0, -1.27, 1.93, 0.215, 0.12, iron)
    disc(0, -1.39, 1.93, 0.142, 0.02, cyan)
    if not level:
        rod((-1.4, 0, 3.88), (-1.4, 0, 4.14), 0.09, edge)
        rod((1.4, 0, 3.88), (1.4, 0, 4.14), 0.09, edge)
        rod((-1.4, 0, 4.14), (1.4, 0, 4.14), 0.09, iron)


def dish():
    foot(3.5, 3)
    rod((0, 0, 0.2), (0, 0, 4.67), 0.84, paint, 16, 0.35)
    rod((0, 0, 0.55), (0, 0, 0.82), 0.85, gold, 16)
    rod((-0.93, 0, 4.7), (0.93, 0, 4.7), 0.53, iron, 16)
    for s in (-1, 1):
        rod((s * 0.92, 0, 4.7), (s * 1.05, 0, 4.7), 0.31, steel, 8)
    center = V((0, -0.52, 5.1))
    R = Matrix.Rotation(-0.51, 3, "X")

    def dishpoint(r, a, d=0):
        return center + R @ V((r * cos(a), -0.097 * r * r + d, r * sin(a)))

    n = [32, 20, 12][level]
    rings = [5, 3, 2][level]
    v = []
    f = []
    for d in (0, 0.16):
        v.append(dishpoint(0, 0, d))
        for j in range(1, rings + 1):
            v.extend(dishpoint(3.68 * j / rings, i * 2 * pi / n, d) for i in range(n))
    off = n * rings + 1
    for i in range(n):
        a, b = i + 1, (i + 1) % n + 1
        f.append((0, a, b))
        for j in range(rings - 1):
            f.append((a, a + n, b + n, b))
            a += n
            b += n
        f.append((a, a + off, b + off, b))
    f.extend(
        [tuple(k + off for k in reversed(face)) for face in list(f) if max(face) < off]
    )
    piece(v, f, steel)
    if level < 2:
        for i in range(n):
            rod(
                dishpoint(3.68, i * 2 * pi / n, 0.08),
                dishpoint(3.68, (i + 1) * 2 * pi / n, 0.08),
                0.099,
                edge,
                6,
            )
    tip = center + R @ V((0, -3.64, 0))
    for i in range(3):
        rod(dishpoint(3.4, i * 2 * pi / 3 + pi / 2), tip, 0.074, iron, 7)
    rod(tip, tip + R @ V((0, -0.63, 0)), 0.3, paint)
    rod(tip + R @ V((0, -0.6, 0)), tip + R @ V((0, -0.78, 0)), 0.26, cyan)


def fixtures():
    for y in [-4.4, 4.4]:
        for s in [-1, 1]:
            rod((s * 2.25, y, -0.19), (s * 2.95, y, -0.19), 0.825, iron, 24)
            rod((s * 2.93, y, -0.19), (s * 3.02, y, -0.19), 0.54, edge, 16)
            rod((s * 3.02, y, -0.19), (s * 3.1, y, -0.19), 0.19, steel, 8)
    box((0, 0, 1.94), (2.45, 2.45, 1.5), paint, 0.12)
    rod((0, 0, 2.6), (0, 0, 5), 0.72, iron, 24)
    for i in range(8):
        rod((0, 0, 2.7 + i * 0.25), (0, 0, 2.87 + i * 0.25), 0.88, copper, 24)
    rod((0, 0, 4.8), (0, 0, 5.15), 0.79, cyan, 24)
    rod((0, 0, 5.15), (0, 0, 5.33), 0.91, ink, 24)


def create(name, func, lod):
    global verts, faces, colors, level
    verts, faces, colors, level = [], [], [], lod
    func()
    if func != fixtures:
        for i in [0, 1]:
            mid = (min(p[i] for p in verts) + max(p[i] for p in verts)) / 2
            for p in verts:
                p[i] -= mid
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(verts, [], faces)
    assert not mesh.validate()
    mesh.update()
    bm = bmesh.new()
    bm.from_mesh(mesh)
    assert all(e.is_manifold for e in bm.edges)
    assert all(f.calc_area() > 1e-10 for f in bm.faces)
    bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
    bm.to_mesh(mesh)
    bm.free()
    uv = mesh.uv_layers.new(name="UVMap")
    counts = [0] * 16
    grids = [ceil(sqrt(colors.count(c))) for c in range(16)]
    for f, c in zip(mesh.polygons, colors):
        grid = grids[c]
        i = counts[c]
        counts[c] += 1
        for j, (x, y) in zip(
            f.loop_indices, [(0.14, 0.14), (0.86, 0.14), (0.14, 0.86)]
        ):
            uv.data[j].uv = (
                (c % 4 + 0.04 + 0.92 * (i % grid + x) / grid) / 4,
                (c // 4 + 0.04 + 0.92 * (i // grid + y) / grid) / 4,
            )
    mesh.materials.append(mat)
    ob = bpy.data.objects.new(name, mesh)
    scene.collection.objects.link(ob)
    return ob


def export(ob):
    bpy.ops.object.select_all(action="DESELECT")
    ob.select_set(True)
    bpy.context.view_layer.objects.active = ob
    bpy.context.view_layer.update()
    bpy.ops.export_scene.fbx(
        filepath=str(ROOT / "fbx" / (ob.name + ".fbx")),
        use_selection=True,
        object_types={"MESH"},
        axis_forward="-Y",
        axis_up="Z",
        apply_scale_options="FBX_SCALE_UNITS",
        bake_anim=False,
        path_mode="RELATIVE",
        embed_textures=False,
    )


def measure(ob):
    return [round(x / U, 3) for x in ob.dimensions]


assets = []
info = {}
for func, key in zip(
    [cart, lever, breaker, switch, radio, dish],
    ["RailCart", "PumpLever", "BreakerBox", "Switch", "RadioConsole", "AntennaDish"],
):
    name = "Map_RadioTower_" + key + "_A"
    grp = bpy.data.collections.new(name)
    scene.collection.children.link(grp)
    for l in range(3):
        ob = create(name + ("_lod" + str(l) if l else ""), func, l)
        export(ob)
        info[ob.name] = {
            "studs_XYZ_Blender": measure(ob),
            "tris": len(ob.data.polygons),
        }
        grp.objects.link(ob)
        scene.collection.objects.unlink(ob)
        ob.hide_set(True)
        ob.hide_render = True
        if not l:
            assets.append(ob)
print("MODELS", info, flush=True)
(ROOT / "sizes.json").write_text(json.dumps(info, indent=2))
# One import for Studio. The six meshes share the atlas and stay at their
# own origins because the game positions each template independently.
bpy.ops.object.select_all(action="DESELECT")
for ob in assets:
    ob.hide_set(False)
    ob.hide_render = False
    ob.select_set(True)
bpy.ops.export_scene.gltf(
    filepath=str(ROOT / "fbx" / "Station66Kit.glb"),
    export_format="GLB",
    use_selection=True,
    export_yup=True,
    export_animations=False,
)
for ob in assets:
    ob.select_set(False)
    ob.hide_set(True)
    ob.hide_render = True
im.pack()
im.filepath = "//../fbx/Station66.png"
# Presentation copies never enter the individual exports.
display = bpy.data.collections.new("Assembly preview only")
scene.collection.children.link(display)
cam = bpy.data.objects.new("Ortho", bpy.data.cameras.new("Camera"))
scene.collection.objects.link(cam)
scene.camera = cam
cam.data.type = "ORTHO"
cam.data.ortho_scale = 18
for screen in bpy.data.screens:
    for area in screen.areas:
        if area.type == "VIEW_3D":
            area.spaces.active.region_3d.view_perspective = "CAMERA"
            area.spaces.active.shading.color_type = "TEXTURE"
            area.spaces.active.overlay.show_overlays = False
cam.location = (10, -24, 10)
cam.rotation_euler = (-cam.location).to_track_quat("-Z", "Y").to_euler()
basis = cam.rotation_euler.to_matrix()


def show(src, pos, scale, angle=0, offset=None):
    obj = bpy.data.objects.new("Preview " + src.name, src.data)
    display.objects.link(obj)
    obj.rotation_euler.z = angle
    obj.scale = (scale,) * 3
    obj.location = pos + (
        Matrix.Rotation(angle, 3, "Z") @ V(offset) * scale * U if offset else V()
    )
    return obj


fixture = create("Studio wheel and coil proxies", fixtures, 0)
fixture.hide_render = True
fixture.hide_set(True)
for i, src in enumerate(assets):
    angle = [-0.59, -0.28, -0.05, 0.06, -0.13, -0.21][i]
    scale = [1.14, 3.47, 3.46, 3.38, 3.39, 1.79][i]
    pos = basis @ V(((i % 3 - 1) * 6, 3 if i < 3 else -3, 0))
    pos.z -= scale * src.dimensions.z * 0.5
    if i == 0:
        pos.z -= 0.5
    show(src, pos, scale, angle)
    if i == 0:
        show(fixture, pos, scale, angle)
        for y in [-4.6, 4.6]:
            show(assets[1], pos, scale, angle, (0, y, 1.245))


def light(p, power, size, tint):
    d = bpy.data.lights.new("Softbox", "AREA")
    d.energy = power
    d.size = size
    d.color = tint
    o = bpy.data.objects.new("Softbox", d)
    scene.collection.objects.link(o)
    o.location = p
    o.rotation_euler = (-V(p)).to_track_quat("-Z", "Y").to_euler()


light((-6, -9, 11), 3200, 8, (1, 0.84, 0.69))
light((9, -8, 5), 1900, 7, (0.74, 0.89, 1))
light((0, 5, 8), 4000, 6, (1, 0.91, 0.77))
scene.render.filepath = str(ROOT / "preview" / "Kit.png")
bpy.ops.wm.save_as_mainfile(filepath=str(ROOT / "blend" / "Station66.blend"))
bpy.ops.render.render(write_still=True)
