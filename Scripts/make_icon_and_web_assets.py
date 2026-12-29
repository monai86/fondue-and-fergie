import os
import sys
import bpy
from mathutils import Vector

# Reuse our exact Blender bunny builder from generate_bunnies.py!
SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, SCRIPT_DIR)
import generate_bunnies as gb

ROOT_DIR = os.path.dirname(SCRIPT_DIR)
WEB_ASSETS_DIR = os.path.join(ROOT_DIR, "docs", "assets")
ICON_TMP_DIR = os.path.join(ROOT_DIR, "build", "icon_tmp")
os.makedirs(WEB_ASSETS_DIR, exist_ok=True)
os.makedirs(ICON_TMP_DIR, exist_ok=True)


def export_glb(kind: str):
    gb.clear_scene()
    gb.build_bunny_character(kind)

    # Hide yawn/happy helper meshes in default web export (or keep them named so Three.js can toggle them!)
    for obj in bpy.data.objects:
        obj.hide_viewport = False
        obj.hide_render = False

    out_path = os.path.join(WEB_ASSETS_DIR, f"{kind}.glb")
    bpy.ops.export_scene.gltf(
        filepath=out_path,
        export_format='GLB',
        export_materials='EXPORT',
        export_yup=True,
    )
    print(f"Exported GLB: {out_path}")


def render_icon_portrait():
    gb.clear_scene()

    fondue = gb.build_bunny_character("fondue")
    fondue.location = (-0.54, 0.05, 0.0)
    fondue.rotation_euler = (0, 0, -0.24)

    fergie = gb.build_bunny_character("fergie")
    fergie.location = (0.54, -0.02, 0.0)
    fergie.rotation_euler = (0, 0, 0.22)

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

    add_light("Key", 'AREA', 135, (-2.0, -3.4, 3.0), (0.85, 0.0, -0.55), size=3.2, color=(1.0, 0.98, 0.95))
    add_light("Fill", 'AREA', 70, (2.4, -2.4, 2.2), (1.0, 0.0, 0.78), size=3.5, color=(0.93, 0.96, 1.0))
    add_light("Rim", 'AREA', 85, (0.0, 2.6, 2.5), (-1.0, 0.0, 0.0), size=3.0, color=(1.0, 0.96, 0.92))

    world = bpy.data.worlds.new("IconWorld")
    bpy.context.scene.world = world
    bg = world.node_tree.nodes.get("Background")
    if bg:
        bg.inputs["Color"].default_value = (1.0, 0.97, 0.94, 1.0)
        bg.inputs["Strength"].default_value = 0.75

    cam_data = bpy.data.cameras.new("Cam")
    cam_data.lens = 58
    cam = bpy.data.objects.new("Cam", cam_data)
    bpy.context.collection.objects.link(cam)
    bpy.context.scene.camera = cam

    cam.location = Vector((0.0, -4.15, 1.15))
    direction = Vector((0.0, 0.0, 0.56)) - cam.location
    cam.rotation_euler = direction.to_track_quat('-Z', 'Y').to_euler()

    scene = bpy.context.scene
    scene.render.engine = 'BLENDER_EEVEE'
    scene.render.resolution_x = 1024
    scene.render.resolution_y = 1024
    scene.render.film_transparent = True
    scene.render.image_settings.file_format = 'PNG'
    scene.render.image_settings.color_mode = 'RGBA'

    out_png = os.path.join(ICON_TMP_DIR, "bunnies_raw.png")
    scene.render.filepath = out_png
    bpy.ops.render.render(write_still=True)
    print(f"Rendered icon portrait: {out_png}")


if __name__ == "__main__":
    export_glb("fondue")
    export_glb("fergie")
    render_icon_portrait()
    print("ICON & GLB EXPORT DONE!")
