class_name FootballerAvatar
extends Node3D
## One realistic footballer built from the shared, customisable
## assets/characters/footballer.glb (MakeHuman CC0 body + generated kit).
## Appearance comes from a CharacterLook (shape keys, textures, hair, facial
## hair); the kit from a KitStyle dictionary. Animations are humanoid-retargeted
## clips (Quaternius CC0 + FOOTBALL 27's own football clips) played through
## an AnimationPlayer owned by this node.

const SCENE_PATH := "res://football27/assets/characters/footballer.glb"
const TEX := "res://football27/assets/characters/textures/"
const ANIM_SOURCES := {
	"ual1": "res://football27/assets/animations/ual1.glb",
	"ual2": "res://football27/assets/animations/ual2.glb",
}

static var _scene: PackedScene
static var _library: AnimationLibrary
static var _tex_cache := {}
static var _skin_shader: Shader
static var _hair_shader: Shader
static var _kit_shader: Shader

var rig_root: Node3D
var skeleton: Skeleton3D
var anim: AnimationPlayer
var look: CharacterLook
var kit := {}
var keeper := false
var _meshes := {}            # name -> MeshInstance3D
var _skin_mat: ShaderMaterial
var _text_vp: SubViewport
var _kit_mats := {}


## Drops the shared GLB / clip / texture caches (called on shutdown so no
## resources are reported as leaked at exit).
static func release_caches() -> void:
	_scene = null
	_library = null
	_tex_cache.clear()
	_skin_shader = null
	_hair_shader = null
	_kit_shader = null


static func _load_tex(name: String) -> Texture2D:
	if not _tex_cache.has(name):
		var p := TEX + name + (".jpg" if ResourceLoader.exists(TEX + name + ".jpg") else ".png")
		_tex_cache[name] = load(p)
	return _tex_cache[name]


static func library() -> AnimationLibrary:
	if _library == null:
		_library = AnimationLibrary.new()
		for prefix: String in ANIM_SOURCES:
			var path: String = ANIM_SOURCES[prefix]
			if not ResourceLoader.exists(path):
				continue
			var inst: Node = (load(path) as PackedScene).instantiate()
			var ap := inst.find_child("AnimationPlayer", true, false) as AnimationPlayer
			if ap != null:
				for lib_name in ap.get_animation_library_list():
					var lib := ap.get_animation_library(lib_name)
					for an in lib.get_animation_list():
						_library.add_animation("%s_%s" % [prefix, an], lib.get_animation(an))
			inst.free()
	return _library


func _init() -> void:
	if _scene == null:
		_scene = load(SCENE_PATH)
		_skin_shader = load("res://football27/shaders/character_skin.gdshader")
		_hair_shader = load("res://football27/shaders/character_hair.gdshader")
		_kit_shader = load("res://football27/shaders/kit_cloth.gdshader")
	rig_root = _scene.instantiate()
	add_child(rig_root)
	skeleton = rig_root.find_child("GeneralSkeleton", true, false) as Skeleton3D
	if skeleton == null:
		skeleton = rig_root.find_child("*", true, false) as Skeleton3D
	for m in rig_root.find_children("*", "MeshInstance3D", true, false):
		_meshes[m.name] = m
	anim = AnimationPlayer.new()
	anim.name = "Anim"
	add_child(anim)
	anim.root_node = anim.get_path_to(rig_root)
	var lib := library()
	if not lib.has_animation("fb_idle") and skeleton != null:
		FootballAnims.add_to(lib, skeleton)
	anim.add_animation_library("", lib)
	_relax_fingers()
	# Footballer faces local +Z already (glTF export of a -Y facing MakeHuman).


## Finger tracks are not retargeted (the source rigs' finger rolls differ and
## pinch the mesh), so every hand gets the same relaxed procedural curl.
const FINGER_CURL := {"Proximal": 0.32, "Intermediate": 0.5, "Distal": 0.3}
func _relax_fingers() -> void:
	if skeleton == null:
		return
	for side in ["Left", "Right"]:
		for f in ["Index", "Middle", "Ring", "Little"]:
			var spread: float = {"Index": 0.85, "Middle": 1.0, "Ring": 1.1, "Little": 1.2}[f]
			for seg in FINGER_CURL:
				var bi := skeleton.find_bone(side + f + seg)
				if bi >= 0:
					var r := skeleton.get_bone_rest(bi).basis.get_rotation_quaternion()
					skeleton.set_bone_pose_rotation(bi, r * Quaternion(Vector3.RIGHT, FINGER_CURL[seg] * spread))
		for seg in ["Proximal", "Distal"]:
			var ti := skeleton.find_bone(side + "Thumb" + seg)
			if ti >= 0:
				var r := skeleton.get_bone_rest(ti).basis.get_rotation_quaternion()
				skeleton.set_bone_pose_rotation(ti, r * Quaternion(Vector3.RIGHT, 0.2))


func mesh(name: String) -> MeshInstance3D:
	return _meshes.get(name)


func apply_look(l: CharacterLook) -> void:
	look = l
	rig_root.scale = Vector3.ONE * l.height_scale
	var w := l.shape_weights()
	for m: MeshInstance3D in _meshes.values():
		var am := m.mesh as ArrayMesh
		for i in am.get_blend_shape_count():
			var bn := String(am.get_blend_shape_name(i))
			m.set_blend_shape_value(i, float(w.get(bn, 0.0)))
	for n: String in _meshes:
		if n.begins_with("Hair_"):
			_meshes[n].visible = n == "Hair_" + l.hair
		elif n.begins_with("Brow_"):
			_meshes[n].visible = n == "Brow_" + l.brow
	# Skin
	_skin_mat = ShaderMaterial.new()
	_skin_mat.shader = _skin_shader
	_skin_mat.set_shader_parameter("albedo_tex", _load_tex(l.skin))
	_skin_mat.set_shader_parameter("tint", Vector3(l.skin_tint.r, l.skin_tint.g, l.skin_tint.b))
	_skin_mat.set_shader_parameter("hair_color", l.hair_color)
	_skin_mat.set_shader_parameter("buzz", l.buzz)
	var st := l.beard_style
	_skin_mat.set_shader_parameter("stubble", 0.0 if st == 0 else (0.85 if st == 1 else 0.5))
	_skin_mat.set_shader_parameter("beard", l.beard_density if st >= 2 else 0.0)
	_skin_mat.set_shader_parameter("beard_style", [0, 0, 0, 1, 2, 3][st])
	mesh("Body").set_surface_override_material(0, _skin_mat)
	# Hair, brows, lashes
	if l.hair != "":
		_meshes["Hair_" + l.hair].set_surface_override_material(0, _hair_mat("hair_" + l.hair, l.hair_color, 0.4))
	_meshes["Brow_" + l.brow].set_surface_override_material(0, _hair_mat("brow_" + l.brow, l.hair_color.darkened(0.2), 0.3))
	mesh("Eyelashes").set_surface_override_material(0, _hair_mat("eyelashes", Color(0.03, 0.025, 0.02), 0.3))
	# Eyes, teeth, tongue
	var eye := StandardMaterial3D.new()
	eye.albedo_texture = _load_tex("eye_" + l.eye)
	eye.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	eye.alpha_scissor_threshold = 0.5
	eye.roughness = 0.08
	eye.clearcoat_enabled = true
	eye.clearcoat = 1.0
	eye.clearcoat_roughness = 0.02
	mesh("Eyes").set_surface_override_material(0, eye)
	var teeth := StandardMaterial3D.new()
	teeth.albedo_texture = _load_tex("teeth")
	teeth.roughness = 0.25
	mesh("Teeth").set_surface_override_material(0, teeth)
	var tongue := StandardMaterial3D.new()
	tongue.albedo_texture = _load_tex("tongue")
	tongue.roughness = 0.35
	mesh("Tongue").set_surface_override_material(0, tongue)


func _hair_mat(tex: String, col: Color, cut: float) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = _hair_shader
	m.set_shader_parameter("tex", _load_tex(tex))
	m.set_shader_parameter("hair_color", col)
	m.set_shader_parameter("alpha_cut", cut)
	return m


## kit keys: primary, secondary, trim, shorts, socks, pattern, text_color,
## boot, boot_accent, name, number, keeper (bool), glove, glove_palm.
func apply_kit(k: Dictionary) -> void:
	kit = k
	keeper = bool(k.get("keeper", false))
	mesh("Kit_shirt").visible = not keeper
	mesh("Kit_shirt_long").visible = keeper
	mesh("Kit_gloves").visible = keeper
	var text := _make_text_texture(str(k.get("name", "")), int(k.get("number", 0)))
	var shirt := _kit_mat(0, k["primary"], k.get("secondary", k["primary"]), k.get("trim", Color.WHITE), int(k.get("pattern", 0)))
	shirt.set_shader_parameter("text_tex", text)
	shirt.set_shader_parameter("has_text", true)
	shirt.set_shader_parameter("text_color", k.get("text_color", Color.WHITE))
	mesh("Kit_shirt").set_surface_override_material(0, shirt)
	mesh("Kit_shirt_long").set_surface_override_material(0, shirt)
	var shorts := _kit_mat(1, k.get("shorts", Color.WHITE), k.get("shorts", Color.WHITE), k.get("trim", Color.WHITE), 0)
	shorts.set_shader_parameter("text_tex", text)
	shorts.set_shader_parameter("has_text", true)
	shorts.set_shader_parameter("text_color", k.get("shorts_text", k["primary"]))
	mesh("Kit_shorts").set_surface_override_material(0, shorts)
	mesh("Kit_socks").set_surface_override_material(0, _kit_mat(2, k.get("socks", k["primary"]), k.get("trim", Color.WHITE), Color.WHITE, 0))
	mesh("Kit_boots").set_surface_override_material(0, _kit_mat(3, k.get("boot", Color(0.05, 0.05, 0.06)), k.get("boot_accent", Color(0.9, 0.9, 0.95)), Color(0.85, 0.85, 0.88), 0))
	mesh("Kit_gloves").set_surface_override_material(0, _kit_mat(4, k.get("glove", Color(0.95, 0.95, 0.3)), k.get("glove_palm", Color(0.1, 0.1, 0.1)), Color.WHITE, 0))


func _kit_mat(piece: int, a: Color, b: Color, trim: Color, pattern: int) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = _kit_shader
	m.set_shader_parameter("piece", piece)
	m.set_shader_parameter("c_primary", a)
	m.set_shader_parameter("c_secondary", b)
	m.set_shader_parameter("c_trim", trim)
	m.set_shader_parameter("pattern", pattern)
	_kit_mats[piece] = m
	return m


## Name (top quarter) + number (bottom three quarters), white on transparent.
func _make_text_texture(player_name: String, number: int) -> Texture2D:
	if _text_vp != null:
		_text_vp.queue_free()
	_text_vp = SubViewport.new()
	_text_vp.size = Vector2i(512, 512)
	_text_vp.transparent_bg = true
	_text_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	_text_vp.disable_3d = true
	var font := SystemFont.new()
	font.font_names = PackedStringArray(["Bahnschrift", "Arial Narrow", "Arial"])
	font.font_weight = 700
	var nm := Label.new()
	nm.text = player_name.get_slice(" ", player_name.get_slice_count(" ") - 1).to_upper()
	nm.add_theme_font_override("font", font)
	nm.add_theme_font_size_override("font_size", 92 if nm.text.length() <= 9 else 70)
	nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	nm.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	nm.position = Vector2(0, 0)
	nm.size = Vector2(512, 128)
	_text_vp.add_child(nm)
	var num := Label.new()
	num.text = str(number)
	num.add_theme_font_override("font", font)
	num.add_theme_font_size_override("font_size", 400)
	num.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	num.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	num.position = Vector2(0, 120)
	num.size = Vector2(512, 392)
	_text_vp.add_child(num)
	add_child(_text_vp)
	return _text_vp.get_texture()


## Lower detail for gameplay distance (cheaper shading; geometry LODs are automatic).
func set_detail(close: bool) -> void:
	var d := 1.0 if close else 0.0
	if _skin_mat != null:
		_skin_mat.set_shader_parameter("detail", d)
	for m: ShaderMaterial in _kit_mats.values():
		m.set_shader_parameter("detail", d)
	if not close:
		for n in ["Teeth", "Tongue", "Eyelashes"]:
			_meshes[n].visible = false
	else:
		for n in ["Teeth", "Tongue", "Eyelashes"]:
			_meshes[n].visible = true


func set_expression(weights: Dictionary) -> void:
	for m: MeshInstance3D in _meshes.values():
		if not m.visible:
			continue
		var am := m.mesh as ArrayMesh
		for k: String in weights:
			var i: int = am.find_blend_shape_by_name(k)
			if i >= 0:
				m.set_blend_shape_value(i, weights[k])
