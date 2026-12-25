import json
import math
import os
import sys

import bmesh
import bpy
from mathutils import Euler, Matrix, Vector

OUT_DIR = r"C:\ROBLOXPROJECT\assets\map\fbx\reactor_desk"
SRC_DIR = r"C:\ROBLOXPROJECT\assets\reactor66\dispatch_console"
os.makedirs(OUT_DIR, exist_ok=True)
os.makedirs(SRC_DIR, exist_ok=True)

# Coordinate convention in Blender (1 Blender unit = 1 Roblox stud):
# +X = Right, +Y = Forward (toward Reactor Core), +Z = Up.
# Operator stands at -Y facing +Y.
# After glTF export (export_yup=True): (bx, by, bz) -> (bx, bz, -by) in Roblox.
# So operator is at +Z facing -Z (matches Zone0_Hub.ControlConsole!).

SCREEN_W = 3.00
SCREEN_H = 1.875  # exact 16:10 for 640x400 SurfaceGui


def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def make_beveled_box(bm, size, mat4, bevel=0.05, segs=2, mat_idx=0):
    geom = bmesh.ops.create_cube(bm, size=1.0)
    verts = geom["verts"]
    scale = Matrix.Diagonal((size[0], size[1], size[2], 1.0))
    bmesh.ops.transform(bm, matrix=scale, verts=verts)
    if bevel > 0.0:
        edges = list({e for v in verts for e in v.link_edges})
        res = bmesh.ops.bevel(
            bm,
            geom=edges,
            offset=bevel,
            segments=segs,
            profile=0.5,
            affect="EDGES",
            clamp_overlap=True,
        )
        all_verts = [v for v in (set(verts) | set(res["verts"])) if v.is_valid]
    else:
        all_verts = [v for v in verts if v.is_valid]
    faces = {f for v in all_verts for f in v.link_faces if f.is_valid}
    for f in faces:
        f.material_index = mat_idx
        f.smooth = False
    bmesh.ops.transform(bm, matrix=mat4, verts=all_verts)
    return all_verts


def make_cylinder(bm, radius, depth, mat4, segs=16, mat_idx=0, smooth=True):
    geom = bmesh.ops.create_cone(
        bm,
        cap_ends=True,
        cap_tris=False,
        segments=segs,
        radius1=radius,
        radius2=radius,
        depth=depth,
    )
    verts = geom["verts"]
    faces = {f for v in verts for f in v.link_faces}
    for f in faces:
        f.material_index = mat_idx
        f.smooth = smooth
    bmesh.ops.transform(bm, matrix=mat4, verts=verts)
    return verts


def make_cable(name, pts, radius, mat):
    curve_data = bpy.data.curves.new(name + "_curve", type="CURVE")
    curve_data.dimensions = "3D"
    curve_data.bevel_depth = radius
    curve_data.bevel_resolution = 4
    curve_data.resolution_u = 10
    spline = curve_data.splines.new("BEZIER")
    spline.bezier_points.add(len(pts) - 1)
    for i, p in enumerate(pts):
        bp = spline.bezier_points[i]
        bp.co = Vector(p)
        bp.handle_left_type = "AUTO"
        bp.handle_right_type = "AUTO"
    obj = bpy.data.objects.new(name, curve_data)
    bpy.context.collection.objects.link(obj)
    obj.data.materials.append(mat)
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.convert(target="MESH")
    return bpy.context.active_object


def make_procedural_mat(name, base_col, dark_col, rough_base, metallic, bump_strength, noise_scale=8.0):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()

    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.inputs["Metallic"].default_value = metallic
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])

    tex_coord = nt.nodes.new("ShaderNodeTexCoord")

    noise1 = nt.nodes.new("ShaderNodeTexNoise")
    noise1.inputs["Scale"].default_value = noise_scale
    noise1.inputs["Detail"].default_value = 8.0
    noise1.inputs["Roughness"].default_value = 0.65
    nt.links.new(tex_coord.outputs["Object"], noise1.inputs["Vector"])

    noise2 = nt.nodes.new("ShaderNodeTexNoise")
    noise2.inputs["Scale"].default_value = noise_scale * 4.0
    noise2.inputs["Detail"].default_value = 10.0
    noise2.inputs["Roughness"].default_value = 0.7
    nt.links.new(tex_coord.outputs["Object"], noise2.inputs["Vector"])

    mix_col = nt.nodes.new("ShaderNodeMix")
    mix_col.data_type = "RGBA"
    mix_col.inputs["A"].default_value = (*base_col, 1.0)
    mix_col.inputs["B"].default_value = (*dark_col, 1.0)
    ramp = nt.nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].position = 0.34
    ramp.color_ramp.elements[0].color = (0.0, 0.0, 0.0, 1.0)
    ramp.color_ramp.elements[1].position = 0.72
    ramp.color_ramp.elements[1].color = (1.0, 1.0, 1.0, 1.0)
    nt.links.new(noise1.outputs["Fac"], ramp.inputs["Fac"])
    nt.links.new(ramp.outputs["Color"], mix_col.inputs["Factor"])

    ao = nt.nodes.new("ShaderNodeAmbientOcclusion")
    ao.samples = 8
    ao.inputs["Distance"].default_value = 0.55
    nt.links.new(mix_col.outputs["Result"], ao.inputs["Color"])

    ao_mix = nt.nodes.new("ShaderNodeMix")
    ao_mix.data_type = "RGBA"
    ao_mix.blend_type = "MULTIPLY"
    ao_mix.inputs["Factor"].default_value = 0.55
    nt.links.new(mix_col.outputs["Result"], ao_mix.inputs["A"])
    nt.links.new(ao.outputs["AO"], ao_mix.inputs["B"])
    nt.links.new(ao_mix.outputs["Result"], bsdf.inputs["Base Color"])

    r_ramp = nt.nodes.new("ShaderNodeMapRange")
    r_ramp.inputs["From Min"].default_value = 0.25
    r_ramp.inputs["From Max"].default_value = 0.80
    r_ramp.inputs["To Min"].default_value = max(0.18, rough_base - 0.16)
    r_ramp.inputs["To Max"].default_value = min(0.95, rough_base + 0.16)
    nt.links.new(noise2.outputs["Fac"], r_ramp.inputs["Value"])
    nt.links.new(r_ramp.outputs["Result"], bsdf.inputs["Roughness"])

    bump = nt.nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = bump_strength
    bump.inputs["Distance"].default_value = 0.02
    nt.links.new(noise2.outputs["Fac"], bump.inputs["Height"])
    nt.links.new(bump.outputs["Normal"], bsdf.inputs["Normal"])

    return mat


def build_console():
    # Materials index table:
    # 0 = Soviet seafoam-grey enamel steel (main desk & CRT bodies)
    # 1 = Dark weathered gunmetal steel (frame, bezels, pedestals, louvers)
    # 2 = Dark matte bakelite / rubber (trim, knobs, cable sheaths, bumper)
    # 3 = Tarnished Soviet brass/copper (swivel bolts, collars, switch nuts)
    # 4 = Muted warning red enamel (emergency switch & valve dial cap)
    # 5 = Aged cream meter face / dial plate
    mats = [
        make_procedural_mat("Mat_SovietEnamel", (0.20, 0.28, 0.26), (0.08, 0.11, 0.09), 0.62, 0.25, 0.16, 4.2),
        make_procedural_mat("Mat_Gunmetal", (0.11, 0.12, 0.13), (0.04, 0.04, 0.04), 0.56, 0.78, 0.22, 6.5),
        make_procedural_mat("Mat_Bakelite", (0.04, 0.04, 0.045), (0.015, 0.015, 0.018), 0.70, 0.05, 0.10, 11.0),
        make_procedural_mat("Mat_TarnishBrass", (0.42, 0.27, 0.11), (0.16, 0.10, 0.05), 0.44, 0.88, 0.14, 9.0),
        make_procedural_mat("Mat_WarningRed", (0.44, 0.08, 0.06), (0.15, 0.03, 0.02), 0.55, 0.20, 0.12, 8.0),
        make_procedural_mat("Mat_CreamDial", (0.64, 0.59, 0.46), (0.34, 0.30, 0.22), 0.76, 0.04, 0.06, 14.0),
    ]

    bm = bmesh.new()

    # 1. Heavy steel plinth base (Z: 0 -> 0.32)
    make_beveled_box(bm, (11.8, 3.6, 0.32), Matrix.Translation((0.0, 0.0, 0.16)), bevel=0.04, segs=2, mat_idx=1)

    # 2. Left & right heavy equipment pedestals + recessed center knee bay
    make_beveled_box(bm, (2.6, 3.2, 2.75), Matrix.Translation((-4.1, 0.15, 1.68)), bevel=0.06, segs=2, mat_idx=0)
    make_beveled_box(bm, (2.6, 3.2, 2.75), Matrix.Translation((4.1, 0.15, 1.68)), bevel=0.06, segs=2, mat_idx=0)
    # Recessed back panel across knee bay (so operators have space for legs)
    make_beveled_box(bm, (6.0, 1.5, 2.70), Matrix.Translation((0.0, 1.0, 1.66)), bevel=0.05, segs=2, mat_idx=1)

    # Side louvers & service doors on left/right pedestals
    for side in (-1, 1):
        px = side * 4.1
        # Door plate facing operator (-Y)
        make_beveled_box(bm, (2.05, 0.10, 2.15), Matrix.Translation((px, -1.46, 1.68)), bevel=0.025, segs=1, mat_idx=1)
        # Ventilation louvers inside pedestal front door
        for li in range(5):
            lz = 1.05 + li * 0.16
            make_beveled_box(
                bm,
                (1.45, 0.08, 0.07),
                Matrix.Translation((px, -1.52, lz)) @ Matrix.Rotation(math.radians(-18), 4, "X"),
                bevel=0.01,
                segs=1,
                mat_idx=2,
            )
        # Brass latch handle
        make_beveled_box(bm, (0.14, 0.12, 0.42), Matrix.Translation((px - side * 0.72, -1.54, 1.98)), bevel=0.015, segs=1, mat_idx=3)
        # Side service vents
        for li in range(4):
            make_beveled_box(
                bm,
                (0.08, 1.6, 0.09),
                Matrix.Translation((side * 5.42, 0.15, 1.15 + li * 0.22)),
                bevel=0.01,
                segs=1,
                mat_idx=1,
            )
        # Corner protective steel ribs
        for cy in (-1.45, 1.75):
            make_beveled_box(bm, (0.18, 0.18, 2.78), Matrix.Translation((side * 5.38, cy, 1.68)), bevel=0.02, segs=1, mat_idx=1)

    # 3. Main heavy tabletop slab with dark rubber bumper lip (Z: 3.04 -> 3.38)
    make_beveled_box(bm, (12.2, 4.05, 0.30), Matrix.Translation((0.0, 0.0, 3.20)), bevel=0.05, segs=2, mat_idx=1)
    # Rubber wrist rest bumper facing operator (-Y)
    make_beveled_box(bm, (12.3, 0.24, 0.22), Matrix.Translation((0.0, -2.02, 3.16)), bevel=0.05, segs=2, mat_idx=2)

    # 4. Sloped instrument apron (Z: 3.35 -> 3.92, Y: -1.75 -> -0.30)
    apron_mat = Matrix.Translation((0.0, -1.02, 3.55)) @ Matrix.Rotation(math.radians(-16), 4, "X")
    make_beveled_box(bm, (11.6, 1.55, 0.42), apron_mat, bevel=0.04, segs=2, mat_idx=0)
    # 3 dark gunmetal control sub-plates on apron
    for px in (-3.85, 0.0, 3.85):
        sub_m = apron_mat @ Matrix.Translation((px, -0.02, 0.23))
        make_beveled_box(bm, (3.15, 1.18, 0.06), sub_m, bevel=0.015, segs=1, mat_idx=1)
        # Toggle switches row
        for ti in range(6):
            tx = -1.15 + ti * 0.34
            sw_m = sub_m @ Matrix.Translation((tx, -0.28, 0.06))
            make_cylinder(bm, 0.055, 0.05, sw_m, segs=10, mat_idx=3)
            tilt = math.radians(24 if (ti + int(px)) % 2 == 0 else -24)
            make_cylinder(bm, 0.024, 0.20, sw_m @ Matrix.Rotation(tilt, 4, "X") @ Matrix.Translation((0, 0, 0.09)), segs=8, mat_idx=3)
        # Rotary bakelite knobs
        for ki in range(3):
            kx = 0.80 + ki * 0.36
            km = sub_m @ Matrix.Translation((kx, 0.14, 0.08))
            make_cylinder(bm, 0.11, 0.11, km, segs=14, mat_idx=2)
            make_beveled_box(bm, (0.04, 0.15, 0.05), km @ Matrix.Rotation(math.radians(35 * ki - 20), 4, "Z") @ Matrix.Translation((0, 0.02, 0.06)), bevel=0.008, segs=1, mat_idx=5)
        # Pushbuttons with collar (2 red emergency buttons on outer bays)
        for bi in range(4):
            bx = -1.25 + bi * 0.36
            bm_loc = sub_m @ Matrix.Translation((bx, 0.28, 0.06))
            make_cylinder(bm, 0.085, 0.06, bm_loc, segs=12, mat_idx=2)
            b_mat_idx = 4 if (bi == 0 and px != 0.0) else 3
            make_cylinder(bm, 0.060, 0.10, bm_loc @ Matrix.Translation((0, 0, 0.04)), segs=12, mat_idx=b_mat_idx)

    # Raised upper meter bridge deck behind apron (for CRT monitors to sit on)
    make_beveled_box(bm, (11.8, 1.95, 0.56), Matrix.Translation((0.0, 0.72, 3.63)), bevel=0.05, segs=2, mat_idx=1)

    # Rear safety grab bar & cable tray
    make_beveled_box(bm, (11.6, 0.30, 0.22), Matrix.Translation((0.0, 1.85, 3.12)), bevel=0.03, segs=1, mat_idx=1)

    # 5. Three angled industrial CRT monitors along the top deck
    # Yaw angles: left monitor turns inward (+20 deg around Z toward operator right),
    # center monitor straight (0 deg), right monitor turns inward (-20 deg).
    # Note: operator stands at -Y facing +Y, so monitor face normal points toward -Y!
    monitor_specs = [
        ("Screen1", -3.95, 0.50, 5.18, math.radians(-20.0), math.radians(-6.0)),
        ("Screen2", 0.00, 0.85, 5.18, 0.0, math.radians(-6.0)),
        ("Screen3", 3.95, 0.50, 5.18, math.radians(20.0), math.radians(-6.0)),
    ]

    screens_meta = []

    for s_name, mx, my, mz, yaw, pitch in monitor_specs:
        # Base swivel yoke on top deck (Z = 3.91 -> 4.25)
        yoke_base = Matrix.Translation((mx, my, 3.95)) @ Matrix.Rotation(yaw, 4, "Z")
        make_cylinder(bm, 0.62, 0.16, yoke_base, segs=20, mat_idx=1)
        make_cylinder(bm, 0.34, 0.28, yoke_base @ Matrix.Translation((0, 0, 0.20)), segs=16, mat_idx=3)

        # Monitor local frame: center of screen glass sits at (0, -0.78, 0) in monitor frame
        mon_m = Matrix.Translation((mx, my, mz)) @ Matrix.Rotation(yaw, 4, "Z") @ Matrix.Rotation(pitch, 4, "X")

        # Main CRT outer enamel shell (behind the glass face)
        shell_w = SCREEN_W + 0.58  # 3.58
        shell_h = SCREEN_H + 0.62  # 2.495
        make_beveled_box(bm, (shell_w, 1.48, shell_h), mon_m @ Matrix.Translation((0.0, 0.0, -0.06)), bevel=0.07, segs=2, mat_idx=0)
        # Rear cathode tube bump + cooling ribs
        make_beveled_box(bm, (2.35, 0.85, 1.72), mon_m @ Matrix.Translation((0.0, 1.12, -0.04)), bevel=0.09, segs=2, mat_idx=1)
        for ri in range(6):
            rx = -0.95 + ri * 0.38
            make_beveled_box(bm, (0.08, 0.68, 1.48), mon_m @ Matrix.Translation((rx, 1.18, -0.04)), bevel=0.01, segs=1, mat_idx=2)

        # Recessed gunmetal bezel frame around the 3.0 x 1.875 aperture (leaves clear flat glass hole!)
        frame_y = -0.78
        rim_thick = 0.28
        rim_depth = 0.26
        # Top & bottom bezel bars
        make_beveled_box(bm, (SCREEN_W + rim_thick * 2, rim_depth, rim_thick), mon_m @ Matrix.Translation((0, frame_y, SCREEN_H * 0.5 + rim_thick * 0.5)), bevel=0.03, segs=1, mat_idx=1)
        make_beveled_box(bm, (SCREEN_W + rim_thick * 2, rim_depth, rim_thick + 0.14), mon_m @ Matrix.Translation((0, frame_y, -SCREEN_H * 0.5 - (rim_thick + 0.14) * 0.5)), bevel=0.03, segs=1, mat_idx=1)
        # Left & right bezel bars
        make_beveled_box(bm, (rim_thick, rim_depth, SCREEN_H), mon_m @ Matrix.Translation((-SCREEN_W * 0.5 - rim_thick * 0.5, frame_y, 0)), bevel=0.03, segs=1, mat_idx=1)
        make_beveled_box(bm, (rim_thick, rim_depth, SCREEN_H), mon_m @ Matrix.Translation((SCREEN_W * 0.5 + rim_thick * 0.5, frame_y, 0)), bevel=0.03, segs=1, mat_idx=1)

        # Protective top sun-hood visor
        make_beveled_box(
            bm,
            (shell_w + 0.08, 0.54, 0.10),
            mon_m @ Matrix.Translation((0, -0.96, SCREEN_H * 0.5 + 0.28)) @ Matrix.Rotation(math.radians(8), 4, "X"),
            bevel=0.02,
            segs=1,
            mat_idx=1,
        )
        # Side visor ears
        for es in (-1, 1):
            make_beveled_box(
                bm,
                (0.08, 0.44, 0.58),
                mon_m @ Matrix.Translation((es * (shell_w * 0.5 + 0.01), -0.92, SCREEN_H * 0.5 + 0.02)),
                bevel=0.015,
                segs=1,
                mat_idx=1,
            )

        # Bottom CRT tuning knobs & recessed indicator lamp housing
        for ki in range(3):
            kx = 0.72 + ki * 0.34
            make_cylinder(
                bm,
                0.085,
                0.12,
                mon_m @ Matrix.Translation((kx, frame_y - 0.16, -SCREEN_H * 0.5 - 0.20)) @ Matrix.Rotation(math.radians(90), 4, "X"),
                segs=12,
                mat_idx=2,
            )
        # Red pilot cap on left lower rail
        make_cylinder(
            bm,
            0.055,
            0.08,
            mon_m @ Matrix.Translation((-1.28, frame_y - 0.15, -SCREEN_H * 0.5 - 0.20)) @ Matrix.Rotation(math.radians(90), 4, "X"),
            segs=10,
            mat_idx=4,
        )
        # Vent slots on lower rail
        for vi in range(5):
            vx = -1.00 + vi * 0.10
            make_beveled_box(bm, (0.045, 0.06, 0.18), mon_m @ Matrix.Translation((vx, frame_y - 0.13, -SCREEN_H * 0.5 - 0.20)), bevel=0.005, segs=1, mat_idx=2)

        # Exact screen plane center in Blender local coords
        glass_m = mon_m @ Matrix.Translation((0.0, frame_y + 0.03, 0.0))
        g_pos = glass_m.translation
        # Screen Front face normal points along monitor local -Y (toward operator)
        g_norm = (glass_m.to_3x3() @ Vector((0.0, -1.0, 0.0))).normalized()
        g_up = (glass_m.to_3x3() @ Vector((0.0, 0.0, 1.0))).normalized()
        g_right = (glass_m.to_3x3() @ Vector((1.0, 0.0, 0.0))).normalized()

        # Convert Blender (x, y, z) -> Roblox glTF Y-up (x, z, -y)
        def to_rbx(vec):
            return [round(float(vec.x), 4), round(float(vec.z), 4), round(float(-vec.y), 4)]

        screens_meta.append({
            "Name": s_name,
            "Size": [SCREEN_W, SCREEN_H, 0.06],
            "BlenderPos": [round(float(g_pos.x), 4), round(float(g_pos.y), 4), round(float(g_pos.z), 4)],
            "RobloxPos": to_rbx(g_pos),
            "RobloxNormal": to_rbx(g_norm),
            "RobloxUp": to_rbx(g_up),
            "RobloxRight": to_rbx(g_right),
            "YawDeg": round(math.degrees(yaw), 2),
            "PitchDeg": round(math.degrees(pitch), 2),
        })

    # Convert desk bmesh to object
    mesh = bpy.data.meshes.new("ReactorDispatchDesk_Mesh")
    bm.to_mesh(mesh)
    bm.free()

    desk_obj = bpy.data.objects.new("ReactorDispatchDesk", mesh)
    bpy.context.collection.objects.link(desk_obj)
    for m in mats:
        desk_obj.data.materials.append(m)

    # 6. Rear braided power cables from the 3 monitors down into the back tray
    cable_objs = []
    for ci, mx in enumerate((-3.95, 0.0, 3.95)):
        pts = [
            (mx - 0.35, 1.80, 4.95),
            (mx - 0.48, 2.28, 4.15),
            (mx - 0.25, 2.22, 3.18),
            (mx * 0.5, 2.02, 2.10),
        ]
        c_obj = make_cable(f"Cable_{ci + 1}", pts, 0.075, mats[2])
        cable_objs.append(c_obj)
        pts2 = [
            (mx + 0.35, 1.80, 4.88),
            (mx + 0.45, 2.22, 4.10),
            (mx + 0.18, 2.16, 3.14),
            (mx * 0.65, 1.98, 1.95),
        ]
        c_obj2 = make_cable(f"Cable_{ci + 1}b", pts2, 0.055, mats[3])
        cable_objs.append(c_obj2)

    # Join cables into main desk mesh for a single clean MeshPart/UV atlas!
    bpy.ops.object.select_all(action="DESELECT")
    desk_obj.select_set(True)
    for c in cable_objs:
        c.select_set(True)
    bpy.context.view_layer.objects.active = desk_obj
    bpy.ops.object.join()

    # Check triangle count
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.quads_convert_to_tris()
    bpy.ops.object.mode_set(mode="OBJECT")
    tri_count = len(desk_obj.data.polygons)
    print(f"[build_desk] Triangle count: {tri_count}")

    # UV unwrap cleanly with smart project
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(66), island_margin=0.008, scale_to_bounds=True)
    bpy.ops.object.mode_set(mode="OBJECT")

    # Save screens metadata
    meta_path = os.path.join(SRC_DIR, "screens_meta.json")
    with open(meta_path, "w", encoding="utf-8") as f:
        json.dump({"Triangles": tri_count, "Screens": screens_meta}, f, indent=2)

    return desk_obj, mats, screens_meta


def bake_pbr_atlas(desk_obj, mats):
    res = 1024
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = 16
    scene.cycles.use_denoising = False

    def create_target_image(name, is_data=False):
        img = bpy.data.images.new(name, width=res, height=res, alpha=False, float_buffer=False)
        img.colorspace_settings.name = "Non-Color" if is_data else "sRGB"
        return img

    img_col = create_target_image("Desk_Color", is_data=False)
    img_rough = create_target_image("Desk_Rough", is_data=True)
    img_metal = create_target_image("Desk_Metal", is_data=True)
    img_norm = create_target_image("Desk_Normal", is_data=True)

    # Add active bake target image node to every material
    temp_nodes = {}
    for m in mats:
        nt = m.node_tree
        node = nt.nodes.new("ShaderNodeTexImage")
        node.name = "__BAKE_TARGET__"
        nt.nodes.active = node
        temp_nodes[m.name] = node

    bpy.ops.object.select_all(action="DESELECT")
    desk_obj.select_set(True)
    bpy.context.view_layer.objects.active = desk_obj

    def do_bake(img, bake_type, pass_filter=None):
        for m in mats:
            n = temp_nodes[m.name]
            n.image = img
            m.node_tree.nodes.active = n
        scene.render.bake.margin = 6
        if pass_filter:
            bpy.ops.object.bake(type=bake_type, pass_filter=pass_filter, use_clear=True)
        else:
            bpy.ops.object.bake(type=bake_type, use_clear=True)

    print("[bake] Baking Base Color...")
    do_bake(img_col, "DIFFUSE", pass_filter={"COLOR"})
    print("[bake] Baking Roughness...")
    do_bake(img_rough, "ROUGHNESS")
    print("[bake] Baking Normal...")
    do_bake(img_norm, "NORMAL")

    # Bake Metallic via temporary Emission override
    print("[bake] Baking Metallic...")
    saved_links = {}
    emit_nodes = {}
    for m in mats:
        nt = m.node_tree
        out = next(n for n in nt.nodes if n.type == "OUTPUT_MATERIAL")
        bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
        saved_links[m.name] = out.inputs["Surface"].links[0].from_socket
        em = nt.nodes.new("ShaderNodeEmission")
        met_val = bsdf.inputs["Metallic"].default_value
        em.inputs["Color"].default_value = (met_val, met_val, met_val, 1.0)
        nt.links.new(em.outputs["Emission"], out.inputs["Surface"])
        emit_nodes[m.name] = em
    do_bake(img_metal, "EMIT")
    for m in mats:
        nt = m.node_tree
        out = next(n for n in nt.nodes if n.type == "OUTPUT_MATERIAL")
        nt.links.new(saved_links[m.name], out.inputs["Surface"])
        nt.nodes.remove(emit_nodes[m.name])

    # Pack ORM (R=1.0 AO unused, G=Roughness, B=Metallic) or save PNGs directly
    for img, fname in [
        (img_col, "DeskColor.png"),
        (img_rough, "DeskRough.png"),
        (img_metal, "DeskMetal.png"),
        (img_norm, "DeskNormal.png"),
    ]:
        fpath = os.path.join(OUT_DIR, fname)
        img.filepath_raw = fpath
        img.file_format = "PNG"
        img.save()

    # Rebuild single clean glTF-ready PBR material using the baked textures!
    baked_mat = bpy.data.materials.new("ReactorDispatchDesk_PBR")
    baked_mat.use_nodes = True
    nt = baked_mat.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])

    t_col = nt.nodes.new("ShaderNodeTexImage")
    t_col.image = bpy.data.images.load(os.path.join(OUT_DIR, "DeskColor.png"), check_existing=True)
    t_col.image.colorspace_settings.name = "sRGB"
    nt.links.new(t_col.outputs["Color"], bsdf.inputs["Base Color"])

    t_rgh = nt.nodes.new("ShaderNodeTexImage")
    t_rgh.image = bpy.data.images.load(os.path.join(OUT_DIR, "DeskRough.png"), check_existing=True)
    t_rgh.image.colorspace_settings.name = "Non-Color"
    nt.links.new(t_rgh.outputs["Color"], bsdf.inputs["Roughness"])

    t_met = nt.nodes.new("ShaderNodeTexImage")
    t_met.image = bpy.data.images.load(os.path.join(OUT_DIR, "DeskMetal.png"), check_existing=True)
    t_met.image.colorspace_settings.name = "Non-Color"
    nt.links.new(t_met.outputs["Color"], bsdf.inputs["Metallic"])

    t_nrm = nt.nodes.new("ShaderNodeTexImage")
    t_nrm.image = bpy.data.images.load(os.path.join(OUT_DIR, "DeskNormal.png"), check_existing=True)
    t_nrm.image.colorspace_settings.name = "Non-Color"
    nrm_node = nt.nodes.new("ShaderNodeNormalMap")
    nrm_node.inputs["Strength"].default_value = 1.0
    nt.links.new(t_nrm.outputs["Color"], nrm_node.inputs["Color"])
    nt.links.new(nrm_node.outputs["Normal"], bsdf.inputs["Normal"])

    desk_obj.data.materials.clear()
    desk_obj.data.materials.append(baked_mat)
    for p in desk_obj.data.polygons:
        p.material_index = 0

    return baked_mat


def render_previews(screens_meta):
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = 24
    scene.cycles.use_denoising = False
    scene.render.resolution_x = 1024
    scene.render.resolution_y = 640
    scene.render.image_settings.file_format = "PNG"

    # Subtle industrial studio lighting
    world = bpy.data.worlds.new("PreviewWorld")
    scene.world = world
    world.use_nodes = True
    bg = world.node_tree.nodes["Background"]
    bg.inputs["Color"].default_value = (0.04, 0.05, 0.055, 1.0)
    bg.inputs["Strength"].default_value = 0.8

    # Temporary placeholder phosphor screen panes ONLY for preview render
    tmp_panes = []
    pane_mat = bpy.data.materials.new("PreviewScreenGlow")
    pane_mat.use_nodes = True
    bsdf = pane_mat.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = (0.02, 0.06, 0.05, 1.0)
    bsdf.inputs["Emission Color"].default_value = (0.18, 0.55, 0.44, 1.0)
    bsdf.inputs["Emission Strength"].default_value = 1.6
    for sm in screens_meta:
        bm_p = bmesh.new()
        bx, by, bz = sm["BlenderPos"]
        yaw = math.radians(sm["YawDeg"])
        pitch = math.radians(sm["PitchDeg"])
        m4 = Matrix.Translation((bx, by, bz)) @ Matrix.Rotation(yaw, 4, "Z") @ Matrix.Rotation(pitch, 4, "X")
        make_beveled_box(bm_p, (SCREEN_W, 0.05, SCREEN_H), m4, bevel=0.0, mat_idx=0)
        pm = bpy.data.meshes.new("TmpPane_" + sm["Name"])
        bm_p.to_mesh(pm)
        bm_p.free()
        po = bpy.data.objects.new("TmpPane_" + sm["Name"], pm)
        bpy.context.collection.objects.link(po)
        po.data.materials.append(pane_mat)
        tmp_panes.append(po)

    # Lights
    def add_area(loc, rot_deg, energy, size, col):
        ld = bpy.data.lights.new("L", type="AREA")
        ld.energy = energy
        ld.size = size
        ld.color = col
        lo = bpy.data.objects.new("L", ld)
        lo.location = loc
        lo.rotation_euler = tuple(math.radians(a) for a in rot_deg)
        bpy.context.collection.objects.link(lo)

    add_area((-4.0, -7.5, 9.0), (52, 0, -28), 380, 5.0, (1.0, 0.88, 0.72))
    add_area((5.5, -5.0, 7.0), (58, 0, 42), 200, 4.0, (0.66, 0.84, 0.92))
    add_area((0.0, 7.5, 8.5), (-52, 0, 0), 260, 5.0, (1.0, 0.72, 0.48))

    cam_d = bpy.data.cameras.new("Cam")
    cam_d.lens = 30
    cam = bpy.data.objects.new("Cam", cam_d)
    bpy.context.collection.objects.link(cam)
    scene.camera = cam

    def aim_cam(loc, target, out_path):
        cam.location = Vector(loc)
        direction = Vector(target) - cam.location
        cam.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()
        scene.render.filepath = out_path
        bpy.ops.render.render(write_still=True)

    aim_cam((5.2, -9.8, 6.2), (0.0, 0.3, 3.8), os.path.join(SRC_DIR, "preview_front.png"))
    aim_cam((0.0, -6.2, 5.5), (0.0, 0.6, 4.7), os.path.join(SRC_DIR, "preview_operator.png"))

    # Remove temporary preview panes before GLB export!
    for po in tmp_panes:
        bpy.data.objects.remove(po, do_unlink=True)


def export_glb(desk_obj):
    bpy.ops.object.select_all(action="DESELECT")
    desk_obj.select_set(True)
    bpy.context.view_layer.objects.active = desk_obj
    glb_path = os.path.join(OUT_DIR, "ReactorDispatchDesk.glb")
    bpy.ops.export_scene.gltf(
        filepath=glb_path,
        use_selection=True,
        export_format="GLB",
        export_yup=True,
        export_apply=True,
        export_texcoords=True,
        export_normals=True,
        export_materials="EXPORT",
    )
    print(f"[export] Wrote {glb_path} ({os.path.getsize(glb_path)} bytes)")
    blend_path = os.path.join(SRC_DIR, "ReactorDispatchDesk.blend")
    bpy.ops.wm.save_as_mainfile(filepath=blend_path)
    print(f"[export] Saved {blend_path}")


def main():
    clear_scene()
    desk_obj, mats, screens_meta = build_console()
    bake_pbr_atlas(desk_obj, mats)
    render_previews(screens_meta)
    export_glb(desk_obj)


if __name__ == "__main__":
    main()
