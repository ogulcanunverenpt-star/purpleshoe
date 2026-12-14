class_name PlayerRender
extends SubViewportContainer
## Studio render of a database footballer in his kit (real-time 3D in a
## transparent SubViewport, idle animation, key / fill / rim lighting).
## Used by the match preview and the main menu. Falls back to nothing when the
## detailed character models are switched off in settings.

var record: PlayerRecord
var team: TeamData
var kit_kind := "home"
var yaw_deg := -18.0
var anim_name := "fb_idle"
var _vp: SubViewport
var _avatar: FootballerAvatar
var _pivot: Node3D


static func make(r: PlayerRecord, td: TeamData, kind := "home", sz := Vector2(420, 620), yaw := -18.0) -> PlayerRender:
	var pr := PlayerRender.new()
	pr.record = r
	pr.team = td
	pr.kit_kind = kind
	pr.yaw_deg = yaw
	pr.custom_minimum_size = sz
	pr.stretch = true
	pr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return pr


func _ready() -> void:
	_vp = SubViewport.new()
	_vp.transparent_bg = true
	_vp.own_world_3d = true
	_vp.msaa_3d = Viewport.MSAA_4X
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_vp)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_CLEAR_COLOR
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.5, 0.52, 0.58)
	e.ambient_light_energy = 0.5
	e.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.environment = e
	_vp.add_child(env)
	_light(Vector3(-30, 35, 0), 2.3, Color(1.0, 0.96, 0.9), true)
	_light(Vector3(-10, -60, 0), 0.6, Color(0.75, 0.85, 1.0), false)
	_light(Vector3(-15, 165, 0), 2.4, Color(0.8, 1.0, 0.55), false)   # lime rim
	_pivot = Node3D.new()
	_vp.add_child(_pivot)
	var cam := Camera3D.new()
	cam.fov = 30.0
	cam.position = Vector3(0, 1.08, 4.3)
	cam.look_at_from_position(cam.position, Vector3(0, 0.98, 0), Vector3.UP)
	_vp.add_child(cam)
	cam.current = true
	set_record(record, team, kit_kind)


func _light(rot_deg: Vector3, energy: float, c: Color, shadow: bool) -> void:
	var l := DirectionalLight3D.new()
	l.rotation_degrees = rot_deg
	l.light_energy = energy
	l.light_color = c
	l.shadow_enabled = shadow
	_vp.add_child(l)


func set_record(r: PlayerRecord, td: TeamData, kind := "home") -> void:
	record = r
	team = td
	kit_kind = kind
	if _pivot == null or r == null or td == null:
		return
	if _avatar != null:
		_avatar.queue_free()
		_avatar = null
	var db := FootballDB.shared()
	_avatar = FootballerAvatar.new()
	_pivot.add_child(_avatar)
	_avatar.rotation_degrees.y = yaw_deg
	var bmi := r.weight_kg / pow(r.height_cm / 100.0, 2.0)
	var look := CharacterLook.from_appearance(db.appearances.get(r.id, td.appearances.get(r.id, {})), r.is_keeper(), r.height_scale(), bmi)
	_avatar.apply_look(look)
	var k := td.kit("keeper" if r.is_keeper() else kind)
	k["name"] = r.display_name()
	k["number"] = r.shirt_number
	_avatar.apply_kit(k)
	_avatar.set_detail(true)
	for a in [anim_name, "ual1_Idle"]:
		if _avatar.anim.has_animation(a):
			_avatar.anim.get_animation(a).loop_mode = Animation.LOOP_LINEAR
			_avatar.anim.play(a)
			_avatar.anim.seek(randf() * 1.5, true)
			break
