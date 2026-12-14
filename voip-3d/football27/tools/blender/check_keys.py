# blender -b --python check_keys.py -- file.glb : max displacement of each shape key per mesh
import bpy, sys
path = sys.argv[sys.argv.index("--") + 1]
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=path)
for o in bpy.data.objects:
    if o.type != "MESH" or not o.data.shape_keys:
        continue
    kb = o.data.shape_keys.key_blocks
    base = kb[0].data
    bad = []
    for k in kb[1:]:
        m = max((k.data[i].co - base[i].co).length for i in range(len(base)))
        if m > 0.05:
            bad.append("%s=%.2f" % (k.name, m))
    print("KEYS", o.name, "bad:", " ".join(bad) if bad else "none")
