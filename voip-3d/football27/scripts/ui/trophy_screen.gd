class_name TrophyScreen
extends Control
## Trophy presentation: a procedurally modelled gold cup (lathe profile,
## metallic PBR) turning on a plinth under spotlights in a 3D viewport, the
## champion's crest and name, confetti in the club colours, and the golden
## boot / your result. Original artwork; no external models.

signal closed

var competition := ""
var champion_name := ""
var champion_crest := {}
var colors: Array = [UITheme.ACCENT, Color.WHITE]
var lines: Array = []          # extra lines (golden boot, your finish)
var user_won := false
var _cup: Node3D
var _t := 0.0
var _confetti: CPUParticles2D
var _btn: Button


## Cup profile (radius, height) from the foot to the rim, metres.
const PROFILE := [
	Vector2(0.0, 0.0), Vector2(0.26, 0.0), Vector2(0.27, 0.05), Vector2(0.2, 0.08), Vector2(0.12, 0.14),
	Vector2(0.075, 0.24), Vector2(0.06, 0.38), Vector2(0.09, 0.44), Vector2(0.07, 0.5), Vector2(0.12, 0.56),
	Vector2(0.22, 0.66), Vector2(0.29, 0.8), Vector2(0.31, 0.95), Vector2(0.3, 1.05), Vector2(0.33, 1.1),
	Vector2(0.3, 1.1), Vector2(0.27, 1.04), Vector2(0.0, 0.62),
]


static func lathe(profile: Array, segments := 48) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in profile.size() - 1:
		var a: Vector2 = profile[i]
		var b: Vector2 = profile[i + 1]
		for s in segments:
			var t0 := TAU * s / segments
			var t1 := TAU * (s + 1) / segments
			var p00 := Vector3(cos(t0) * a.x, a.y, sin(t0) * a.x)
			var p01 := Vector3(cos(t1) * a.x, a.y, sin(t1) * a.x)
			var p10 := Vector3(cos(t0) * b.x, b.y, sin(t0) * b.x)
			var p11 := Vector3(cos(t1) * b.x, b.y, sin(t1) * b.x)
			st.add_vertex(p00)
			st.add_vertex(p10)
			st.add_vertex(p11)
			st.add_vertex(p00)
			st.add_vertex(p11)
			st.add_vertex(p01)
	st.generate_normals()
	return st.commit()


## Handle: a torus segment swept beside the bowl.
static func handle(side: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var ring := 14
	var tube := 10
	var centre := Vector3(side * 0.31, 0.86, 0)
	for i in ring:
		var a0 := lerpf(-PI * 0.55, PI * 0.55, float(i) / ring)
		var a1 := lerpf(-PI * 0.55, PI * 0.55, float(i + 1) / ring)
		for j in tube:
			var b0 := TAU * j / tube
			var b1 := TAU * (j + 1) / tube
			var q := [[a0, b0], [a1, b0], [a1, b1], [a0, b0], [a1, b1], [a0, b1]]
			for k in q:
				var a: float = k[0]
				var b: float = k[1]
				var dir := Vector3(side * cos(a), sin(a), 0)
				var p := centre + dir * 0.13 + (dir * cos(b) + Vector3(0, 0, sin(b))) * 0.025
				st.add_vertex(p)
	st.generate_normals()
	return st.commit()


func _ready() -> void:
	theme = UITheme.get_theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var bg := ColorRect.new()
	bg.color = UITheme.BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	# --- 3D trophy
	var svc := SubViewportContainer.new()
	svc.stretch = true
	svc.set_anchors_preset(Control.PRESET_FULL_RECT)
	svc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(svc)
	var vp := SubViewport.new()
	vp.own_world_3d = true
	vp.transparent_bg = true
	vp.msaa_3d = Viewport.MSAA_4X
	svc.add_child(vp)
	var world := Node3D.new()
	vp.add_child(world)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0, 0, 0, 0)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.35, 0.38, 0.45)
	e.ambient_light_energy = 0.6
	e.reflected_light_source = Environment.REFLECTION_SOURCE_BG
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	e.glow_enabled = true
	e.glow_intensity = 0.5
	env.environment = e
	world.add_child(env)
	var gold := StandardMaterial3D.new()
	gold.albedo_color = Color(1.0, 0.78, 0.34)
	gold.metallic = 1.0
	gold.roughness = 0.22
	gold.clearcoat_enabled = true
	gold.clearcoat = 0.4
	_cup = Node3D.new()
	world.add_child(_cup)
	for m in [lathe(PROFILE), handle(1.0), handle(-1.0)]:
		var mi := MeshInstance3D.new()
		mi.mesh = m
		mi.material_override = gold
		_cup.add_child(mi)
	var plinth := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.42
	cyl.bottom_radius = 0.48
	cyl.height = 0.3
	plinth.mesh = cyl
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.06, 0.07, 0.08)
	dark.metallic = 0.3
	dark.roughness = 0.4
	plinth.material_override = dark
	plinth.position = Vector3(0, -0.15, 0)
	world.add_child(plinth)
	var band := MeshInstance3D.new()
	var bm := CylinderMesh.new()
	bm.top_radius = 0.425
	bm.bottom_radius = 0.43
	bm.height = 0.04
	band.mesh = bm
	var bmat := StandardMaterial3D.new()
	bmat.albedo_color = colors[0] if colors.size() > 0 else UITheme.ACCENT
	bmat.emission_enabled = true
	bmat.emission = bmat.albedo_color
	bmat.emission_energy_multiplier = 0.6
	band.material_override = bmat
	band.position = Vector3(0, -0.06, 0)
	world.add_child(band)
	for spec in [[Vector3(2.0, 3.0, 2.0), 3.5, Color(1, 0.95, 0.85)], [Vector3(-2.4, 2.0, 1.2), 2.2, Color(0.75, 0.85, 1.0)], [Vector3(0, 1.5, -2.5), 2.5, Color(1, 1, 1)]]:
		var l := OmniLight3D.new()
		l.position = spec[0]
		l.light_energy = spec[1]
		l.light_color = spec[2]
		l.omni_range = 8.0
		world.add_child(l)
	var cam := Camera3D.new()
	cam.position = Vector3(0, 0.75, 2.6)
	cam.fov = 34.0
	world.add_child(cam)
	cam.look_at(Vector3(0, 0.5, 0), Vector3.UP)
	cam.position.x = 0.9   # trophy sits right of centre, text on the left
	# --- confetti
	_confetti = CPUParticles2D.new()
	_confetti.amount = 220
	_confetti.lifetime = 5.0
	_confetti.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	_confetti.emission_rect_extents = Vector2(1000, 10)
	_confetti.position = Vector2(960, -30)
	_confetti.direction = Vector2(0, 1)
	_confetti.spread = 25.0
	_confetti.gravity = Vector2(0, 160)
	_confetti.initial_velocity_min = 60.0
	_confetti.initial_velocity_max = 220.0
	_confetti.angular_velocity_min = -300.0
	_confetti.angular_velocity_max = 300.0
	_confetti.scale_amount_min = 4.0
	_confetti.scale_amount_max = 9.0
	var grad := Gradient.new()
	var c0: Color = colors[0] if colors.size() > 0 else UITheme.ACCENT
	var c1: Color = colors[1] if colors.size() > 1 else Color.WHITE
	grad.set_color(0, c0)
	grad.set_color(1, c1)
	_confetti.color_initial_ramp = grad
	_confetti.emitting = not UITheme.reduce_motion
	add_child(_confetti)
	# --- text
	var v := VBoxContainer.new()
	v.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	v.offset_left = 110
	v.offset_right = 900
	v.offset_top = 150
	v.offset_bottom = -110
	v.add_theme_constant_override("separation", 14)
	add_child(v)
	v.add_child(UITheme.caption(competition, 20, UITheme.ACCENT))
	v.add_child(UITheme.display("CHAMPIONS", 96, UITheme.TEXT, 800))
	v.add_child(UITheme.accent_bar(120, 5))
	var crest_row := HBoxContainer.new()
	crest_row.add_theme_constant_override("separation", 22)
	v.add_child(crest_row)
	crest_row.add_child(TeamCrest.make(champion_crest, 130))
	var nm := UITheme.display(champion_name.to_upper(), 56, UITheme.ACCENT if user_won else UITheme.TEXT, 800)
	nm.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	nm.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	nm.custom_minimum_size = Vector2(600, 0)
	crest_row.add_child(nm)
	for l in lines:
		var ll := UITheme.label(str(l), 24, UITheme.TEXT_DIM, 600)
		ll.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(ll)
	var sp := Control.new()
	sp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(sp)
	_btn = UITheme.button("CONTINUE", func() -> void: closed.emit(), 320, true)
	v.add_child(_btn)
	UITheme.reveal(v, Vector2(-40, 0), 0.5)
	AudioBank.play("cheer", -4.0)
	if DebugCapture.bot and DebugCapture.args.has("flow-test"):
		get_tree().create_timer(2.5).timeout.connect(func() -> void:
			DebugCapture.snap("trophy")
			get_tree().create_timer(0.5).timeout.connect(func() -> void: closed.emit()))


func focus_first() -> void:
	_btn.grab_focus()


func back() -> void:
	closed.emit()


func _process(dt: float) -> void:
	_t += dt
	if _cup != null:
		_cup.rotation.y = _t * 0.6
		_cup.position.y = 0.02 + sin(_t * 1.3) * 0.015
