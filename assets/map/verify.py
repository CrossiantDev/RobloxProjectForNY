"""Reimport every delivered FBX in a clean background Blender process."""

import json
from pathlib import Path

import bpy

root = Path(__file__).resolve().parent
assert bpy.app.background
sizes = json.loads((root / "sizes.json").read_text())
assert len(sizes) == 18
for name, spec in sizes.items():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    path = root / "fbx" / (name + ".fbx")
    bpy.ops.import_scene.fbx(filepath=str(path), use_image_search=False)
    (ob,) = bpy.context.scene.objects
    assert ob.type == "MESH" and len(ob.data.materials) == 1
    assert len(ob.data.polygons) == spec["tris"]
    dims = [round(x / 0.28, 3) for x in ob.dimensions]
    assert all(abs(a - b) < 0.002 for a, b in zip(dims, spec["studs_XYZ_Blender"])), (
        name,
        dims,
    )
    assert abs(min((ob.matrix_world @ v.co).z for v in ob.data.vertices)) < 0.0001
    assert all(0 < n < 1 for d in ob.data.uv_layers.active.data for n in d.uv)
    tex = next(n for n in ob.data.materials[0].node_tree.nodes if n.type == "TEX_IMAGE")
    assert tex.image and tuple(tex.image.size) == (1024, 1024), (name, tex.image)
    full = sizes[name.split("_lod")[0]]["tris"]
    if "_lod" in name:
        assert spec["tris"] <= full / (2 if name.endswith("1") else 4), (name, spec)
    print("OK", name, spec["tris"], dims)
print("PASS", len(sizes))

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=str(root / "fbx" / "Station66Kit.glb"))
kit = {o.name: o for o in bpy.context.scene.objects}
assert set(kit) == {n for n in sizes if "_lod" not in n}
for name, ob in kit.items():
    spec = sizes[name]
    assert len(ob.data.polygons) == spec["tris"]
    assert all(
        abs(x / 0.28 - y) < 0.002
        for x, y in zip(ob.dimensions, spec["studs_XYZ_Blender"])
    )
    assert len(ob.data.materials) == 1
    tex = next(n for n in ob.data.materials[0].node_tree.nodes if n.type == "TEX_IMAGE")
    assert tex.image.packed_file and tuple(tex.image.size) == (1024, 1024)
print("GLB verified", len(kit))
