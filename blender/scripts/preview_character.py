"""Render quick turnaround previews of built character GLBs, posed with a UAL animation frame.
blender -b --factory-startup --python preview_character.py -- <glb> <out.png> [action] [frame]
"""
import bpy, sys, math, os
from mathutils import Vector

args = sys.argv[sys.argv.index("--") + 1:]
glb, out = args[0], args[1]
action_name = args[2] if len(args) > 2 else "Idle_Loop"
frame = int(args[3]) if len(args) > 3 else 10
UAL = r"C:\Users\ASUS\CheekyChase\game\assets\animations\anims.glb"

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=glb)
arm = next(o for o in bpy.data.objects if o.type == "ARMATURE")
char_objs = set(bpy.data.objects)
if action_name != "rest":
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=UAL)
    for o in set(bpy.data.objects) - before:
        bpy.data.objects.remove(o, do_unlink=True)
    act = bpy.data.actions.get(action_name)
    if act is None:
        act = bpy.data.actions.get(action_name + "_Armature") or next(a for a in bpy.data.actions if a.name.startswith(action_name))
    arm.animation_data_create()
    arm.animation_data.action = act
    if hasattr(arm.animation_data, "action_suggested_slot") or hasattr(act, "slots"):
        try:
            arm.animation_data.action_slot = act.slots[0]
        except Exception as e:
            print("slot", e)
    bpy.context.scene.frame_set(frame)

scene = bpy.context.scene
scene.render.engine = "BLENDER_EEVEE" if "BLENDER_EEVEE" in [e.identifier for e in bpy.types.RenderSettings.bl_rna.properties["engine"].enum_items] else "BLENDER_EEVEE_NEXT"
scene.render.resolution_x = 1600
scene.render.resolution_y = 900
scene.render.film_transparent = False
world = bpy.data.worlds.new("W")
scene.world = world
world.use_nodes = True
world.node_tree.nodes["Background"].inputs[0].default_value = (0.32, 0.34, 0.38, 1)
world.node_tree.nodes["Background"].inputs[1].default_value = 0.8
sun = bpy.data.objects.new("Sun", bpy.data.lights.new("Sun", "SUN"))
sun.data.energy = 3.5
sun.rotation_euler = (math.radians(50), 0, math.radians(35))
scene.collection.objects.link(sun)
bpy.ops.mesh.primitive_plane_add(size=20)

cam_data = bpy.data.cameras.new("Cam")
cam_data.lens = 50
cam_data.type = "ORTHO"
cam_data.ortho_scale = 4.2
cam = bpy.data.objects.new("Cam", cam_data)
scene.collection.objects.link(cam)
scene.camera = cam

# three characters side by side: front, 3/4 back, side, by duplicating with linked data
mesh = next(o for o in bpy.data.objects if o.type == "MESH" and o.parent == arm)
views = [0, 140, 270]
for k, ang in enumerate(views):
    if k == 0:
        a, m = arm, mesh
    else:
        a = arm.copy()
        a.data = arm.data
        scene.collection.objects.link(a)
        if arm.animation_data:
            a.animation_data_create()
            a.animation_data.action = arm.animation_data.action
            try:
                a.animation_data.action_slot = arm.animation_data.action_slot
            except Exception:
                pass
        m = mesh.copy()
        scene.collection.objects.link(m)
        m.parent = a
        for mod in m.modifiers:
            if mod.type == "ARMATURE":
                mod.object = a
    a.location = Vector(((k - 1) * 1.35, 0, 0))
    a.rotation_mode = "XYZ"
    a.rotation_euler = (0, 0, math.radians(ang))

# preview colours for clothing slots (in-game colours are applied by the engine)
PALETTE = {"Top": (0.18, 0.32, 0.55), "TopTrim": (0.12, 0.2, 0.35), "Bottom": (0.25, 0.24, 0.2),
           "BottomTrim": (0.18, 0.17, 0.14), "Shoes": (0.85, 0.85, 0.82), "ShoesTrim": (0.15, 0.15, 0.15),
           "Belt": (0.08, 0.05, 0.03), "Hat": (0.6, 0.18, 0.12), "HatTrim": (0.45, 0.12, 0.08),
           "Socks": (0.9, 0.9, 0.9), "SocksTrim": (0.7, 0.2, 0.2), "Stripe": (0.95, 0.95, 0.95),
           "Vest": (0.85, 0.45, 0.1), "VestTrim": (0.6, 0.3, 0.05), "Glasses": (0.02, 0.02, 0.02),
           "Accent": (0.8, 0.1, 0.1), "Metal": (0.8, 0.8, 0.8)}
for mat in bpy.data.materials:
    if mat.name.startswith("Cloth_") and mat.node_tree:
        key = mat.name[6:].split(".")[0]
        bsdf = next((n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED"), None)
        if bsdf and key in PALETTE:
            nt = mat.node_tree
            for l in list(bsdf.inputs["Base Color"].links):
                nt.links.remove(l)
            # same logic as the in-game cloth shader: COLOR.g < 0.5 -> trim colour
            trim_key = key + "Trim" if key + "Trim" in PALETTE else key
            ca = nt.nodes.new("ShaderNodeVertexColor")
            sep = nt.nodes.new("ShaderNodeSeparateColor")
            gt = nt.nodes.new("ShaderNodeMath")
            gt.operation = "GREATER_THAN"
            gt.inputs[1].default_value = 0.5
            mix = nt.nodes.new("ShaderNodeMix")
            mix.data_type = "RGBA"
            mix.inputs["A"].default_value = (*PALETTE[trim_key], 1)
            mix.inputs["B"].default_value = (*PALETTE[key], 1)
            nt.links.new(ca.outputs["Color"], sep.inputs[0])
            nt.links.new(sep.outputs[1], gt.inputs[0])
            nt.links.new(gt.outputs[0], mix.inputs["Factor"])
            nt.links.new(mix.outputs["Result"], bsdf.inputs["Base Color"])
            bsdf.inputs["Roughness"].default_value = 0.85
cam.location = Vector((0, -8, 1.0))
cam.rotation_euler = (math.radians(90), 0, 0)
bpy.context.scene.frame_set(frame)
scene.render.filepath = out
bpy.ops.render.render(write_still=True)
print("rendered", out)
