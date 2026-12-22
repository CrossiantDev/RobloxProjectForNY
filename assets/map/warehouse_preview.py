"""Run in background with W66Kit.blend open, after warehouse.py."""

from pathlib import Path
from math import pi

import bpy
from mathutils import Vector

if not bpy.app.background:
    raise RuntimeError("Use background Blender")
base = Path(__file__).resolve().parents[2]
scene = bpy.context.scene
scene.render.resolution_percentage = 100
scene.render.resolution_x, scene.render.resolution_y = 1000, 570
scene.render.engine = "CYCLES"
scene.cycles.samples = 6
scene.cycles.max_bounces = 2
scene.cycles.use_denoising = True
scene.world.color = (0.035, 0.046, 0.062)
u = 0.28
parts = {obj.name: obj for obj in scene.objects}
for obj in parts.values():
    obj.hide_render = True


def place(name, x, y, z=0, yaw=0):
    obj = parts[name].copy()
    scene.collection.objects.link(obj)
    obj.location = Vector((x, y, z)) * u
    obj.rotation_euler.z = yaw
    obj.hide_render = False
    return obj


def area(x, y, z, energy, tone, width):
    data = bpy.data.lights.new("Practical", type="AREA")
    data.energy = energy
    data.size = width * u
    data.color = tone
    obj = bpy.data.objects.new("Practical", data)
    scene.collection.objects.link(obj)
    obj.location = Vector((x, y, z)) * u


def shot(name, eye, target, lens):
    camera.location = Vector(eye) * u
    camera.rotation_euler = (
        (Vector(target) - Vector(eye)).to_track_quat("-Z", "Y").to_euler()
    )
    camera.data.lens = lens
    scene.render.filepath = str(
        base / "docs" / "images" / ("warehouse-" + name + ".png")
    )
    bpy.ops.render.render(write_still=True)


camera = bpy.data.objects.new("Study", bpy.data.cameras.new("Study"))
scene.collection.objects.link(camera)
scene.camera = camera
bpy.ops.mesh.primitive_plane_add(size=100)
slab = bpy.data.materials.new("Slab")
slab.use_nodes = True
bsdf = next(n for n in slab.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
bsdf.inputs["Base Color"].default_value = (0.047, 0.049, 0.045, 1)
bsdf.inputs["Roughness"].default_value = 0.37
bpy.context.object.data.materials.append(slab)
for j in range(5):
    place("Gantry", 0, j * 14, 17)
    place("DeadMail", -12, j * 12, 0, pi / 2)
    place("DeadMail", 13, j * 12, 0, -pi / 2)
for j in range(3):
    place("Sorter", 5, j * 20, 0, pi)
    place("Screen", -7, 17 + j * 12, 0, pi / 2)
place("PostCage", -4, 2, 0, -0.3)
place("PostCage", -5, 8, 0, 0.22)
place("Screen", 0, 48)
area(-2, 3, 14, 290, (0.66, 0.82, 0.87), 6)
area(6, 24, 11, 160, (0.92, 0.42, 0.2), 4)
area(-5, 49, 13, 360, (0.62, 0.81, 0.95), 4)
shot("sorting", (-1, -13, 5.3), (-1, 23, 6), 28)
place("Flashlight", 60, 0, 0.197, -0.46)
area(59, 0, 1.4, 2.8, (0.75, 0.9, 1), 1.3)
area(61, 0.2, 1, 1.2, (1, 0.65, 0.35), 0.85)
shot("torch", (62.1, 0.78, 1.65), (60, 0, 0.2), 53)
