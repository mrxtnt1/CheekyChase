"""Inspect downloaded Quaternius assets: list armature bones, meshes and animation actions."""
import bpy, sys, os

argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []

def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)

for path in argv:
    reset()
    ext = os.path.splitext(path)[1].lower()
    if ext in (".glb", ".gltf"):
        bpy.ops.import_scene.gltf(filepath=path)
    elif ext == ".fbx":
        bpy.ops.import_scene.fbx(filepath=path)
    print("=" * 70)
    print("FILE", os.path.basename(path))
    for ob in bpy.data.objects:
        info = ob.type
        if ob.type == "MESH":
            me = ob.data
            info += f" verts={len(me.vertices)} tris~{sum(len(p.vertices)-2 for p in me.polygons)} mats={[m.name for m in me.materials if m]} vgroups={len(ob.vertex_groups)} dims={tuple(round(d,3) for d in ob.dimensions)} shapekeys={[k.name for k in me.shape_keys.key_blocks] if me.shape_keys else []}"
        if ob.type == "ARMATURE":
            info += f" bones={len(ob.data.bones)} dims={tuple(round(d,3) for d in ob.dimensions)}"
            print("  BONES:", ", ".join(b.name for b in ob.data.bones))
        print(f"  OBJ {ob.name} parent={ob.parent.name if ob.parent else None} {info}")
    acts = list(bpy.data.actions)
    print(f"  ACTIONS ({len(acts)}):")
    print("   ", " | ".join(f"{a.name}[{int(a.frame_range[1]-a.frame_range[0])}]" for a in acts))
