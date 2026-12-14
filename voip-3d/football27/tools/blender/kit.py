# Football kit generated from the MakeHuman body surface + body finishing + GLB export.
# Coordinates: Blender Z up, the character faces -Y, left side is +X.
import bpy, bmesh, math
from mathutils import Vector


def log(*a):
    print("[F27]", *a, flush=True)


def smooth(e0, e1, x):
    t = min(max((x - e0) / (e1 - e0), 0.0), 1.0)
    return t * t * (3.0 - 2.0 * t)


def group_centroid(obj, name):
    gi = obj.vertex_groups[name].index
    acc, n = Vector(), 0
    for v in obj.data.vertices:
        for g in v.groups:
            if g.group == gi and g.weight > 0.5:
                acc += v.co
                n += 1
    return acc / max(n, 1)


class Skeleton:
    def __init__(self, rig):
        self.b = {b.name: (b.head_local.copy(), b.tail_local.copy()) for b in rig.data.bones}

    def head(self, n):
        return self.b[n][0]

    def param(self, n, p):
        h, t = self.b[n]
        d = t - h
        return max(0.0, min(1.0, (p - h).dot(d) / d.length_squared))


def dominant(obj, v, names):
    best, bw = None, 0.0
    for g in v.groups:
        n = obj.vertex_groups[g.group].name
        if n in names and g.weight > bw:
            best, bw = n, g.weight
    return best


BONES = ["pelvis", "spine_01", "spine_02", "spine_03", "neck_01", "head", "clavicle_l", "clavicle_r",
         "upperarm_l", "upperarm_r", "lowerarm_l", "lowerarm_r", "hand_l", "hand_r",
         "thigh_l", "thigh_r", "calf_l", "calf_r", "foot_l", "foot_r", "ball_l", "ball_r"]


FINGERS = ("thumb", "index", "middle", "ring", "pinky")


def classify(body, sk):
    """Region of every kit piece: {piece: {vertex index: cloth offset}}.

    Pieces overlap on purpose (shirt over shorts, socks into the boots) so no
    skin or hole shows between them; outfield and keeper pieces both exist."""
    neck = sk.head("neck_01")
    waist_z = sk.head("spine_01").z + 0.035
    ankle_z = sk.head("foot_l").z
    out = {k: {} for k in ("shirt", "shorts", "socks", "boots", "shirt_long", "gloves")}
    for v in body.data.vertices:
        p = v.co
        d = dominant(body, v, BONES)
        front = smooth(0.0, 0.07, neck.y - p.y)
        collar_z = neck.z - 0.006 - 0.03 * front
        torso = d in ("spine_01", "spine_02", "spine_03", "clavicle_l", "clavicle_r", "neck_01", "pelvis")
        if torso and waist_z - 0.075 < p.z < collar_z:
            out["shirt"][v.index] = 0.011
            out["shirt_long"][v.index] = 0.012
        if (torso and p.z < waist_z - 0.025) or (d in ("thigh_l", "thigh_r") and sk.param(d, p) < 0.45):
            t = sk.param(d, p) if d in ("thigh_l", "thigh_r") else 0.0
            out["shorts"][v.index] = 0.013 + 0.014 * smooth(0.05, 0.45, t)
        if d in ("upperarm_l", "upperarm_r"):
            t = sk.param(d, p)
            if t < 0.5:
                out["shirt"][v.index] = 0.011 + 0.012 * smooth(0.1, 0.5, t)
            out["shirt_long"][v.index] = 0.012 + 0.004 * t
        if d in ("lowerarm_l", "lowerarm_r"):
            t = sk.param(d, p)
            if t < 0.93:
                out["shirt_long"][v.index] = 0.013
            if t > 0.86:
                out["gloves"][v.index] = 0.009
        if d in ("hand_l", "hand_r"):
            out["gloves"][v.index] = 0.009
        else:
            for g in v.groups:
                if g.weight > 0.5 and body.vertex_groups[g.group].name.startswith(FINGERS):
                    out["gloves"][v.index] = 0.007
                    break
        if d in ("calf_l", "calf_r") and sk.param(d, p) > 0.1:
            out["socks"][v.index] = 0.005
        if d in ("foot_l", "foot_r", "ball_l", "ball_r"):
            if p.z > ankle_z - 0.012:
                out["socks"][v.index] = 0.004
            if p.z < ankle_z - 0.002:
                out["boots"][v.index] = 0.009
    return out


def _smooth_positions(bm, verts, iterations, factor):
    for _ in range(iterations):
        new = {}
        for v in verts:
            nb = [e.other_vert(v) for e in v.link_edges]
            if nb:
                avg = sum((n.co for n in nb), Vector()) / len(nb)
                new[v] = v.co.lerp(avg, factor)
        for v, co in new.items():
            v.co = co


def _taubin(bm, verts, iterations, lam=0.5, mu=-0.53):
    """Volume-preserving smoothing (merges toes into a toe box without shrinking)."""
    for _ in range(iterations):
        _smooth_positions(bm, verts, 1, lam)
        _smooth_positions(bm, verts, 1, mu)


def _straighten_hems(bm, iterations=12):
    """Relax boundary loops along themselves so cut edges are smooth hems."""
    for _ in range(iterations):
        new = {}
        for v in bm.verts:
            if not v.is_boundary:
                continue
            nb = [e.other_vert(v) for e in v.link_edges if e.is_boundary]
            if len(nb) == 2:
                new[v] = v.co.lerp((nb[0].co + nb[1].co) * 0.5, 0.5)
        for v, co in new.items():
            v.co = co


def _flatten_hems(bm, keep_z_above=None):
    """Project every open boundary loop onto its best-fit plane: straight cuffs and
    hems instead of the triangle staircase left by per-vertex region tests."""
    seen = set()
    for v0 in bm.verts:
        if not v0.is_boundary or v0 in seen:
            continue
        loop, stack = [], [v0]
        seen.add(v0)
        while stack:
            v = stack.pop()
            loop.append(v)
            for e in v.link_edges:
                if e.is_boundary:
                    o = e.other_vert(v)
                    if o not in seen:
                        seen.add(o)
                        stack.append(o)
        if len(loop) < 6:
            continue
        c = sum((v.co for v in loop), Vector()) / len(loop)
        if keep_z_above is not None and c.z > keep_z_above:
            continue
        # plane normal = smallest-eigenvalue axis of the covariance (power iteration on inverse is
        # overkill: use the cross product of the two largest spreads)
        import mathutils
        cov = mathutils.Matrix(((0, 0, 0), (0, 0, 0), (0, 0, 0)))
        for v in loop:
            d = v.co - c
            for i in range(3):
                for j in range(3):
                    cov[i][j] += d[i] * d[j]
        n = Vector((0, 0, 1))
        try:
            inv = cov.inverted()
            for _ in range(30):
                n = (inv @ n).normalized()
        except ValueError:
            continue
        for v in loop:
            v.co -= n * (v.co - c).dot(n)


SMOOTH = {"shirt": (4, 0.35), "shirt_long": (4, 0.35), "shorts": (6, 0.4), "socks": (2, 0.3), "boots": (0, 0.0), "gloves": (2, 0.3)}


def make_piece(body, rig, region, name, kit_uv):
    bpy.ops.object.select_all(action="DESELECT")
    dup = body.copy()
    dup.data = body.data.copy()
    dup.name = dup.data.name = "Kit_" + name
    bpy.context.collection.objects.link(dup)
    dup.shape_key_clear()
    for m in list(dup.modifiers):
        if m.type != "ARMATURE":
            dup.modifiers.remove(m)
    bm = bmesh.new()
    bm.from_mesh(dup.data)
    bm.verts.ensure_lookup_table()
    bm.normal_update()
    # offsets use the full body's normals and original indices (before deleting anything)
    offs = {v: v.normal * region[v.index] for v in bm.verts if v.index in region}
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if not all(v.index in region for v in f.verts)], context="FACES_ONLY")
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    it, fac = SMOOTH[name]
    _smooth_positions(bm, list(bm.verts), it, fac)
    if name == "boots":
        _taubin(bm, list(bm.verts), 40)
    for v in bm.verts:
        v.co += offs.get(v, Vector())
    _flatten_hems(bm, keep_z_above=(body.matrix_world.inverted() @ Vector((0, 0, 1.40))).z if name.startswith("shirt") else None)
    _straighten_hems(bm, 4)
    if name == "boots":
        for v in bm.verts:
            if v.co.z < 0.016:
                v.co.z = max(v.co.z - 0.008, 0.0)
    bm.to_mesh(dup.data)
    bm.free()
    dup.data.materials.clear()
    dup.data.materials.append(bpy.data.materials.new("kit_" + name))
    sol = dup.modifiers.new("solid", "SOLIDIFY")
    sol.thickness = 0.004
    sol.offset = -1.0
    sol.use_rim = True
    bpy.context.view_layer.objects.active = dup
    dup.select_set(True)
    with bpy.context.temp_override(object=dup, active_object=dup):
        bpy.ops.object.modifier_move_to_index(modifier="solid", index=0)
        bpy.ops.object.modifier_apply(modifier="solid")
    # UVKit = rest-space coordinates for patterns / text: (x [+10 on the front], z);
    # boots and gloves use (y, z) so soles and stripes can be placed.
    uv = dup.data.uv_layers.new(name="UVKit")
    me = dup.data
    for poly in me.polygons:
        back = poly.normal.y > 0.0
        for li in poly.loop_indices:
            co = me.vertices[me.loops[li].vertex_index].co
            if kit_uv:
                uv.data[li].uv = (co.x + (0.0 if back else 10.0), co.z)
            else:
                uv.data[li].uv = (co.y, co.z)
    dup.parent = rig
    log("kit piece", name, len(dup.data.vertices), "verts")
    return dup


def make_boots(body, rig, region):
    """Boots = convex hull of each foot, subdivided, shrink-wrapped 8 mm outside the
    foot and skinned from the body: a closed toe box instead of wrapped toes."""
    me = body.data
    meshes = []
    for side in (1.0, -1.0):
        pts = [me.vertices[i].co.copy() for i in region if me.vertices[i].co.x * side > 0.0]
        bm = bmesh.new()
        for p in pts:
            bm.verts.new(p)
        bmesh.ops.convex_hull(bm, input=bm.verts[:])
        bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
        bmesh.ops.triangulate(bm, faces=bm.faces[:])
        bmesh.ops.subdivide_edges(bm, edges=bm.edges[:], cuts=2, use_grid_fill=True)
        m = bpy.data.meshes.new("boot%d" % len(meshes))
        bm.to_mesh(m)
        bm.free()
        meshes.append(m)
    obj = bpy.data.objects.new("Kit_boots", meshes[0])
    bpy.context.collection.objects.link(obj)
    o2 = bpy.data.objects.new("tmp_boot", meshes[1])
    bpy.context.collection.objects.link(o2)
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    o2.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.join()
    obj.data.name = "Kit_boots"
    # pull the hull onto the foot (+8 mm), then relax
    sw = obj.modifiers.new("sw", "SHRINKWRAP")
    sw.target = body
    sw.wrap_method = "NEAREST_SURFACEPOINT"
    sw.offset = 0.008
    sm = obj.modifiers.new("sm", "SMOOTH")
    sm.factor = 0.5
    sm.iterations = 4
    with bpy.context.temp_override(object=obj, active_object=obj):
        bpy.ops.object.modifier_apply(modifier="sw")
        bpy.ops.object.modifier_apply(modifier="sm")
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    for v in bm.verts:
        if v.co.z < 0.016:
            v.co.z = max(v.co.z - 0.006, 0.0)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    bm.to_mesh(obj.data)
    bm.free()
    for poly in obj.data.polygons:
        poly.use_smooth = True
    # skin weights from the body's nearest vertices
    for g in body.vertex_groups:
        obj.vertex_groups.new(name=g.name)
    dt = obj.modifiers.new("dt", "DATA_TRANSFER")
    dt.object = body
    dt.use_vert_data = True
    dt.data_types_verts = {"VGROUP_WEIGHTS"}
    dt.vert_mapping = "NEAREST"
    dt.layers_vgroup_select_src = "ALL"
    dt.layers_vgroup_select_dst = "NAME"
    with bpy.context.temp_override(object=obj, active_object=obj):
        bpy.ops.object.modifier_apply(modifier="dt")
    arm = obj.modifiers.new("Armature", "ARMATURE")
    arm.object = rig
    obj.data.materials.append(bpy.data.materials.new("kit_boots"))
    uv = obj.data.uv_layers.new(name="UVMap")
    uvk = obj.data.uv_layers.new(name="UVKit")
    for poly in obj.data.polygons:
        for li in poly.loop_indices:
            co = obj.data.vertices[obj.data.loops[li].vertex_index].co
            uv.data[li].uv = (co.x, co.y)
            uvk.data[li].uv = (co.y, co.z)
    obj.parent = rig
    log("kit piece boots (hull)", len(obj.data.vertices), "verts")
    return obj


def bind_shape_keys(piece, body, rig):
    """Bake every body shape key onto the kit piece through a Surface Deform modifier."""
    rig.data.pose_position = "REST"
    for kb in body.data.shape_keys.key_blocks[1:]:
        kb.value = 0.0
    sd = piece.modifiers.new("sd", "SURFACE_DEFORM")
    sd.target = body
    bpy.context.view_layer.objects.active = piece
    with bpy.context.temp_override(object=piece, active_object=piece):
        bpy.ops.object.modifier_move_to_index(modifier="sd", index=0)
        bpy.ops.object.surfacedeform_bind(modifier="sd")
    piece.shape_key_add(name="Basis")
    for kb in body.data.shape_keys.key_blocks[1:]:
        kb.value = 1.0
        bpy.context.view_layer.update()
        with bpy.context.temp_override(object=piece, active_object=piece):
            bpy.ops.object.modifier_apply_as_shapekey(keep_modifier=True, modifier="sd")
        piece.data.shape_keys.key_blocks[-1].name = kb.name
        kb.value = 0.0
    piece.modifiers.remove(sd)
    rig.data.pose_position = "POSE"


def strip_helpers(body):
    """Delete MakeHuman helper geometry (kept until all assets were fitted)."""
    gi = body.vertex_groups["body"].index
    me = body.data
    bm = bmesh.new()
    bm.from_mesh(me)
    bm.verts.ensure_lookup_table()
    dl = bm.verts.layers.deform.active
    kill = [v for v in bm.verts if v[dl].get(gi, 0.0) < 0.5]
    bmesh.ops.delete(bm, geom=kill, context="VERTS")
    bm.to_mesh(me)
    bm.free()
    for m in list(body.modifiers):
        if m.type == "MASK":
            body.modifiers.remove(m)
    log("body after helper strip", len(me.vertices), "verts")


def paint_face_zones(body, anchors):
    """COLOR_0: R beard zone, G scalp zone, B |x| from face centre, A height in beard zone."""
    me = body.data
    mouth, eye, chin_z, jaw_back_y = anchors["mouth"], anchors["eye"], anchors["chin_z"], anchors["jaw_back_y"]
    scalp_i = body.vertex_groups["scalp"].index if "scalp" in body.vertex_groups else -1
    lips_i = body.vertex_groups["lips"].index if "lips" in body.vertex_groups else -1
    attr = me.color_attributes.new("Col", "FLOAT_COLOR", "POINT")
    for v in me.vertices:
        p = v.co
        scalp = lips = 0.0
        for g in v.groups:
            if g.group == scalp_i:
                scalp = g.weight
            elif g.group == lips_i:
                lips = g.weight
        r = 0.0
        if p.z > chin_z - 0.05 and p.y < jaw_back_y:
            upper = 1.0 - smooth(mouth.z + 0.022, mouth.z + 0.038, p.z)        # up to the nose base
            side = smooth(0.025, 0.06, abs(p.x))
            sideburn = side * (1.0 - smooth(eye.z - 0.035, eye.z - 0.01, p.z))
            under = smooth(chin_z - 0.03, chin_z - 0.005, p.z)                 # stops under the jaw
            front = 1.0 - smooth(jaw_back_y - 0.03, jaw_back_y, p.y)
            r = max(upper, sideburn) * under * front * (1.0 - lips)
        b = min(abs(p.x) / 0.08, 1.0)
        a = min(max((p.z - (chin_z - 0.05)) / (mouth.z + 0.04 - (chin_z - 0.05)), 0.0), 1.0)
        attr.data[v.index].color = (r, scalp, b, a)
    me.color_attributes.active_color = attr


def hide_covered_body(body, covered_set):
    """Remove body faces fully hidden under the kit (keeps one ring under each hem)."""
    covered = [i in covered_set for i in range(len(body.data.vertices))]
    me = body.data
    bm = bmesh.new()
    bm.from_mesh(me)
    bm.verts.ensure_lookup_table()
    inner = set()
    for v in bm.verts:
        if covered[v.index] and all(covered[e.other_vert(v).index] for e in v.link_edges):
            inner.add(v.index)
    faces = [f for f in bm.faces if all(v.index in inner for v in f.verts)]
    bmesh.ops.delete(bm, geom=faces, context="FACES_ONLY")
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    bm.to_mesh(me)
    bm.free()
    log("body faces hidden under kit", len(faces))


_STATE = {}


def build_kit(body, rig):
    anchors = {
        "mouth": group_centroid(body, "joint-mouth"),
        "eye": group_centroid(body, "joint-l-eye"),
        "chin_z": group_centroid(body, "joint-jaw").z - 0.045,
    }
    anchors["jaw_back_y"] = group_centroid(body, "joint-head").y + 0.02
    strip_helpers(body)
    # chin bottom from the geometry: lowest centre-line vertex on the front of the
    # face below the mouth (the jaw joint sits far higher, near the ear)
    m = anchors["mouth"]
    front = [v.co for v in body.data.vertices
             if abs(v.co.x) < 0.008 and m.z - 0.1 < v.co.z < m.z and v.co.y < m.y + 0.035]
    if front:
        tip_y = min(c.y for c in front)
        anchors["chin_z"] = min(c.z for c in front if c.y < tip_y + 0.03) + 0.008
    log("anchors", anchors)
    paint_face_zones(body, anchors)
    sk = Skeleton(rig)
    regions = classify(body, sk)
    pieces = []
    for name in ("shirt", "shorts", "socks", "boots", "shirt_long", "gloves"):
        if name == "boots":
            pc = make_boots(body, rig, regions[name])
        else:
            pc = make_piece(body, rig, regions[name], name, name in ("shirt", "shorts", "socks", "shirt_long"))
        bind_shape_keys(pc, body, rig)
        pieces.append(pc)
    # skin is removed only where the OUTFIELD kit always covers it
    covered = set()
    for name in ("shirt", "shorts", "socks", "boots"):
        covered |= set(regions[name].keys())
    _STATE["covered"] = covered
    return pieces


def finalize_body(body):
    hide_covered_body(body, _STATE["covered"])
    body.data.materials.clear()
    body.data.materials.append(bpy.data.materials.new("skin"))
    for o in bpy.data.objects:
        if o.type == "MESH" and o != body and not o.name.startswith("Kit_"):
            o.data.materials.clear()
            o.data.materials.append(bpy.data.materials.new(o.name.lower()))
    # all vertex groups except the bones are helpers: drop them to keep the export small
    for o in bpy.data.objects:
        if o.type != "MESH":
            continue
        rig = o.parent
        bones = set(b.name for b in rig.data.bones) if rig else set()
        for g in list(o.vertex_groups):
            if g.name not in bones:
                o.vertex_groups.remove(g)


def export(rig, path):
    bpy.ops.object.select_all(action="DESELECT")
    rig.select_set(True)
    for o in rig.children_recursive:
        o.select_set(True)
    bpy.context.view_layer.objects.active = rig
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True,
                              export_skins=True, export_morph=True, export_morph_normal=False,
                              export_animations=False, export_yup=True, export_image_format="NONE",
                              export_vertex_color="ACTIVE", export_apply=False,
                              export_try_sparse_sk=True, export_morph_tangent=False)
    tri = 0
    for o in rig.children_recursive:
        if o.type == "MESH":
            tri += sum(len(p.vertices) - 2 for p in o.data.polygons)
            log("mesh", o.name, len(o.data.vertices), "verts", len(o.data.shape_keys.key_blocks) - 1 if o.data.shape_keys else 0, "keys")
    log("exported", path, "triangles", tri)
