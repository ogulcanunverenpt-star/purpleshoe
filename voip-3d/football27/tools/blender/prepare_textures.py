"""Copies the CC0 MakeHuman textures used by the footballer into assets/characters/textures."""
import os, sys
from PIL import Image
U = os.path.join(os.environ["APPDATA"], "Blender Foundation", "Blender", "5.3", "extensions", ".user", "blender_org", "mpfb", "data")
OUT = sys.argv[1]
os.makedirs(OUT, exist_ok=True)
SKINS = {"skin_african_young": "young_african_male/young_darkskinned_male_diffuse.png",
         "skin_african_mature": "middleage_african_male/middleage_darkskinned_male_diffuse.png",
         "skin_asian_young": "young_asian_male/young_lightskinned_male_diffuse3.png",
         "skin_asian_mature": "middleage_asian_male/middleage_lightskinned_male_diffuse2.png",
         "skin_caucasian_young": "young_caucasian_male/young_lightskinned_male_diffuse.png",
         "skin_caucasian_young2": "young_caucasian_male2/young_lightskinned_male_diffuse2.png",
         "skin_caucasian_mature": "middleage_caucasian_male/middleage_lightskinned_male_diffuse.png"}
def save(src, name, size, fmt, sat=1.0):
    im = Image.open(os.path.join(U, src))
    if sat != 1.0:
        from PIL import ImageEnhance
        a = im.getchannel("A") if im.mode == "RGBA" else None
        im = ImageEnhance.Color(im.convert("RGB")).enhance(sat)
        if a is not None:
            im.putalpha(a)
    if size and im.size[0] > size:
        im = im.resize((size, size), Image.LANCZOS)
    if fmt == "jpg":
        im.convert("RGB").save(os.path.join(OUT, name + ".jpg"), quality=92)
    else:
        im.save(os.path.join(OUT, name + ".png"), optimize=True)
    print(name, im.size)
for k, v in SKINS.items():
    save("skins/" + v, k, 2048, "jpg")
for h, f in {"short01": "short01_diffuse", "short02": "short02_diffuse", "short04": "short04_diffuse",
             "afro01": "afro_diffuse", "long01": "long01_diffuse", "ponytail01": "ponytail01_diffuse"}.items():
    save("hair/%s/%s.png" % (h, f), "hair_" + h, 1024, "png")
for e in ["eyebrow001", "eyebrow003", "eyebrow006", "eyebrow008", "eyebrow010", "eyebrow012"]:
    save("eyebrows/%s/%s.png" % (e, e), "brow_" + e, 512, "png")
save("eyelashes/eyelashes02/eyelashes02.png", "eyelashes", 512, "png")
for e in ["brown", "brownlight", "blue", "green", "grey", "deepblue", "bluegreen"]:
    save("eyes/materials/%s_eye.png" % e, "eye_" + e, 512, "png", 0.55 if e.startswith("brown") else 0.85)
save("teeth/teeth_base/teeth.png", "teeth", 1024, "jpg")
save("tongue/tongue01/tongue01_diffuse.png", "tongue", 512, "jpg")
