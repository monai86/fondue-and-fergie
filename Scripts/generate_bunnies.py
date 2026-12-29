import math
import os
import bpy
import bmesh
from mathutils import Vector
import numpy as np

OUT_DIR = "/Users/porschecaa/.gemini/antigravity/scratch/FondueAndFergie/Resources/Models"
PREVIEW_DIR = "/Users/porschecaa/.gemini/antigravity/brain/11e643a3-eb60-42fe-9be8-3e4e380a8c57/scratch/renders"
os.makedirs(OUT_DIR, exist_ok=True)
os.makedirs(PREVIEW_DIR, exist_ok=True)


def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def set_smooth(obj):
    if obj.type != 'MESH':
        return
    mesh = obj.data
    n = len(mesh.polygons)
    if n > 0:
        mesh.polygons.foreach_set("use_smooth", [True] * n)
    mesh.update()


def add_subsurf(obj, levels=1):
    mod = obj.modifiers.new(name="Subsurf", type='SUBSURF')
    mod.levels = levels
    mod.render_levels = levels
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.modifier_apply(modifier=mod.name)
    set_smooth(obj)


def make_image_texture(name, pixels_rgba, width, height):
    img = bpy.data.images.new(name=name, width=width, height=height, alpha=True)
    flat = np.clip(pixels_rgba, 0.0, 1.0).astype(np.float32).ravel()
    img.pixels.foreach_set(flat)
    img.pack()
    return img


def make_principled_material(
    name,
    base_color=None,
    image=None,
    roughness=0.90,
    sheen=0.65,
    specular=0.18,
    emission_color=None,
    emission_strength=0.0,
):
    mat = bpy.data.materials.new(name=name)
    nt = mat.node_tree
    nt.nodes.clear()

    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])

    if image is not None:
        tex = nt.nodes.new("ShaderNodeTexImage")
        tex.image = image
        nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    elif base_color is not None:
        bsdf.inputs["Base Color"].default_value = base_color

    bsdf.inputs["Roughness"].default_value = roughness
    if "Specular IOR Level" in bsdf.inputs:
        bsdf.inputs["Specular IOR Level"].default_value = specular
    if "Sheen Weight" in bsdf.inputs:
        bsdf.inputs["Sheen Weight"].default_value = sheen
    if "Sheen Roughness" in bsdf.inputs:
        bsdf.inputs["Sheen Roughness"].default_value = 0.72
    if emission_color is not None and emission_strength > 0:
        if "Emission Color" in bsdf.inputs:
            bsdf.inputs["Emission Color"].default_value = emission_color
        if "Emission Strength" in bsdf.inputs:
            bsdf.inputs["Emission Strength"].default_value = emission_strength
    return mat


def generate_body_fur_image(is_fondue: bool, width=256, height=256):
    """Lifelike soft fur texture: Fondue's chinchilla agouti grey + speckled belly, Fergie's pure snowy fluff."""
    rng = np.random.default_rng(101 if is_fondue else 202)
    yy, xx = np.mgrid[0:height, 0:width].astype(np.float32)
    u = xx / width
    v = yy / height

    # Layered organic fur streaks (fine directional hair strokes!)
    streaks = rng.normal(0.0, 0.045, size=(height, width)).astype(np.float32)
    for shift in (1, 2, 3, -1, -2):
        streaks += np.roll(streaks, shift, axis=0) * 0.45
    streaks /= 3.2

    mottle = (
        0.5
        + 0.24 * np.sin(u * 2 * np.pi * 4.0 + 0.6) * np.cos(v * 2 * np.pi * 3.0)
        + 0.16 * np.sin((u * 3.0 + v * 2.0) * 2 * np.pi * 3.0 + 1.1)
        + 0.12 * np.cos((u * 5.0 - v * 3.0) * 2 * np.pi * 2.0)
    )

    rgb = np.zeros((height, width, 3), dtype=np.float32)
    if is_fondue:
        # Fondue: authentic chinchilla grey agouti (darker back, frosty silver sides, light speckled belly!)
        base = np.array([0.48, 0.47, 0.50], dtype=np.float32)
        light = np.array([0.74, 0.73, 0.75], dtype=np.float32)
        dark = np.array([0.24, 0.23, 0.27], dtype=np.float32)
        belly = np.array([0.82, 0.81, 0.80], dtype=np.float32)

        t = np.clip(0.5 + (mottle - 0.5) * 0.85 + streaks * 1.4, 0.0, 1.0)
        for c in range(3):
            rgb[:, :, c] = base[c] * 0.58 + (dark[c] * (1.0 - t) + light[c] * t) * 0.42

        # Richer charcoal-grey dorsal saddle along back (v > 0.62)
        back_mask = np.clip((v - 0.58) / 0.35, 0.0, 1.0)
        for c in range(3):
            rgb[:, :, c] *= (1.0 - 0.18 * back_mask)

        # Light chest & belly fur (clean soft gradient without checkerboard thigh artifact!)
        du = np.abs(u - 0.5)
        chest_mask = np.exp(-((du / 0.16) ** 2)) * np.exp(-(((v - 0.38) / 0.24) ** 2))
        belly_mask = np.clip((0.28 - v) / 0.20, 0.0, 1.0)
        soft_patch = np.clip(np.maximum(chest_mask * 0.80, belly_mask * 0.85), 0.0, 1.0)
        for c in range(3):
            rgb[:, :, c] = rgb[:, :, c] * (1.0 - soft_patch) + belly[c] * soft_patch
    else:
        # Fergie: Pure snowy white plush fur with ultra-delicate cool-white hair grain (zero yellow/cream tint!)
        base = np.array([0.992, 0.992, 0.996], dtype=np.float32)
        soft_shadow = np.array([0.935, 0.94, 0.955], dtype=np.float32)
        t = np.clip(0.55 + (mottle - 0.5) * 0.35 + streaks * 0.85, 0.0, 1.0)
        for c in range(3):
            rgb[:, :, c] = soft_shadow[c] * (1.0 - t) + base[c] * t

    rgba = np.ones((height, width, 4), dtype=np.float32)
    rgba[:, :, :3] = np.clip(rgb, 0.0, 1.0)
    return make_image_texture("fondue_body_tex" if is_fondue else "fergie_body_tex", rgba, width, height)


def generate_head_face_image(is_fondue: bool, width=512, height=256):
    """Realistic-cute painted face fur texture mapped seamlessly onto the sculpted rabbit head."""
    yy, xx = np.mgrid[0:height, 0:width].astype(np.float32)
    u = xx / width
    v = yy / height

    theta = (u - 0.5) * 2.0 * np.pi
    phi = (v - 0.5) * np.pi
    sx = np.cos(phi) * np.sin(theta)
    sy = -np.cos(phi) * np.cos(theta)
    sz = np.sin(phi)

    rng = np.random.default_rng(777 if is_fondue else 888)
    streaks = rng.normal(0.0, 0.035, size=(height, width)).astype(np.float32)
    streaks = (streaks + np.roll(streaks, 1, axis=0) + np.roll(streaks, -1, axis=0) + np.roll(streaks, 2, axis=0)) / 4.0

    mottle = (
        0.5
        + 0.24 * np.sin(sx * 9.0 + sz * 7.0)
        + 0.16 * np.cos(sy * 10.0 - sx * 8.0)
    )

    rgb = np.zeros((height, width, 3), dtype=np.float32)
    if is_fondue:
        # Fondue: Authentic Holland Lop chinchilla silver-grey with frosty white eye-rings, darker nose-bridge, soft cheeks!
        base = np.array([0.47, 0.46, 0.50], dtype=np.float32)
        light = np.array([0.74, 0.73, 0.75], dtype=np.float32)
        dark = np.array([0.26, 0.25, 0.29], dtype=np.float32)
        t = np.clip(0.5 + (mottle - 0.5) * 0.75 + streaks * 1.4, 0.0, 1.0)
        for c in range(3):
            rgb[:, :, c] = base[c] * 0.60 + (dark[c] * (1.0 - t) + light[c] * t) * 0.40

        # Natural Holland Lop darker charcoal shading down the nose bridge & crown center
        bridge = np.exp(-((sx / 0.20) ** 2 + ((sy + 0.92) / 0.30) ** 2 + ((sz - 0.10) / 0.30) ** 2))
        for c in range(3):
            rgb[:, :, c] *= (1.0 - 0.22 * bridge)

        # Subtle frosted lighter fur ring around Fondue's eyes (real chinchilla lop trait!)
        frost_col = np.array([0.78, 0.77, 0.79], dtype=np.float32)
        for side in (-1.0, 1.0):
            ed2 = ((sx - side * 0.58) / 0.18) ** 2 + ((sy + 0.77) / 0.22) ** 2 + ((sz - 0.02) / 0.16) ** 2
            fmask = np.exp(-(ed2 ** 1.6)) * 0.45
            for c in range(3):
                rgb[:, :, c] = rgb[:, :, c] * (1.0 - fmask) + frost_col[c] * fmask

        # Frosty-white chin & lower muzzle fur
        muzzle_d2 = (sx / 0.30) ** 2 + ((sy + 0.95) / 0.34) ** 2 + ((sz + 0.26) / 0.21) ** 2
        muzzle_mask = np.clip(np.exp(-(muzzle_d2 ** 1.6)), 0.0, 1.0)
        muzzle_col = np.array([0.84, 0.83, 0.83], dtype=np.float32)
        for c in range(3):
            rgb[:, :, c] = rgb[:, :, c] * (1.0 - muzzle_mask * 0.82) + muzzle_col[c] * (muzzle_mask * 0.82)

        # Very delicate soft pink blush on cheeks
        blush_col = np.array([0.84, 0.60, 0.64], dtype=np.float32)
        for side in (-1.0, 1.0):
            bd2 = ((sx - side * 0.64) / 0.15) ** 2 + ((sy + 0.70) / 0.22) ** 2 + ((sz + 0.24) / 0.09) ** 2
            bmask = np.exp(-bd2) * 0.32
            for c in range(3):
                rgb[:, :, c] = rgb[:, :, c] * (1.0 - bmask) + blush_col[c] * bmask
    else:
        # Fergie: Pure snowy white fluffy coat + her iconic soft apricot/peach rings around BOTH eyes!
        base = np.array([0.992, 0.992, 0.996], dtype=np.float32)
        soft = np.array([0.94, 0.945, 0.96], dtype=np.float32)
        t = np.clip(0.55 + (mottle - 0.5) * 0.30 + streaks * 0.8, 0.0, 1.0)
        for c in range(3):
            rgb[:, :, c] = soft[c] * (1.0 - t) + base[c] * t

        # Fergie's exact warm apricot/tan fur rings around her eyes (matching photo & video!)
        ring_col = np.array([0.86, 0.62, 0.43], dtype=np.float32)
        for side in (-1.0, 1.0):
            ed2 = ((sx - side * 0.57) / 0.19) ** 2 + ((sy + 0.78) / 0.24) ** 2 + ((sz - 0.01) / 0.18) ** 2
            ring_mask = np.clip(np.exp(-(ed2 ** 1.65)), 0.0, 1.0) * 0.86
            for c in range(3):
                rgb[:, :, c] = rgb[:, :, c] * (1.0 - ring_mask) + ring_col[c] * ring_mask

        # Delicate rosy cheek tint
        blush_col = np.array([0.98, 0.76, 0.77], dtype=np.float32)
        for side in (-1.0, 1.0):
            bd2 = ((sx - side * 0.62) / 0.14) ** 2 + ((sy + 0.70) / 0.20) ** 2 + ((sz + 0.25) / 0.08) ** 2
            bmask = np.exp(-bd2) * 0.28
            for c in range(3):
                rgb[:, :, c] = rgb[:, :, c] * (1.0 - bmask) + blush_col[c] * bmask

    rgba = np.ones((height, width, 4), dtype=np.float32)
    rgba[:, :, :3] = np.clip(rgb, 0.0, 1.0)
    return make_image_texture("fondue_head_tex" if is_fondue else "fergie_head_tex", rgba, width, height)


def generate_ear_gradient_image(name, root_rgb, tip_rgb, width=128, height=128):
    yy, xx = np.mgrid[0:height, 0:width].astype(np.float32)
    v = yy / height
    t = np.clip((v - 0.20) / 0.80, 0.0, 1.0) ** 1.25
    root = np.array(root_rgb, dtype=np.float32)
    tip = np.array(tip_rgb, dtype=np.float32)
    rgba = np.ones((height, width, 4), dtype=np.float32)
    for c in range(3):
        rgba[:, :, c] = root[c] * (1.0 - t) + tip[c] * t
    return make_image_texture(name, rgba, width, height)


def create_sculpted_mesh(name, deform_fn, cuts=3, subsurf_levels=1):
    mesh = bpy.data.meshes.new(name + "_mesh")
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)

    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.subdivide_edges(bm, edges=bm.edges[:], cuts=cuts, use_grid_fill=True)

    unit_dirs = {}
    for v in bm.verts:
        p = v.co.normalized()
        unit_dirs[v] = p.copy()
        v.co = deform_fn(p)

    uv_layer = bm.loops.layers.uv.new("UVMap")
    for face in bm.faces:
        for loop in face.loops:
            n = unit_dirs[loop.vert]
            u = 0.5 + math.atan2(n.x, -n.y) / (2.0 * math.pi)
            v_coord = 0.5 + math.asin(max(-1.0, min(1.0, n.z))) / math.pi
            loop[uv_layer].uv = (float(u), float(v_coord))

    bm.to_mesh(mesh)
    bm.free()
    if subsurf_levels > 0:
        add_subsurf(obj, levels=subsurf_levels)
    else:
        set_smooth(obj)
    return obj


def build_rabbit_head_mesh(name, is_fondue):
    """
    More lifelike, realistic-cute Holland Lop & Lionhead rabbit skull!
    Features: fuller snout bridge, twin soft whisker pads, natural cheek fullness,
    subtle crown tuft for Fergie, and gentle organic fur softness!
    """
    def deform(p: Vector) -> Vector:
        x, y, z = p.x, p.y, p.z

        # Real Holland Lop has a slightly broader, flatter brachycephalic face;
        # Fergie has a slightly softer oval fluffy Lionhead head with cheek ruff!
        sx = 0.39 if is_fondue else 0.375
        sy = 0.425 if is_fondue else 0.415
        sz = 0.355 if is_fondue else 0.345

        px = x * sx
        py = y * sy
        pz = z * sz

        # 1. Realistic rabbit cheek jowls (wider at lower cheeks, tapering gently toward forehead)
        cheek_mask = math.exp(-((z + 0.22) / 0.38) ** 2) * math.exp(-((y + 0.14) / 0.62) ** 2)
        px *= (1.0 + (0.18 if is_fondue else 0.20) * cheek_mask)

        # 2. Gentle crown dome (slightly narrower on top like a real rabbit skull!)
        if z > 0.0:
            px *= (1.0 - 0.15 * (z ** 1.5))

        # 3. Sculpted realistic rabbit snout (Holland Lop Fondue has a shorter, rounder brachycephalic snout!)
        snout_len = 0.078 if is_fondue else 0.095
        snout_bridge = math.exp(-((x) / 0.36) ** 2) * math.exp(-((z + 0.12) / 0.34) ** 2) * (max(0.0, -y) ** 1.6)
        py -= snout_len * snout_bridge
        pz -= 0.020 * snout_bridge

        # 4. Twin cute plump rabbit whisker pads (left & right of the nose!)
        for side in (-1.0, 1.0):
            pad_d2 = ((x - side * 0.20) / 0.22) ** 2 + ((y + 0.90) / 0.30) ** 2 + ((z + 0.28) / 0.18) ** 2
            pad = math.exp(-pad_d2)
            py -= 0.032 * pad
            px += side * 0.020 * pad
            pz -= 0.010 * pad

        # 5. Subtle natural eye sockets on the front-sides of the head (realistic rabbit eye placement!)
        for side in (-1.0, 1.0):
            d2 = (x - side * 0.57) ** 2 + (y + 0.78) ** 2 + (z - 0.01) ** 2
            socket = math.exp(-d2 / 0.042)
            px -= x * 0.015 * socket
            py -= y * 0.015 * socket

        # 6. Soft gentle fur cheek-ruff & forehead fluff for Fergie (Lionhead look!)
        if not is_fondue:
            ruff = math.exp(-((abs(x) - 0.80) / 0.34) ** 2) * math.exp(-((z + 0.16) / 0.35) ** 2)
            px += math.copysign(0.042 * ruff, x)
            # Soft fluffy crown crest between her ears
            crest = math.exp(-(x * x / 0.16 + (y + 0.08) ** 2 / 0.18)) * (max(0.0, z) ** 2.1)
            pz += 0.042 * crest
            # Subtle organic fur wave on Fergie's cheeks
            wave = math.sin(z * 14.0) * math.cos(y * 10.0) * 0.008 * ruff
            px += math.copysign(wave, x)
        else:
            # Fondue's iconic velvety Holland Lop "crown" ridge between the drooping ears
            lop_crown = math.exp(-(x * x / 0.32 + (y + 0.02) ** 2 / 0.22)) * (max(0.0, z) ** 1.8)
            pz += 0.028 * lop_crown

        if z < -0.58:
            pz += (-0.58 - z) * 0.06

        return Vector((px, py, pz))

    return create_sculpted_mesh(name, deform, cuts=3, subsurf_levels=1)


def build_rabbit_body_mesh(name, is_fondue):
    """Lifelike plump rabbit body with natural arched back, rounded haunches, and fluffy chest dewlap."""
    def deform(p: Vector) -> Vector:
        x, y, z = p.x, p.y, p.z

        # Slightly more realistic elongated rabbit torso (not just a ball!)
        sx = 0.42 if is_fondue else 0.435
        sy = 0.59 if is_fondue else 0.58
        sz = 0.40 if is_fondue else 0.41

        px = x * sx
        py = y * sy
        pz = z * sz

        # Full rounded rear haunches (wider at hips/back +Y)
        rear = max(0.0, (y + 0.22) / 1.22)
        bottom = math.exp(-((z + 0.22) / 0.52) ** 2)
        px *= (1.0 + 0.20 * rear * bottom)

        # Classic rabbit curved spine arch (highest at rear-middle back!)
        back_arch = max(0.0, z) * math.exp(-((y - 0.20) / 0.54) ** 2)
        pz += 0.082 * back_arch

        # Taper shoulders slightly near neck so head sits naturally like a real rabbit!
        shoulder = max(0.0, -y - 0.15) * max(0.0, z + 0.2)
        px *= (1.0 - 0.12 * shoulder)

        # Soft flat belly
        if z < -0.44:
            pz = -0.44 * sz + (z + 0.44) * sz * 0.38

        # Plush chest ruff / dewlap
        chest = (max(0.0, -y) ** 1.4) * math.exp(-((z + 0.12) / 0.46) ** 2)
        py -= (0.048 if is_fondue else 0.082) * chest
        if not is_fondue:
            # Extra soft Lionhead skirt fluff along sides
            fluff = math.exp(-((z + 0.12) / 0.38) ** 2) * (0.5 + 0.5 * math.sin(y * 12.0))
            px *= (1.0 + 0.045 * fluff)

        return Vector((px, py, pz))

    return create_sculpted_mesh(name, deform, cuts=3, subsurf_levels=1)


def build_rabbit_ear_mesh(name, length=0.68, width=0.148, thickness=0.056, curve_forward=0.06, is_lop=True):
    """Soft, plush, anatomically rounded rabbit ear anchored at root (0,0,0), extending along +Z."""
    mesh = bpy.data.meshes.new(name + "_mesh")
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)

    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.subdivide_edges(bm, edges=bm.edges[:], cuts=2, use_grid_fill=True)

    for v in bm.verts:
        p = v.co.normalized()
        t = (p.z + 1.0) * 0.5
        base_round = math.sqrt(max(0.0, 1.0 - p.z * p.z))

        if is_lop:
            paddle_bias = 0.60 + 0.54 * (t ** 0.82)
        else:
            paddle_bias = 0.84 + 0.20 * math.sin(t * math.pi)

        px = p.x * width * paddle_bias
        py = p.y * thickness * (1.04 - 0.28 * t)
        pz = t * length

        cup = (1.0 - min(1.0, abs(p.x))) * 0.024 * base_round
        py += cup
        py -= curve_forward * (t ** 1.7)

        v.co = Vector((px, py, pz))

    uv_layer = bm.loops.layers.uv.new("UVMap")
    for face in bm.faces:
        for loop in face.loops:
            co = loop.vert.co
            u = 0.5 + (co.x / max(width * 2.4, 1e-4))
            v = max(0.0, min(1.0, co.z / max(length, 1e-4)))
            loop[uv_layer].uv = (float(u), float(v))

    bm.to_mesh(mesh)
    bm.free()
    add_subsurf(obj, levels=1)
    set_smooth(obj)
    return obj


def build_inner_ear_mesh(name, length=0.48, width=0.088, curve_forward=0.05):
    mesh = bpy.data.meshes.new(name + "_mesh")
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)

    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.subdivide_edges(bm, edges=bm.edges[:], cuts=2, use_grid_fill=True)

    for v in bm.verts:
        p = v.co.normalized()
        t = (p.z + 1.0) * 0.5
        t_world = 0.14 + t * 0.72
        px = p.x * width
        py = p.y * 0.017 - 0.030 - curve_forward * (t_world ** 1.7)
        pz = t_world * (length / 0.76)
        v.co = Vector((px, py, pz))

    bm.to_mesh(mesh)
    bm.free()
    add_subsurf(obj, levels=1)
    set_smooth(obj)
    return obj


def build_paw_mesh(name, radius_x=0.088, radius_y=0.115, radius_z=0.145, is_hind=False):
    def deform(p: Vector) -> Vector:
        x, y, z = p.x, p.y, p.z
        if is_hind:
            # Longer realistic furry rabbit hind foot!
            px = x * radius_x * (1.0 + 0.12 * max(0.0, -y))
            py = y * radius_y - 0.09
            pz = z * radius_z - 0.06
            if z < -0.35:
                pz = (-0.35 * radius_z - 0.06) + (z + 0.35) * radius_z * 0.35
            return Vector((px, py, pz))
        else:
            # Cute furry rabbit front leg + paw
            px = x * radius_x * (1.0 - 0.08 * max(0.0, z))
            py = y * radius_y - 0.03 * (1.0 - z)
            pz = z * radius_z - radius_z * 0.75
            if z < -0.45:
                pz = (-0.45 * radius_z - radius_z * 0.75) + (z + 0.45) * radius_z * 0.35
            return Vector((px, py, pz))

    return create_sculpted_mesh(name, deform, cuts=2, subsurf_levels=1)


def build_fluffy_tail_mesh(name):
    def deform(p: Vector) -> Vector:
        x, y, z = p.x, p.y, p.z
        puff = 1.0 + 0.055 * (math.sin(x * 6.0) * math.cos(z * 6.0))
        return Vector((x * 0.16 * puff, y * 0.19 * puff + 0.10, z * 0.165 * puff + 0.05))

    return create_sculpted_mesh(name, deform, cuts=2, subsurf_levels=1)


def build_cute_mouth_w(name, mat):
    curve_data = bpy.data.curves.new(name + "_curve", type='CURVE')
    curve_data.dimensions = '3D'
    curve_data.bevel_depth = 0.008
    curve_data.bevel_resolution = 2
    curve_data.resolution_u = 6

    for side in (-1.0, 1.0):
        spline = curve_data.splines.new('BEZIER')
        pts = [
            Vector((0.0, 0.0, 0.0)),
            Vector((side * 0.022, 0.008, -0.024)),
            Vector((side * 0.052, 0.022, -0.003)),
        ]
        spline.bezier_points.add(len(pts) - 1)
        for i, pt in enumerate(pts):
            bp = spline.bezier_points[i]
            bp.co = pt
            bp.handle_left_type = 'AUTO'
            bp.handle_right_type = 'AUTO'

    philtrum = curve_data.splines.new('POLY')
    philtrum.points.add(1)
    philtrum.points[0].co = (0.0, -0.003, 0.028, 1.0)
    philtrum.points[1].co = (0.0, 0.0, -0.002, 1.0)

    obj = bpy.data.objects.new(name, curve_data)
    bpy.context.collection.objects.link(obj)
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)
    bpy.ops.object.convert(target='MESH')
    obj = bpy.context.active_object
    obj.data.materials.append(mat)
    set_smooth(obj)
    return obj


def build_delicate_whiskers(name, mat):
    """Ultra-fine delicate curved rabbit whiskers (subtle & lifelike!)."""
    curve_data = bpy.data.curves.new(name + "_curve", type='CURVE')
    curve_data.dimensions = '3D'
    curve_data.bevel_depth = 0.0026
    curve_data.bevel_resolution = 1
    curve_data.resolution_u = 4

    for side in (-1.0, 1.0):
        for idx, (dz, droop, length) in enumerate([(0.015, 0.01, 0.16), (0.0, -0.012, 0.18), (-0.015, -0.028, 0.14)]):
            spline = curve_data.splines.new('BEZIER')
            pts = [
                Vector((side * 0.11, -0.42, -0.095 + dz)),
                Vector((side * (0.11 + length * 0.55), -0.405, -0.095 + dz + droop * 0.4)),
                Vector((side * (0.11 + length), -0.37, -0.095 + dz + droop)),
            ]
            spline.bezier_points.add(len(pts) - 1)
            for i, pt in enumerate(pts):
                bp = spline.bezier_points[i]
                bp.co = pt
                bp.handle_left_type = 'AUTO'
                bp.handle_right_type = 'AUTO'

    obj = bpy.data.objects.new(name, curve_data)
    bpy.context.collection.objects.link(obj)
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)
    bpy.ops.object.convert(target='MESH')
    obj = bpy.context.active_object
    obj.data.materials.append(mat)
    set_smooth(obj)
    return obj


def build_happy_eye_arc(name, mat):
    curve_data = bpy.data.curves.new(name + "_curve", type='CURVE')
    curve_data.dimensions = '3D'
    curve_data.bevel_depth = 0.012
    curve_data.bevel_resolution = 2
    curve_data.resolution_u = 6

    spline = curve_data.splines.new('BEZIER')
    pts = [
        Vector((-0.048, 0.014, -0.014)),
        Vector((0.0, -0.008, 0.020)),
        Vector((0.048, 0.014, -0.014)),
    ]
    spline.bezier_points.add(len(pts) - 1)
    for i, pt in enumerate(pts):
        bp = spline.bezier_points[i]
        bp.co = pt
        bp.handle_left_type = 'AUTO'
        bp.handle_right_type = 'AUTO'

    obj = bpy.data.objects.new(name, curve_data)
    bpy.context.collection.objects.link(obj)
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)
    bpy.ops.object.convert(target='MESH')
    obj = bpy.context.active_object
    obj.data.materials.append(mat)
    set_smooth(obj)
    return obj


def create_empty(name, location=(0, 0, 0), rotation=(0, 0, 0), parent=None):
    emp = bpy.data.objects.new(name, None)
    emp.location = location
    emp.rotation_euler = rotation
    bpy.context.collection.objects.link(emp)
    if parent is not None:
        emp.parent = parent
    return emp


def build_bunny_character(kind: str):
    is_fondue = (kind == "fondue")

    body_img = generate_body_fur_image(is_fondue=is_fondue)
    head_img = generate_head_face_image(is_fondue=is_fondue)

    if is_fondue:
        ear_img = generate_ear_gradient_image("fondue_ear_grad", root_rgb=(0.48, 0.47, 0.51), tip_rgb=(0.18, 0.17, 0.21))
        body_mat = make_principled_material("FondueBody", image=body_img, roughness=0.92, sheen=0.65)
        head_mat = make_principled_material("FondueHead", image=head_img, roughness=0.92, sheen=0.65)
        tail_mat = make_principled_material("FondueTail", base_color=(0.82, 0.81, 0.82, 1.0), roughness=0.92, sheen=0.6)
        paw_mat = make_principled_material("FonduePaw", base_color=(0.68, 0.65, 0.63, 1.0), roughness=0.90, sheen=0.5)
        ear_outer_mat = make_principled_material("FondueEarOuter", image=ear_img, roughness=0.90, sheen=0.6)
        ear_inner_mat = make_principled_material("FondueEarInner", base_color=(0.52, 0.46, 0.49, 1.0), roughness=0.90)
        nose_mat = make_principled_material("FondueNose", base_color=(0.74, 0.52, 0.56, 1.0), roughness=0.42, specular=0.4)
        whisker_mat = make_principled_material("FondueWhisker", base_color=(0.80, 0.79, 0.82, 1.0), roughness=0.5)
    else:
        ear_img = generate_ear_gradient_image("fergie_ear_grad", root_rgb=(0.995, 0.995, 0.998), tip_rgb=(0.90, 0.83, 0.76))
        body_mat = make_principled_material("FergieBody", image=body_img, roughness=0.90, sheen=0.70)
        head_mat = make_principled_material("FergieHead", image=head_img, roughness=0.90, sheen=0.70)
        tail_mat = make_principled_material("FergieTail", base_color=(1.0, 1.0, 1.0, 1.0), roughness=0.90, sheen=0.65)
        paw_mat = make_principled_material("FergiePaw", base_color=(0.985, 0.985, 0.992, 1.0), roughness=0.88, sheen=0.55)
        ear_outer_mat = make_principled_material("FergieEarOuter", image=ear_img, roughness=0.88, sheen=0.65)
        ear_inner_mat = make_principled_material("FergieEarInner", base_color=(0.97, 0.74, 0.75, 1.0), roughness=0.85)
        nose_mat = make_principled_material("FergieNose", base_color=(0.96, 0.62, 0.67, 1.0), roughness=0.38, specular=0.45)
        whisker_mat = make_principled_material("FergieWhisker", base_color=(0.72, 0.68, 0.66, 1.0), roughness=0.5)

    eye_dark_mat = make_principled_material("EyeDark", base_color=(0.04, 0.03, 0.04, 1.0), roughness=0.06, specular=0.88)
    eye_catch_mat = make_principled_material(
        "EyeCatchlight",
        base_color=(1.0, 1.0, 1.0, 1.0),
        roughness=0.05,
        emission_color=(1.0, 1.0, 1.0, 1.0),
        emission_strength=1.25,
    )
    mouth_mat = make_principled_material("MouthLine", base_color=(0.24, 0.16, 0.15, 1.0), roughness=0.68)
    yawn_inside_mat = make_principled_material("YawnInside", base_color=(0.86, 0.42, 0.48, 1.0), roughness=0.55)
    tongue_mat = make_principled_material("YawnTongue", base_color=(0.98, 0.62, 0.68, 1.0), roughness=0.45)

    # --- Hierarchy ---
    root = create_empty(f"bunny_{kind}")
    body_pivot = create_empty("body_pivot", location=(0, 0, 0), parent=root)

    # 1. Torso
    torso = build_rabbit_body_mesh("torso", is_fondue=is_fondue)
    torso.location = (0, 0.08, 0.36)
    torso.data.materials.append(body_mat)
    torso.parent = body_pivot

    # 2. Fluffy Cotton Tail
    tail_pivot = create_empty("tail_pivot", location=(0, 0.61, 0.37), parent=body_pivot)
    tail = build_fluffy_tail_mesh("tail_mesh")
    tail.data.materials.append(tail_mat)
    tail.parent = tail_pivot

    # 3. Sculpted Realistic-Cute Head + Seamless Fluffy Neck Bridge (zero gap during stretch/yawn/beg/carried!)
    head_pivot = create_empty("head_pivot", location=(0, -0.35, 0.63), parent=body_pivot)
    head = build_rabbit_head_mesh("head_mesh", is_fondue=is_fondue)
    head.data.materials.append(head_mat)
    head.parent = head_pivot

    # Soft seamless neck/chest ruff attached to head_pivot so head never detaches when tilting up or down!
    neck_bridge = create_sculpted_mesh(
        "neck_bridge",
        lambda p: Vector((
            p.x * (0.29 if is_fondue else 0.31),
            p.y * 0.27,
            p.z * 0.26,
        )),
        cuts=2,
        subsurf_levels=1,
    )
    neck_bridge.location = (0, 0.08, -0.22)
    neck_bridge.data.materials.append(body_mat)
    neck_bridge.parent = head_pivot

    # Tiny heart/Y pink bunny nose flush right on the front snout tip!
    snout_tip_y = -0.502 if is_fondue else -0.508
    nose_pivot = create_empty("nose_pivot", location=(0, snout_tip_y, -0.064), parent=head_pivot)
    nose = create_sculpted_mesh(
        "nose_mesh",
        lambda p: Vector((
            p.x * 0.046 * (1.0 + 0.30 * max(0.0, p.z)),
            p.y * 0.032,
            p.z * 0.034,
        )),
        cuts=2,
        subsurf_levels=0,
    )
    nose.data.materials.append(nose_mat)
    nose.parent = nose_pivot

    # Normal cute 'ω' bunny smile
    mouth = build_cute_mouth_w("mouth_w", mouth_mat)
    mouth.location = (0, snout_tip_y - 0.002, -0.104)
    mouth.parent = head_pivot

    # Cute wide-open Yawn mouth nestled cleanly under the nose (shown & scaled smoothly during .yawn!)
    mouth_yawn = create_empty("mouth_yawn", location=(0, snout_tip_y + 0.012, -0.118), parent=head_pivot)
    yawn_cavity = create_sculpted_mesh(
        "yawn_cavity",
        lambda p: Vector((p.x * 0.052, p.y * 0.034, p.z * 0.068)),
        cuts=2,
        subsurf_levels=0,
    )
    yawn_cavity.data.materials.append(yawn_inside_mat)
    yawn_cavity.parent = mouth_yawn

    yawn_tongue = create_sculpted_mesh(
        "yawn_tongue",
        lambda p: Vector((p.x * 0.034, p.y * 0.026, p.z * 0.024)),
        cuts=1,
        subsurf_levels=1,
    )
    yawn_tongue.location = (0, -0.018, -0.030)
    yawn_tongue.data.materials.append(tongue_mat)
    yawn_tongue.parent = mouth_yawn

    # Ultra-delicate realistic whiskers!
    whiskers = build_delicate_whiskers("whiskers", whisker_mat)
    whiskers.parent = head_pivot

    # 4. Lifelike Glossy Bunny Eyes (slightly more natural size & placement, sparkling catchlights!)
    for side_name, sx in [("left", 1.0), ("right", -1.0)]:
        eye_anchor = create_empty(
            f"eye_anchor_{side_name}",
            location=(sx * 0.215, -0.320, 0.005),
            rotation=(0.05, 0.0, sx * 0.56),
            parent=head_pivot,
        )

        eye_open = create_empty(f"eye_open_{side_name}", parent=eye_anchor)
        eyeball = create_sculpted_mesh(
            f"eyeball_{side_name}",
            lambda p: Vector((p.x * 0.066, p.y * 0.046, p.z * 0.072)),
            cuts=4,
        )
        eyeball.data.materials.append(eye_dark_mat)
        eyeball.parent = eye_open

        catch1 = create_sculpted_mesh(
            f"catch1_{side_name}",
            lambda p: Vector((p.x * 0.021, p.y * 0.010, p.z * 0.023)),
            cuts=3,
        )
        catch1.location = (-sx * 0.015, -0.037, 0.020)
        catch1.data.materials.append(eye_catch_mat)
        catch1.parent = eye_open

        catch2 = create_sculpted_mesh(
            f"catch2_{side_name}",
            lambda p: Vector((p.x * 0.010, p.y * 0.008, p.z * 0.010)),
            cuts=3,
        )
        catch2.location = (sx * 0.017, -0.039, -0.018)
        catch2.data.materials.append(eye_catch_mat)
        catch2.parent = eye_open

        eye_happy = create_empty(f"eye_happy_{side_name}", parent=eye_anchor)
        arc = build_happy_eye_arc(f"happy_arc_{side_name}", mouth_mat)
        arc.location = (0, -0.028, 0.0)
        arc.parent = eye_happy

    # 5. Signature Plush Ears!
    if is_fondue:
        left_ear_pivot = create_empty(
            "ear_left_pivot",
            location=(0.235, 0.02, 0.21),
            rotation=(0.20, 2.75, -0.16),
            parent=head_pivot,
        )
        right_ear_pivot = create_empty(
            "ear_right_pivot",
            location=(-0.235, 0.02, 0.21),
            rotation=(0.20, -2.75, 0.16),
            parent=head_pivot,
        )

        ear_l = build_rabbit_ear_mesh("ear_left_mesh", length=0.66, width=0.145, thickness=0.056, curve_forward=0.05, is_lop=True)
        ear_l.data.materials.append(ear_outer_mat)
        ear_l.parent = left_ear_pivot

        ear_r = build_rabbit_ear_mesh("ear_right_mesh", length=0.66, width=0.145, thickness=0.056, curve_forward=0.05, is_lop=True)
        ear_r.data.materials.append(ear_outer_mat)
        ear_r.parent = right_ear_pivot
    else:
        # เฟอกี้: หูซ้ายตก (+X) + หูขวาตั้งเอน (-X)!
        left_ear_pivot = create_empty(
            "ear_left_pivot",
            location=(0.225, 0.02, 0.21),
            rotation=(0.18, 2.58, -0.14),
            parent=head_pivot,
        )
        ear_l = build_rabbit_ear_mesh("ear_left_mesh", length=0.62, width=0.132, thickness=0.052, curve_forward=0.05, is_lop=True)
        ear_l.data.materials.append(ear_outer_mat)
        ear_l.parent = left_ear_pivot

        inner_l = build_inner_ear_mesh("ear_left_inner", length=0.44, width=0.074, curve_forward=0.05)
        inner_l.data.materials.append(ear_inner_mat)
        inner_l.parent = left_ear_pivot

        right_ear_pivot = create_empty(
            "ear_right_pivot",
            location=(-0.16, 0.04, 0.24),
            rotation=(-0.28, -0.34, 0.18),
            parent=head_pivot,
        )
        ear_r = build_rabbit_ear_mesh("ear_right_mesh", length=0.60, width=0.128, thickness=0.050, curve_forward=-0.03, is_lop=False)
        ear_r.data.materials.append(ear_outer_mat)
        ear_r.parent = right_ear_pivot

        inner_r = build_inner_ear_mesh("ear_right_inner", length=0.43, width=0.072, curve_forward=-0.03)
        inner_r.data.materials.append(ear_inner_mat)
        inner_r.parent = right_ear_pivot

    # 6. Realistic Articulated Rabbit Limbs!
    # Keep rounded fluffy haunches integrated on body_pivot so back feet can kick/sploot/thump cleanly withoutthighs popping out!
    for side_name, sx in [("left", 1.0), ("right", -1.0)]:
        # Front leg pivot tucked neatly inside shoulder socket
        fl_pivot = create_empty(f"front_{side_name}_leg_pivot", location=(sx * 0.165, -0.30, 0.25), parent=body_pivot)
        fl_mesh = build_paw_mesh(f"front_{side_name}_paw", radius_x=0.088, radius_y=0.115, radius_z=0.150, is_hind=False)
        fl_mesh.data.materials.append(paw_mat)
        fl_mesh.parent = fl_pivot

        # Stationary soft haunch cushion attached to body_pivot (never clips out during sploot/loaf!)
        thigh = create_sculpted_mesh(
            f"back_{side_name}_thigh",
            lambda p: Vector((p.x * 0.175, p.y * 0.24, p.z * 0.20)),
            cuts=4,
        )
        thigh.location = (sx * 0.275, 0.29, 0.26)
        thigh.data.materials.append(body_mat)
        thigh.parent = body_pivot

        # Clean articulated hind foot pivot tucked right under the haunch for hop, sploot, thump & realistic carry kicks!
        bl_pivot = create_empty(f"back_{side_name}_leg_pivot", location=(sx * 0.27, 0.26, 0.15), parent=body_pivot)
        foot = build_paw_mesh(f"back_{side_name}_foot", radius_x=0.095, radius_y=0.225, radius_z=0.080, is_hind=True)
        foot.location = (sx * 0.015, -0.05, -0.025)
        foot.data.materials.append(paw_mat)
        foot.parent = bl_pivot

    return root


def export_usdz(kind: str):
    clear_scene()
    build_bunny_character(kind)

    for obj in bpy.data.objects:
        obj.hide_viewport = False
        obj.hide_render = False

    out_path = os.path.join(OUT_DIR, f"{kind}.usdz")
    bpy.ops.wm.usd_export(
        filepath=out_path,
        export_materials=True,
        relative_paths=True,
        root_prim_path="/root",
        evaluation_mode='RENDER',
    )
    print(f"Exported USDZ: {out_path}")


def render_preview_sheet():
    clear_scene()

    fondue = build_bunny_character("fondue")
    fondue.location = (-0.75, 0.0, 0.0)
    fondue.rotation_euler = (0, 0, -0.25)

    fergie = build_bunny_character("fergie")
    fergie.location = (0.75, 0.0, 0.0)
    fergie.rotation_euler = (0, 0, 0.25)

    for obj in bpy.data.objects:
        if "happy_arc_" in obj.name or "yawn_" in obj.name:
            obj.hide_render = True

    def add_light(name, ltype, energy, loc, rot=(0, 0, 0), size=2.5, color=(1, 1, 1)):
        ldata = bpy.data.lights.new(name=name, type=ltype)
        ldata.energy = energy
        ldata.color = color
        if ltype == 'AREA':
            ldata.size = size
        lobj = bpy.data.objects.new(name, ldata)
        lobj.location = loc
        lobj.rotation_euler = rot
        bpy.context.collection.objects.link(lobj)

    add_light("Key", 'AREA', 120, (-2.2, -3.2, 3.0), (0.85, 0.0, -0.58), size=3.0, color=(1.0, 0.98, 0.95))
    add_light("Fill", 'AREA', 60, (2.6, -2.2, 2.0), (1.05, 0.0, 0.80), size=3.5, color=(0.92, 0.95, 1.0))
    add_light("Rim", 'AREA', 75, (0.0, 2.8, 2.4), (-1.0, 0.0, 0.0), size=3.0, color=(1.0, 0.97, 0.94))

    world = bpy.data.worlds.new("StudioWorld")
    bpy.context.scene.world = world
    bg = world.node_tree.nodes.get("Background")
    if bg:
        bg.inputs["Color"].default_value = (0.84, 0.88, 0.93, 1.0)
        bg.inputs["Strength"].default_value = 0.72

    cam_data = bpy.data.cameras.new("Cam")
    cam_data.lens = 50
    cam = bpy.data.objects.new("Cam", cam_data)
    bpy.context.collection.objects.link(cam)
    bpy.context.scene.camera = cam

    scene = bpy.context.scene
    scene.render.engine = 'BLENDER_EEVEE'
    scene.render.resolution_x = 1024
    scene.render.resolution_y = 600
    scene.render.image_settings.file_format = 'PNG'

    def aim_camera(loc, target):
        cam.location = Vector(loc)
        direction = Vector(target) - cam.location
        cam.rotation_euler = direction.to_track_quat('-Z', 'Y').to_euler()

    aim_camera((0.0, -4.3, 1.65), (0.0, 0.0, 0.54))
    scene.render.filepath = os.path.join(PREVIEW_DIR, "preview_v3_front.png")
    bpy.ops.render.render(write_still=True)

    aim_camera((2.6, -3.2, 1.35), (0.0, 0.0, 0.54))
    scene.render.filepath = os.path.join(PREVIEW_DIR, "preview_v3_angle.png")
    bpy.ops.render.render(write_still=True)


if __name__ == "__main__":
    export_usdz("fondue")
    export_usdz("fergie")
    render_preview_sheet()
    print("V3 ALL DONE!")
