extends Node3D
## Player inspection screen: studio-lit turntable for every generated
## footballer. Drag (or right stick / A-D) to rotate, wheel / W-S to zoom,
## pick club, player, kit (home / away / keeper) and preview animations.

const VIEWS := {"body": [Vector3(0, 1.0, 0), 3.4], "face": [Vector3(0, 1.62, 0), 0.75], "back": [Vector3(0, 1.25, 0), 1.9],
	"boots": [Vector3(0, 0.15, 0), 1.0], "hand": [Vector3(0, 1.0, 0), 0.55]}

var avatar: FootballerAvatar
var team: TeamData
var club := 0
var player := 0
var kit_kind := "home"
var yaw := 0.0
var pitch := 0.08
var dist := 3.4
var focus := Vector3(0, 1.0, 0)
var _cam: Camera3D
var _info: Label
var _title: Label
var _anim_list: OptionButton
var _dragging := false
var _anims: PackedStringArray = []
var _view := "body"
var _target := Vector3(0, 1.0, 0)


func _ready() -> void:
	_build_studio()
	_build_ui()
	var a: Dictionary = DebugCapture.args
	club = int(a.get("inspect-club", 0))
	player = int(a.get("inspect-player", 0))
	if SceneRouter.inspect_club >= 0:
		club = SceneRouter.inspect_club
		player = maxi(SceneRouter.inspect_player, 0)
	kit_kind = str(a.get("inspect-kit", "home"))
	_load_player()
	var view := str(a.get("inspect-view", "body"))
	_set_view(view)
	if a.has("inspect-yaw"):
		yaw = deg_to_rad(float(a["inspect-yaw"]))
	if a.has("inspect-anim"):
		_play(str(a["inspect-anim"]))


func _build_studio() -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.05, 0.06, 0.09)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.45, 0.48, 0.55)
	e.ambient_light_energy = 0.45
	e.tonemap_mode = Environment.TONE_MAPPER_AGX
	e.ssao_enabled = true
	e.ssao_radius = 0.6
	e.glow_enabled = true
	e.glow_intensity = 0.25
	env.environment = e
	add_child(env)
	var key := DirectionalLight3D.new()
	key.rotation = Vector3(deg_to_rad(-32), deg_to_rad(38), 0)
	key.light_energy = 2.2
	key.light_color = Color(1.0, 0.96, 0.9)
	key.shadow_enabled = true
	key.directional_shadow_max_distance = 12.0
	add_child(key)
	var fill := DirectionalLight3D.new()
	fill.rotation = Vector3(deg_to_rad(-12), deg_to_rad(-60), 0)
	fill.light_energy = 0.7
	fill.light_color = Color(0.75, 0.85, 1.0)
	add_child(fill)
	var rim := DirectionalLight3D.new()
	rim.rotation = Vector3(deg_to_rad(-20), deg_to_rad(170), 0)
	rim.light_energy = 1.6
	add_child(rim)
	var floor_mi := MeshInstance3D.new()
	var disc := CylinderMesh.new()
	disc.top_radius = 1.6
	disc.bottom_radius = 1.6
	disc.height = 0.04
	floor_mi.mesh = disc
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color(0.11, 0.13, 0.17)
	fm.roughness = 0.35
	floor_mi.material_override = fm
	floor_mi.position.y = -0.02
	add_child(floor_mi)
	_cam = Camera3D.new()
	_cam.fov = 32.0
	_cam.near = 0.02
	add_child(_cam)


func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = UITheme.get_theme()
	layer.add_child(root)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UITheme.box(Color(0.04, 0.06, 0.12, 0.86), 14, 1, Color(1, 1, 1, 0.08)))
	panel.position = Vector2(36, 36)
	root.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	panel.add_child(v)
	_title = UITheme.label("PLAYER VIEWER", 30, UITheme.TEXT, 900)
	_title.add_theme_font_override("font", UITheme.display_font())
	v.add_child(_title)
	_info = UITheme.label("", 17, UITheme.TEXT_DIM)
	_info.custom_minimum_size = Vector2(430, 0)
	_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_info)
	var row := func(buttons: Array) -> void:
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 6)
		for b: Array in buttons:
			var btn := Button.new()
			btn.text = b[0]
			btn.custom_minimum_size = Vector2(0, 40)
			btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			btn.pressed.connect(b[1])
			h.add_child(btn)
		v.add_child(h)
	row.call([["◀ CLUB", func() -> void: _cycle_club(-1)], ["CLUB ▶", func() -> void: _cycle_club(1)]])
	row.call([["◀ PLAYER", func() -> void: _cycle_player(-1)], ["PLAYER ▶", func() -> void: _cycle_player(1)]])
	row.call([["HOME", func() -> void: _set_kit("home")], ["AWAY", func() -> void: _set_kit("away")], ["KEEPER", func() -> void: _set_kit("keeper")]])
	row.call([["BODY", func() -> void: _set_view("body")], ["FACE", func() -> void: _set_view("face")], ["BACK", func() -> void: _set_view("back")], ["BOOTS", func() -> void: _set_view("boots")]])
	_anim_list = OptionButton.new()
	_anim_list.custom_minimum_size = Vector2(0, 40)
	_anim_list.item_selected.connect(func(i: int) -> void: _play(_anim_list.get_item_text(i)))
	v.add_child(_anim_list)
	var back := Button.new()
	back.text = "BACK TO MENU"
	back.custom_minimum_size = Vector2(0, 44)
	back.pressed.connect(func() -> void: SceneRouter.goto_menu())
	v.add_child(back)
	v.add_child(UITheme.label("Drag / A-D rotate · wheel / W-S zoom · Esc back", 15, UITheme.TEXT_DIM))


func _load_player() -> void:
	var db := FootballDB.shared()
	team = ClubLibrary.make(club)
	var ids := db.squad_ids(team.team_id)
	player = posmod(player, ids.size())
	var r := db.player(str(ids[player]))
	if avatar != null:
		avatar.queue_free()
	avatar = FootballerAvatar.new()
	add_child(avatar)
	var nm := r.display_name()
	var gk := r.is_keeper()
	var look := CharacterLook.from_appearance(db.appearances.get(r.id, {}), gk, r.height_scale(), r.weight_kg / pow(r.height_cm / 100.0, 2.0))
	if DebugCapture.args.has("inspect-beard"):
		look.beard_style = clampi(int(str(DebugCapture.args["inspect-beard"])), 0, CharacterLook.BEARD_NAMES.size() - 1)
		look.beard_density = 0.85
	if DebugCapture.args.has("inspect-hair"):
		look.hair = str(DebugCapture.args["inspect-hair"]).replace("none", "")
	avatar.apply_look(look)
	var k := team.kit("keeper" if (gk and kit_kind != "away") or kit_kind == "keeper" else kit_kind)
	k["name"] = nm
	k["number"] = r.shirt_number
	avatar.apply_kit(k)
	avatar.set_detail(true)
	_title.text = "%s  #%d" % [nm.to_upper(), r.shirt_number]
	var nat: Dictionary = db.nations.get(r.nationality, {})
	_info.text = "%s · %s kit · squad %d/%d\n%s · %s · age %d · %d cm · %d kg · %s foot · overall %d (internal rating)\n%s\nFace features: %s" % [
		team.team_name, kit_kind.capitalize(), player + 1, ids.size(), "/".join(r.positions), nat.get("name", r.nationality),
		r.age(db.reference_date()), r.height_cm, r.weight_kg, r.preferred_foot, r.overall,
		look.describe(), ", ".join(PackedStringArray(look.face.keys())).replace("_", " ")]
	_anim_list.clear()
	_anims = avatar.anim.get_animation_list()
	_anim_list.add_item("(rest pose)")
	for an in _anims:
		_anim_list.add_item(an)
	var idle := _first_anim(["fb_idle", "ual1_Idle"])
	if idle != "":
		_play(idle)


func _first_anim(names: Array) -> String:
	for n: String in names:
		if avatar.anim.has_animation(n):
			return n
	return ""


func _play(name: String) -> void:
	if avatar.anim.has_animation(name):
		var a := avatar.anim.get_animation(name)
		a.loop_mode = Animation.LOOP_LINEAR
		avatar.anim.play(name)
		if DebugCapture.args.has("inspect-time"):
			avatar.anim.seek(float(DebugCapture.args["inspect-time"]), true)
			avatar.anim.pause()
	else:
		avatar.anim.stop()
		avatar.skeleton.reset_bone_poses()


func _cycle_club(d: int) -> void:
	club = posmod(club + d, ClubLibrary.count())
	_load_player()


func _cycle_player(d: int) -> void:
	player += d
	_load_player()


func _set_kit(k: String) -> void:
	kit_kind = k
	_load_player()


func _set_view(v: String) -> void:
	var cfg: Array = VIEWS.get(v, VIEWS["body"])
	_view = v
	focus = cfg[0]
	dist = cfg[1]
	if v == "back":
		yaw = PI


func _process(dt: float) -> void:
	if DebugCapture.args.has("inspect-pose") and avatar != null:
		# debug: "Bone:x:0.8,Bone2:z:-0.5" rotations (radians) on top of the rest pose
		for item in str(DebugCapture.args["inspect-pose"]).split(","):
			var f := item.split(":")
			var bi := avatar.skeleton.find_bone(f[0])
			if bi >= 0 and f.size() == 3:
				var ax := {"x": Vector3.RIGHT, "y": Vector3.UP, "z": Vector3.BACK}[f[1]] as Vector3
				avatar.skeleton.set_bone_pose_rotation(bi, avatar.skeleton.get_bone_rest(bi).basis.get_rotation_quaternion() * Quaternion(ax, float(f[2])))
	var turn := Input.get_axis("move_left", "move_right") + Input.get_joy_axis(0, JOY_AXIS_RIGHT_X)
	yaw += turn * dt * 1.8
	dist = clampf(dist + Input.get_axis("move_up", "move_down") * dt * 2.0, 0.45, 6.0)
	var h := focus.y * (avatar.look.height_scale if avatar != null and avatar.look != null else 1.0)
	var want := Vector3(focus.x, h, focus.z)
	# the face view follows the head bone, so leaning poses stay framed
	if _view == "face" and avatar != null and avatar.skeleton != null:
		var bi := avatar.skeleton.find_bone("Head")
		if bi >= 0:
			want = avatar.skeleton.global_transform * avatar.skeleton.get_bone_global_pose(bi) * Vector3(0, 0.0, 0.03)
	elif _view == "hand" and avatar != null and avatar.skeleton != null:
		var hi := avatar.skeleton.find_bone("LeftHand")
		if hi >= 0:
			want = avatar.skeleton.global_transform * avatar.skeleton.get_bone_global_pose(hi) * Vector3(0, 0.08, 0)
	_target = want if _target.distance_to(want) > 1.0 else _target.lerp(want, minf(1.0, dt * 8.0))
	var target := _target
	var off := Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) * dist
	if _view == "face" and avatar != null and avatar.skeleton != null:
		# orbit around the direction the face is pointing (idle poses look down)
		var bi := avatar.skeleton.find_bone("Head")
		var fwd := (avatar.skeleton.global_transform.basis * avatar.skeleton.get_bone_global_pose(bi).basis * Vector3(0, 0, 1)).normalized()
		var fy := atan2(fwd.x, fwd.z)
		var fp := clampf(asin(clampf(fwd.y, -1.0, 1.0)), -0.6, 0.6)
		off = Vector3(sin(yaw + fy) * cos(pitch + fp), sin(pitch + fp), cos(yaw + fy) * cos(pitch + fp)) * dist
	_cam.position = target + off
	_cam.look_at(target, Vector3.UP)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_dragging = mb.pressed
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			dist = maxf(0.45, dist * 0.9)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			dist = minf(6.0, dist * 1.1)
	elif event is InputEventMouseMotion and _dragging:
		var mm := event as InputEventMouseMotion
		yaw -= mm.relative.x * 0.008
		pitch = clampf(pitch + mm.relative.y * 0.004, -0.4, 0.8)
		focus.y = clampf(focus.y, 0.1, 1.9)
	elif event.is_action_pressed("pause"):
		SceneRouter.goto_menu()
