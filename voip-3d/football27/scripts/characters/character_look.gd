class_name CharacterLook
extends RefCounted
## Appearance of one footballer: everything needed to dress the shared
## footballer.glb (shape-key weights, skin texture + tint, hair, eyes, facial
## hair, height). Generated deterministically from a seed so hundreds of
## distinct players need no hand modelling.

const SKINS := {
	"african": ["skin_african_young", "skin_african_mature"],
	"asian": ["skin_asian_young", "skin_asian_mature"],
	"caucasian": ["skin_caucasian_young", "skin_caucasian_young2", "skin_caucasian_mature"],
}
const HAIRS := ["short01", "short02", "short04", "afro01", "long01", "ponytail01"]
const BROWS := ["eyebrow001", "eyebrow003", "eyebrow006", "eyebrow008", "eyebrow010", "eyebrow012"]
const EYES := ["brown", "brownlight", "blue", "green", "grey", "deepblue", "bluegreen"]
## Mutually exclusive face features (one of each pair at most).
const FACE_PAIRS := [
	["jaw_wide", "jaw_narrow"], ["chin_long", "chin_short"], ["nose_wide", "nose_narrow"],
	["nose_long", "nose_short"], ["ears_big", "ears_small"], ["eyes_big", "eyes_small"],
	["eyes_wide_set", "eyes_close_set"], ["lips_full", "lips_thin"], ["head_wide", "head_narrow"],
	["head_square", "head_oval", "head_round"],
]
const FACE_SINGLES := ["chin_prominent", "chin_cleft", "nose_hump", "nose_flat", "nose_big_tip", "ears_out",
	"eye_bags", "brow_ridge", "forehead_sloped", "cheekbones_high", "cheeks_hollow", "mouth_wide", "head_long", "neck_thick"]
const BEARD_NAMES := ["Clean", "Stubble", "Full beard", "Goatee", "Moustache + goatee", "Chin strap"]

var seed_value := 0
var ethnicity := "caucasian"
var race := {"african": 0.0, "asian": 0.0, "caucasian": 1.0}
var skin := "skin_caucasian_young"
var skin_tint := Color(1, 1, 1)
var mature := 0.0
var face := {}               # shape key -> weight
var build := {}              # body_muscular / body_lean / body_heavy / body_slim
var height_scale := 1.0
var hair := "short02"        # "" = shaved / buzz cut
var hair_color := Color(0.08, 0.06, 0.05)
var buzz := 0.0
var brow := "eyebrow003"
var eye := "brown"
var beard_style := 0         # index in BEARD_NAMES
var beard_density := 0.0


static func generate(seed_in: int, keeper: bool = false) -> CharacterLook:
	var l := CharacterLook.new()
	l.seed_value = seed_in
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_in * 7919 + 13
	var r := rng.randf()
	if r < 0.36:
		l.ethnicity = "african"
	elif r < 0.78:
		l.ethnicity = "caucasian"
	elif r < 0.92:
		l.ethnicity = "asian"
	else:
		l.ethnicity = "mixed"
	match l.ethnicity:
		"african":
			l.race = {"african": rng.randf_range(0.75, 1.0), "asian": 0.0, "caucasian": 0.0}
			l.race["caucasian"] = 1.0 - l.race["african"]
		"asian":
			l.race = {"african": 0.0, "asian": rng.randf_range(0.75, 1.0), "caucasian": 0.0}
			l.race["caucasian"] = 1.0 - l.race["asian"]
		"caucasian":
			l.race = {"african": 0.0, "asian": 0.0, "caucasian": rng.randf_range(0.8, 1.0)}
			l.race["asian"] = (1.0 - l.race["caucasian"]) * rng.randf()
		_:
			var a := rng.randf_range(0.3, 0.6)
			l.race = {"african": a, "asian": rng.randf_range(0.0, 0.2), "caucasian": 1.0 - a}
	l.mature = clampf(rng.randfn(0.25, 0.25), 0.0, 1.0)
	var skin_group := l.ethnicity if l.ethnicity != "mixed" else ("african" if rng.randf() < 0.6 else "caucasian")
	var options: Array = SKINS[skin_group]
	l.skin = options[mini(int(l.mature * options.size()), options.size() - 1)] if rng.randf() < 0.7 else options[rng.randi() % options.size()]
	# Tint widens each texture into a range of tones.
	var t := rng.randf_range(-1.0, 1.0)
	if l.ethnicity == "mixed":
		t = rng.randf_range(0.2, 1.0)
	l.skin_tint = Color(1.0 + t * 0.08, 1.0 + t * 0.05, 1.0 + t * 0.02) if skin_group != "african" else Color(1.0 + t * 0.12, 1.0 + t * 0.1, 1.0 + t * 0.08)
	# Face: one side of several pairs plus a few singles.
	for pair in FACE_PAIRS:
		if rng.randf() < 0.6:
			l.face[pair[rng.randi() % pair.size()]] = rng.randf_range(0.2, 0.85)
	for i in rng.randi_range(2, 5):
		l.face[FACE_SINGLES[rng.randi() % FACE_SINGLES.size()]] = rng.randf_range(0.2, 0.8)
	# Build and height (keepers taller).
	l.height_scale = clampf(rng.randfn(1.035 if keeper else 1.0, 0.035), 0.93, 1.1)
	l.build = {"body_muscular": rng.randf_range(0.0, 0.8), "body_lean": rng.randf_range(0.0, 0.6),
		"body_heavy": rng.randf_range(0.0, 0.35), "body_slim": rng.randf_range(0.0, 0.4)}
	# Hair.
	var hr := rng.randf()
	match l.ethnicity:
		"african":
			l.hair = ["afro01", "afro01", "short04", "short02", "short01", ""][mini(int(hr * 6.0), 5)]
		_:
			l.hair = ["short02", "short01", "short04", "short02", "short01", "ponytail01", "long01", ""][mini(int(hr * 8.0), 7)]
	if l.hair == "":
		l.buzz = rng.randf_range(0.25, 0.9)
	elif l.hair == "short04":
		l.buzz = rng.randf_range(0.3, 0.6)
	var hc := rng.randf()
	if l.ethnicity == "caucasian" and hc < 0.45:
		l.hair_color = [Color(0.32, 0.2, 0.11), Color(0.55, 0.4, 0.22), Color(0.72, 0.58, 0.36), Color(0.45, 0.17, 0.07)][rng.randi() % 4]
	elif hc < 0.75:
		l.hair_color = Color(0.06, 0.045, 0.035)
	else:
		l.hair_color = Color(0.16, 0.1, 0.06)
	if l.mature > 0.75 and rng.randf() < 0.4:
		l.hair_color = l.hair_color.lerp(Color(0.5, 0.48, 0.46), 0.45)
	l.brow = BROWS[rng.randi() % BROWS.size()]
	if l.ethnicity == "caucasian":
		l.eye = EYES[rng.randi() % EYES.size()]
	else:
		l.eye = ["brown", "brown", "brownlight"][rng.randi() % 3]
	var b := rng.randf()
	l.beard_style = 0 if b < 0.35 else (1 if b < 0.62 else (2 if b < 0.75 else (3 if b < 0.85 else (4 if b < 0.94 else 5))))
	l.beard_density = rng.randf_range(0.55, 0.95)
	return l


## Shape-key weights to apply (everything else 0).
func shape_weights() -> Dictionary:
	var w := {}
	for k: String in face:
		w[k] = face[k]
	for k: String in build:
		w[k] = build[k]
	w["race_african"] = race["african"]
	w["race_asian"] = race["asian"]
	w["race_caucasian"] = race["caucasian"]
	w["face_mature"] = mature
	return w


func describe() -> String:
	var parts := PackedStringArray()
	parts.append("%s, %.2f m" % [ethnicity.capitalize(), 1.73 * height_scale])
	parts.append("Hair: %s" % ("shaved" if hair == "" else hair.rstrip("0123456789")))
	parts.append("Facial hair: %s" % BEARD_NAMES[beard_style])
	parts.append("Eyes: %s" % eye)
	return " · ".join(parts)


# ------------------------------------------------------------------ database appearance
## Appearance as stored in the database (appearances.json): the seed fixes the
## face shape; the listed fields are explicit so they can be edited by hand
## or in CSV. Missing fields fall back to what the seed generates.
const ETHNICITIES := ["african", "asian", "caucasian", "mixed"]


static func all_skins() -> Array:
	var out: Array = []
	for g in SKINS:
		out.append_array(SKINS[g])
	return out


static func appearance_of(l: CharacterLook) -> Dictionary:
	return {"look_seed": l.seed_value, "ethnicity": l.ethnicity, "skin": l.skin, "hair": l.hair,
		"hair_color": "#" + l.hair_color.to_html(false), "eye": l.eye, "brow": l.brow,
		"beard": l.beard_style}


## Builds the look for a database player. `bmi` shapes the body build.
static func from_appearance(ap: Dictionary, keeper: bool, height_scale_in: float = 1.0, bmi: float = 23.0) -> CharacterLook:
	var l := generate(int(ap.get("look_seed", 0)), keeper)
	var eth := str(ap.get("ethnicity", l.ethnicity))
	if eth != l.ethnicity and eth in ETHNICITIES:
		l.ethnicity = eth
		match eth:
			"african": l.race = {"african": 0.9, "asian": 0.0, "caucasian": 0.1}
			"asian": l.race = {"african": 0.0, "asian": 0.9, "caucasian": 0.1}
			"caucasian": l.race = {"african": 0.0, "asian": 0.05, "caucasian": 0.95}
			_: l.race = {"african": 0.45, "asian": 0.1, "caucasian": 0.45}
	if ap.has("skin") and str(ap["skin"]) in all_skins():
		l.skin = str(ap["skin"])
	if ap.has("hair") and (str(ap["hair"]) == "" or str(ap["hair"]) in HAIRS):
		l.hair = str(ap["hair"])
		if l.hair == "" and l.buzz <= 0.0:
			l.buzz = 0.5
	if ap.has("hair_color") and Color.html_is_valid(str(ap["hair_color"])):
		l.hair_color = Color.html(str(ap["hair_color"]))
	if ap.has("eye") and str(ap["eye"]) in EYES:
		l.eye = str(ap["eye"])
	if ap.has("brow") and str(ap["brow"]) in BROWS:
		l.brow = str(ap["brow"])
	if ap.has("beard"):
		l.beard_style = clampi(int(ap["beard"]), 0, BEARD_NAMES.size() - 1)
	l.height_scale = height_scale_in
	# Build from body-mass index: lean below ~22, heavier / more muscular above.
	var heavy := clampf((bmi - 23.5) / 4.0, 0.0, 1.0)
	var lean := clampf((22.5 - bmi) / 3.0, 0.0, 1.0)
	l.build["body_heavy"] = heavy * 0.45
	l.build["body_lean"] = lean * 0.7
	l.build["body_slim"] = lean * 0.35
	l.build["body_muscular"] = clampf(l.build.get("body_muscular", 0.4) * 0.5 + heavy * 0.4 + 0.15, 0.0, 0.9)
	return l


static func validate_appearance(ap: Dictionary, who: String) -> PackedStringArray:
	var e := PackedStringArray()
	if ap.is_empty():
		return e
	if ap.has("ethnicity") and not str(ap["ethnicity"]) in ETHNICITIES:
		e.append("%s: unknown ethnicity '%s'" % [who, ap["ethnicity"]])
	if ap.has("skin") and not str(ap["skin"]) in all_skins():
		e.append("%s: unknown skin '%s'" % [who, ap["skin"]])
	if ap.has("hair") and str(ap["hair"]) != "" and not str(ap["hair"]) in HAIRS:
		e.append("%s: unknown hair '%s'" % [who, ap["hair"]])
	if ap.has("hair_color") and not Color.html_is_valid(str(ap["hair_color"])):
		e.append("%s: bad hair_color '%s'" % [who, ap["hair_color"]])
	if ap.has("eye") and not str(ap["eye"]) in EYES:
		e.append("%s: unknown eye '%s'" % [who, ap["eye"]])
	if ap.has("brow") and not str(ap["brow"]) in BROWS:
		e.append("%s: unknown brow '%s'" % [who, ap["brow"]])
	if ap.has("beard") and (int(ap["beard"]) < 0 or int(ap["beard"]) >= BEARD_NAMES.size()):
		e.append("%s: beard must be 0..%d" % [who, BEARD_NAMES.size() - 1])
	return e
