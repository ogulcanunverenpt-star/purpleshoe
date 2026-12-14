# Usage: blender -b --python inspect_glb.py -- file.glb
import bpy, sys
path = sys.argv[sys.argv.index("--") + 1]
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=path)
for o in bpy.data.objects:
    if o.type == "ARMATURE":
        print("ARMATURE", o.name, len(o.data.bones))
        print("BONES", [b.name for b in o.data.bones])
print("ACTIONS", len(bpy.data.actions))
for a in bpy.data.actions:
    print("ACT", a.name, round(a.frame_range[1] - a.frame_range[0]))
