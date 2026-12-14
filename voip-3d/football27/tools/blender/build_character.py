# FOOTBALL 27 character pipeline (Blender 5.x + MPFB 2, CC0 MakeHuman assets).
#
# Builds ONE customisable footballer and exports it to GLB:
#   * athletic male base body (MakeHuman macros), game_engine rig (53 bones)
#   * shape keys for body build, ethnicity-driven facial structure, ~30 face
#     features and facial expressions -> Godot mixes them per player, so
#     hundreds of different players come from one asset
#   * eyes, eyebrows (several), eyelashes, teeth and all hairstyles as
#     separate skinned meshes that carry the same shape keys
#   * football kit generated from the body surface: shirt, shorts, socks,
#     boots (skinned, with the body shape keys), shirt UV2 for numbers/names
#   * vertex colours on the body: R = beard/stubble zone, G = scalp zone
#
# Usage:
#   blender -b --python tools/blender/build_character.py -- <out.glb>
import bpy, bmesh, os, sys, math, glob
from mathutils import Vector
from bl_ext.blender_org.mpfb.services.humanservice import HumanService
from bl_ext.blender_org.mpfb.services.targetservice import TargetService
from bl_ext.blender_org.mpfb.services.clothesservice import ClothesService
from bl_ext.blender_org.mpfb.entities.objectproperties import HumanObjectProperties

OUT = sys.argv[sys.argv.index("--") + 1]
EXT = os.path.join(os.environ["APPDATA"], "Blender Foundation", "Blender", "5.3", "extensions")
SYS_TARGETS = os.path.join(EXT, "blender_org", "mpfb", "data", "targets")
USER_DATA = os.path.join(EXT, ".user", "blender_org", "mpfb", "data")

BASE_MACRO = {"gender": 1.0, "age": 0.5, "muscle": 0.62, "weight": 0.5, "proportions": 0.85,
              "height": 0.5, "cupsize": 0.5, "firmness": 0.5,
              "race": {"asian": 0.333, "caucasian": 0.334, "african": 0.333}}

# Body / ethnicity variants captured from MakeHuman macro changes.
MACRO_KEYS = {
    "body_muscular": {"muscle": 0.95},
    "body_lean": {"muscle": 0.35},
    "body_heavy": {"weight": 0.78},
    "body_slim": {"weight": 0.28},
    "face_mature": {"age": 0.62},
    "race_african": {"race": {"african": 1.0, "asian": 0.0, "caucasian": 0.0}},
    "race_asian": {"race": {"african": 0.0, "asian": 1.0, "caucasian": 0.0}},
    "race_caucasian": {"race": {"african": 0.0, "asian": 0.0, "caucasian": 1.0}},
}

# Face features: key name -> target files (l-/r- pairs are merged into one key).
FACE_KEYS = {
    "jaw_wide": ["chin/chin-width-incr"], "jaw_narrow": ["chin/chin-width-decr"],
    "chin_prominent": ["chin/chin-prominent-incr"], "chin_long": ["chin/chin-height-incr"],
    "chin_short": ["chin/chin-height-decr"], "chin_cleft": ["chin/chin-cleft-incr"],
    "head_square": ["head/head-square"], "head_oval": ["head/head-oval"], "head_round": ["head/head-round"],
    "head_long": ["head/head-scale-vert-incr"], "head_wide": ["head/head-scale-horiz-incr"],
    "head_narrow": ["head/head-scale-horiz-decr"],
    "nose_wide": ["nose/nose-scale-horiz-incr"], "nose_narrow": ["nose/nose-scale-horiz-decr"],
    "nose_long": ["nose/nose-scale-vert-incr"], "nose_short": ["nose/nose-scale-vert-decr"],
    "nose_hump": ["nose/nose-hump-incr"], "nose_flat": ["nose/nose-flaring-incr", "nose/nose-scale-depth-decr"],
    "nose_big_tip": ["nose/nose-point-width-incr"],
    "ears_big": ["ears/l-ear-scale-incr", "ears/r-ear-scale-incr"],
    "ears_small": ["ears/l-ear-scale-decr", "ears/r-ear-scale-decr"],
    "ears_out": ["ears/l-ear-wing-incr", "ears/r-ear-wing-incr"],
    "eyes_big": ["eyes/l-eye-scale-incr", "eyes/r-eye-scale-incr"],
    "eyes_small": ["eyes/l-eye-scale-decr", "eyes/r-eye-scale-decr"],
    "eyes_wide_set": ["eyes/l-eye-trans-out", "eyes/r-eye-trans-out"],
    "eyes_close_set": ["eyes/l-eye-trans-in", "eyes/r-eye-trans-in"],
    "eye_bags": ["eyes/l-eye-bag-incr", "eyes/r-eye-bag-incr"],
    "brow_ridge": ["forehead/forehead-nubian-incr"], "forehead_sloped": ["forehead/forehead-trans-backward"],
    "cheekbones_high": ["cheek/l-cheek-bones-incr", "cheek/r-cheek-bones-incr"],
    "cheeks_hollow": ["cheek/l-cheek-volume-decr", "cheek/r-cheek-volume-decr"],
    "lips_full": ["mouth/mouth-upperlip-volume-incr", "mouth/mouth-lowerlip-volume-incr"],
    "lips_thin": ["mouth/mouth-upperlip-volume-decr", "mouth/mouth-lowerlip-volume-decr"],
    "mouth_wide": ["mouth/mouth-scale-horiz-incr"],
    "neck_thick": ["neck/neck-scale-horiz-incr", "neck/neck-scale-depth-incr"],
}

EXPR = "expression/units/caucasian/"
EXPRESSION_KEYS = {
    "ex_blink": [EXPR + "eye-left-closure", EXPR + "eye-right-closure"],
    "ex_mouth_open": [EXPR + "mouth-open"],
    "ex_smile": [EXPR + "mouth-corner-puller", EXPR + "mouth-upward-retraction"],
    "ex_frown": [EXPR + "mouth-depression"],
    "ex_grimace": [EXPR + "mouth-retraction", EXPR + "nose-compression"],
    "ex_brows_up": [EXPR + "eyebrows-left-up", EXPR + "eyebrows-right-up"],
    "ex_brows_down": [EXPR + "eyebrows-left-down", EXPR + "eyebrows-right-down"],
    "ex_brows_sad": [EXPR + "eyebrows-left-inner-up", EXPR + "eyebrows-right-inner-up"],
    "ex_squint": [EXPR + "eye-left-slit", EXPR + "eye-right-slit"],
}

BODYPARTS = [("eyes/high-poly/high-poly.mhclo", "Eyes"),
             ("eyelashes/eyelashes02/eyelashes02.mhclo", "Eyelashes"),
             ("teeth/teeth_base/teeth_base.mhclo", "Teeth"),
             ("tongue/tongue01/tongue01.mhclo", "Tongue")]
EYEBROWS = ["eyebrow001", "eyebrow003", "eyebrow006", "eyebrow008", "eyebrow010", "eyebrow012"]
HAIRS = ["short01", "short02", "short04", "afro01", "long01", "ponytail01"]


def log(*a):
    print("[F27]", *a, flush=True)


def target_path(rel):
    for base in (SYS_TARGETS, os.path.join(USER_DATA, "targets")):
        p = os.path.join(base, rel + ".target.gz")
        if os.path.exists(p):
            return p
    return None


def set_macros(bm, macro):
    for k, v in macro.items():
        if k == "race":
            for rk, rv in v.items():
                HumanObjectProperties.set_value(rk, rv, entity_reference=bm)
        else:
            HumanObjectProperties.set_value(k, v, entity_reference=bm)
    TargetService.reapply_macro_details(bm)


def mix_coords(obj):
    """Current shape-key mix as a flat list of coordinates."""
    k = obj.shape_key_add(name="__mix", from_mix=True)
    co = [0.0] * (len(obj.data.vertices) * 3)
    k.data.foreach_get("co", co)
    obj.shape_key_remove(k)
    return co


def zero_keys(obj):
    if obj.data.shape_keys:
        for kb in obj.data.shape_keys.key_blocks[1:]:
            kb.value = 0.0


def add_key_from_coords(obj, name, coords):
    if obj.data.shape_keys is None:
        obj.shape_key_add(name="Basis")
    k = obj.shape_key_add(name=name, from_mix=False)
    k.data.foreach_set("co", coords)
    return k


def _fresh_coords(macro):
    """Coordinates of a separately created human (clean macro evaluation)."""
    import copy
    h = HumanService.create_human(macro_detail_dict=copy.deepcopy(macro), scale=0.1, feet_on_ground=True)
    co = mix_coords(h) if h.data.shape_keys else [0.0] * (len(h.data.vertices) * 3)
    if not h.data.shape_keys:
        h.data.vertices.foreach_get("co", co)
    me = h.data
    bpy.data.objects.remove(h)
    bpy.data.meshes.remove(me)
    return co


def build_body():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    import copy
    base = _fresh_coords(BASE_MACRO)
    captured = {}
    for name, change in MACRO_KEYS.items():
        m = copy.deepcopy(BASE_MACRO)
        for k, v in change.items():
            m[k] = v
        captured[name] = _fresh_coords(m)
        mx = max(abs(c - b0) for c, b0 in zip(captured[name], base))
        log("macro key", name, "max delta %.3f" % mx)
    bm = HumanService.create_human(macro_detail_dict=copy.deepcopy(BASE_MACRO), scale=0.1, feet_on_ground=True)
    bm.name = "Body"
    TargetService.bake_targets(bm)
    bm.shape_key_add(name="Basis")
    cur = [0.0] * (len(bm.data.vertices) * 3)
    bm.data.vertices.foreach_get("co", cur)
    for name, co in captured.items():
        add_key_from_coords(bm, name, [b + (c - b0) for b, c, b0 in zip(cur, co, base)])
    for table in (FACE_KEYS, EXPRESSION_KEYS):
        for name, files in table.items():
            zero_keys(bm)
            tmp = []
            for f in files:
                p = target_path(f)
                if p is None:
                    log("missing target", f)
                    continue
                tmp.append(TargetService.load_target(bm, p, weight=1.0, name="__t%d" % len(tmp)))
            if not tmp:
                continue
            co = mix_coords(bm)
            for t in tmp:
                bm.shape_key_remove(t)
            zero_keys(bm)
            add_key_from_coords(bm, name, co)
    zero_keys(bm)
    log("body keys", len(bm.data.shape_keys.key_blocks) - 1, "verts", len(bm.data.vertices))
    return bm


def add_assets(bm):
    assets = []
    for rel, kind in BODYPARTS:
        p = os.path.join(USER_DATA, rel)
        o = HumanService.add_mhclo_asset(p, bm, asset_type=kind, subdiv_levels=0)
        o.name = kind
        assets.append(o)
    for e in EYEBROWS:
        o = HumanService.add_mhclo_asset(os.path.join(USER_DATA, "eyebrows", e, e + ".mhclo"), bm, asset_type="Eyebrows", subdiv_levels=0)
        o.name = "Brow_" + e
        assets.append(o)
    for h in HAIRS:
        o = HumanService.add_mhclo_asset(os.path.join(USER_DATA, "hair", h, h + ".mhclo"), bm, asset_type="Hair", subdiv_levels=0)
        o.name = "Hair_" + h
        assets.append(o)
    return assets


def transfer_keys_by_refit(bm, assets):
    """Give every fitted asset the body's shape keys (refit at each key = 1)."""
    keys = [kb for kb in bm.data.shape_keys.key_blocks[1:]]
    base = {}
    for a in assets:
        a.shape_key_add(name="Basis")
    for kb in keys:
        zero_keys(bm)
        kb.value = 1.0
        for a in assets:
            ClothesService.fit_clothes_to_human(a, bm, set_parent=False)
            co = [0.0] * (len(a.data.vertices) * 3)
            a.data.vertices.foreach_get("co", co)
            add_key_from_coords(a, kb.name, co)
    zero_keys(bm)
    for a in assets:
        ClothesService.fit_clothes_to_human(a, bm, set_parent=False)
        co = [0.0] * (len(a.data.vertices) * 3)
        a.data.vertices.foreach_get("co", co)
        a.data.shape_keys.key_blocks["Basis"].data.foreach_set("co", co)
    log("transferred", len(keys), "keys to", len(assets), "assets")


def main():
    bm = build_body()
    rig = HumanService.add_builtin_rig(bm, "game_engine")
    rig.name = "Footballer"
    assets = add_assets(bm)
    import kit  # noqa: E402  (tools/blender/kit.py)
    # Attachments follow the body's shape keys through a Surface Deform bound to
    # the FULL basemesh (helper shells around eyes/teeth included).
    for a in assets:
        kit.bind_shape_keys(a, bm, rig)
    log("bound", len(assets), "attachments to", len(bm.data.shape_keys.key_blocks) - 1, "body keys")
    kit.build_kit(bm, rig)
    kit.finalize_body(bm)
    kit.export(rig, OUT)


if __name__ == "__main__":
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    main()
