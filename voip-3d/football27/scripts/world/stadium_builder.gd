class_name StadiumBuilder
extends Node3D
## Builds a whole stadium from a `StadiumStyle` + `Atmosphere` preset:
## sky and lighting, pitch, goals, LED boards, swept stand tiers with
## instanced seats and spectators, roofs, facade, floodlights, giant screens,
## tunnel + dugouts, supporters' flags and banners, surroundings and weather.
## Presentation only: the simulation never reads any of this.
##
## configure({stadium, time, weather, home_color, away_color, home_name,
## away_name}) before adding to the tree.

const CHUNK_LEN := 24.0          # metres of stand per instancing chunk
const AISLE := 14.0
const SEAT_W := 0.5

var style_id := "english"
var time_of_day := "day"
var weather := "clear"
var home_color := Color(0.82, 0.1, 0.16)
var away_color := Color(0.12, 0.36, 0.86)
var home_name := "MERIDIAN"
var away_name := "HARBOURSIDE"

var style: StadiumStyle
var atmo: Dictionary
## Scales the sun and ambient light on the pitch; 1.0 keeps the default look.
@export_range(0.2, 1.5) var light_scale := 1.0
var environment: Environment
var sun: DirectionalLight3D
var sky_mat: ShaderMaterial
var screens: StadiumScreens
var crowd_mat: ShaderMaterial
var stand_mat: ShaderMaterial
var pitch_mat: ShaderMaterial
var spectators := 0
var seats := 0
var rng := RandomNumberGenerator.new()

var _light_mats: Array[ShaderMaterial] = []
var _lamp_mat: StandardMaterial3D
var _glare_mat: ShaderMaterial
var _spots: Array[SpotLight3D] = []
var _crowd_nodes: Array[Node3D] = []
var _seat_nodes: Array[Node3D] = []
var _rain: GPUParticles3D
var _cheer := [0.0, 0.0]
var _cheer_hold := [0.0, 0.0]
var _ooh := 0.0
var _applause := 0.0
var _wave_t := 0.0
var _wave_angle := 0.0
var _wave_cool := 40.0
var _quality := 2


func configure(cfg: Dictionary) -> StadiumBuilder:
	style_id = str(cfg.get("stadium", style_id))
	time_of_day = str(cfg.get("time", time_of_day))
	weather = str(cfg.get("weather", weather))
	home_color = cfg.get("home_color", home_color)
	away_color = cfg.get("away_color", away_color)
	home_name = str(cfg.get("home_name", home_name))
	away_name = str(cfg.get("away_name", away_name))
	return self


func _ready() -> void:
	build()


## Builds everything (idempotent; _ready calls it, tests may call it directly).
func build() -> void:
	if style != null:
		return
	rng.seed = hash(style_id)
	style = StadiumStyle.preset(style_id)
	atmo = Atmosphere.params(time_of_day, weather)
	var gs := get_node_or_null("/root/GameSettings")
	_quality = 2 if gs == null else int(gs.quality)
	screens = StadiumScreens.new()
	screens.name = "Screens"
	add_child(screens)
	_make_materials()
	_build_environment()
	_build_ground()
	for side in [-1, 1]:
		_build_goal(side)
	if style.boards:
		_build_boards()
	else:
		_build_railing()
	_build_corner_flags()
	_build_stands()
	_build_roofs()
	_build_facade()
	if style.arch:
		_build_arch()
	_build_floodlights()
	if style.screens:
		_build_big_screens()
	_build_tunnel_and_benches()
	Surroundings.build(self, style, rng)
	_build_rain()
	_apply_atmosphere()
	screens.setup(style.name, home_name.left(3).to_upper(), away_name.left(3).to_upper(), home_color, away_color)
	if gs != null:
		gs.changed.connect(_apply_quality)
	_apply_quality()


# ------------------------------------------------------------------ public API
## Legacy crowd excitement (0..1) used by training: both ends cheer.
func excite(amount: float) -> void:
	crowd_event("goal" if amount > 0.7 else "chance", -1)


## Crowd reaction to a match event. kind: goal | chance | save | foul |
## kickoff | applause; team = team the event favours (-1 neutral).
func crowd_event(kind: String, team: int) -> void:
	match kind:
		"goal":
			if team < 0:
				_cheer = [1.0, 1.0]
				_cheer_hold = [5.0, 5.0]
			else:
				_cheer[team] = 1.0
				_cheer_hold[team] = 7.0
				_ooh = 0.0
			screens.message("GOAL!", 6.0, Color(0.78, 1.0, 0.24))
			_wave_t = 0.0
		"chance", "save":
			_ooh = 1.0
		"kickoff", "applause":
			_applause = 1.0
		"foul":
			_ooh = maxf(_ooh, 0.4)


## Materials with a `lights_on` uniform follow the floodlights / night.
func register_light_material(m: ShaderMaterial) -> void:
	_light_mats.append(m)


func set_scoreboard(hs: int, as_: int, clock: String, phase: String) -> void:
	screens.set_score(hs, as_, clock, phase)


func screen_message(text: String, seconds := 4.0) -> void:
	screens.message(text, seconds, Color(1, 1, 1))


## Outer size used by cameras / intro (half extents of the outer facade ring).
func outer_half() -> Vector2:
	var d := style.outer_depth()
	return style.ring_half() + Vector2(d, d)


func roof_top() -> float:
	return style.roof_height(0) + 2.0


func _process(dt: float) -> void:
	for t in 2:
		_cheer_hold[t] = maxf(0.0, float(_cheer_hold[t]) - dt)
		if float(_cheer_hold[t]) <= 0.0:
			_cheer[t] = move_toward(float(_cheer[t]), 0.0, dt * 0.35)
	_ooh = move_toward(_ooh, 0.0, dt * 0.8)
	_applause = move_toward(_applause, 0.0, dt * 0.25)
	var calm := float(_cheer[0]) + float(_cheer[1]) + _ooh < 0.05
	_wave_cool -= dt
	if calm and _wave_t <= 0.0 and _wave_cool <= 0.0 and style.occupancy > 0.5:
		if rng.randf() < dt / 45.0:
			_wave_t = 28.0
			_wave_angle = rng.randf() * TAU
			_wave_cool = 150.0
	var wave_amp := 0.0
	if _wave_t > 0.0:
		_wave_t -= dt
		_wave_angle = wrapf(_wave_angle + dt * 0.5, -PI, PI)
		wave_amp = clampf(minf(28.0 - _wave_t, _wave_t) / 3.0, 0.0, 1.0)
	crowd_mat.set_shader_parameter("cheer_home", _cheer[0])
	crowd_mat.set_shader_parameter("cheer_away", _cheer[1])
	crowd_mat.set_shader_parameter("ooh", _ooh)
	crowd_mat.set_shader_parameter("applause", _applause)
	crowd_mat.set_shader_parameter("wave_angle", _wave_angle)
	crowd_mat.set_shader_parameter("wave_amp", wave_amp)
	stand_mat.set_shader_parameter("excitement", maxf(float(_cheer[0]), float(_cheer[1])))
	if _rain != null:
		var cam := get_viewport().get_camera_3d()
		if cam != null:
			var fwd := -cam.global_transform.basis.z
			_rain.global_position = cam.global_position + Vector3(fwd.x, 0.0, fwd.z) * 14.0 + Vector3(0, 10, 0)


# ------------------------------------------------------------------ materials
func _make_materials() -> void:
	var ads := screens.ad_texture()
	stand_mat = ShaderMaterial.new()
	stand_mat.shader = load("res://football27/shaders/stand.gdshader")
	stand_mat.set_shader_parameter("seat_a", style.seat_colors[0])
	stand_mat.set_shader_parameter("seat_b", style.seat_colors[1] if style.seat_colors.size() > 1 else style.seat_colors[0])
	stand_mat.set_shader_parameter("seat_pattern", style.seat_pattern)
	stand_mat.set_shader_parameter("concrete", style.concrete)
	stand_mat.set_shader_parameter("fascia_color", Color(0.3, 0.06, 0.06) if style.facade == "brick" else Color(0.07, 0.08, 0.1))
	stand_mat.set_shader_parameter("ribbon_led", style.ribbon_led)
	stand_mat.set_shader_parameter("ad_atlas", ads)
	stand_mat.set_shader_parameter("ad_count", float(StadiumScreens.ADS.size()))
	stand_mat.set_shader_parameter("ad_aspect", float(StadiumScreens.AD_W) / StadiumScreens.AD_H)
	stand_mat.set_shader_parameter("occupancy", style.occupancy)
	stand_mat.set_shader_parameter("home_color", home_color)
	stand_mat.set_shader_parameter("away_color", away_color)
	stand_mat.set_shader_parameter("aisle_spacing", AISLE)
	_light_mats.append(stand_mat)
	crowd_mat = ShaderMaterial.new()
	crowd_mat.shader = load("res://football27/shaders/crowd_card.gdshader")
	crowd_mat.set_shader_parameter("home_color", home_color)
	crowd_mat.set_shader_parameter("away_color", away_color)
	_lamp_mat = StandardMaterial3D.new()
	_lamp_mat.albedo_color = Color(0.92, 0.92, 0.9)
	_lamp_mat.emission_enabled = true
	_lamp_mat.emission = Color(1.0, 0.97, 0.9)
	_glare_mat = ShaderMaterial.new()
	_glare_mat.shader = load("res://football27/shaders/glare.gdshader")


func _shader_mat(path: String, params := {}) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load(path)
	for k in params:
		m.set_shader_parameter(k, params[k])
	return m


# ------------------------------------------------------------------ lighting
func _build_environment() -> void:
	var we := WorldEnvironment.new()
	environment = Environment.new()
	var sky := Sky.new()
	sky_mat = _shader_mat("res://football27/shaders/sky.gdshader")
	sky.sky_material = sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_128
	sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	environment.tonemap_mode = Environment.TONE_MAPPER_ACES
	environment.tonemap_white = 6.0
	environment.glow_enabled = true
	environment.glow_intensity = 0.4
	environment.glow_bloom = 0.05
	environment.glow_hdr_threshold = 1.1
	environment.ssao_enabled = true
	environment.ssao_radius = 1.2
	environment.ssao_intensity = 1.6
	environment.adjustment_enabled = true
	environment.adjustment_saturation = 1.06
	environment.adjustment_contrast = 1.04
	we.environment = environment
	add_child(we)
	sun = DirectionalLight3D.new()
	sun.name = "Sun"
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 130.0
	sun.shadow_bias = 0.03
	sun.shadow_normal_bias = 1.2
	add_child(sun)


func _apply_atmosphere() -> void:
	Atmosphere.apply(atmo, environment, sun, sky_mat)
	sun.light_energy *= light_scale
	environment.ambient_light_energy *= light_scale
	var lights := float(atmo["floodlights"])
	for m in _light_mats:
		m.set_shader_parameter("lights_on", lights)
	_lamp_mat.emission_energy_multiplier = lerpf(0.2, 9.0, lights)
	_glare_mat.set_shader_parameter("intensity", lights * (0.8 if atmo["time"] == "night" else 0.45))
	_glare_mat.set_shader_parameter("fog_boost", 1.0 if atmo["weather"] in ["fog", "rain"] else 0.0)
	for s in _spots:
		s.visible = lights > 0.01
		s.light_energy = lights * (1.6 if atmo["time"] == "night" else 1.0)
		s.light_volumetric_fog_energy = 2.0
	pitch_mat.set_shader_parameter("wetness", atmo["wetness"])
	pitch_mat.set_shader_parameter("rain", atmo["rain"])
	crowd_mat.set_shader_parameter("rain", atmo["rain"])
	if _rain != null:
		_rain.emitting = float(atmo["rain"]) > 0.0
		_rain.visible = float(atmo["rain"]) > 0.0


func _apply_quality() -> void:
	var gs := get_node_or_null("/root/GameSettings")
	_quality = 2 if gs == null else int(gs.quality)
	var q := _quality
	sun.shadow_enabled = q >= 1
	sun.directional_shadow_max_distance = [60.0, 90.0, 110.0, 170.0][q]
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL if q == 0 else DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	environment.ssao_enabled = q >= 2
	environment.ssil_enabled = q >= 3
	environment.glow_enabled = q >= 1
	environment.sdfgi_enabled = false
	environment.ssr_enabled = false
	environment.ssr_max_steps = 48
	environment.volumetric_fog_enabled = q >= 2 and atmo["weather"] == "fog"
	environment.volumetric_fog_density = 0.005
	environment.volumetric_fog_albedo = atmo["fog_color"]
	var painted := q == 0
	stand_mat.set_shader_parameter("painted_crowd", 1.0 if painted else 0.0)
	for n in _crowd_nodes:
		n.visible = not painted
	for n in _seat_nodes:
		n.visible = q >= 2
	if _rain != null:
		_rain.amount = [1500, 3500, 6000, 9000][q]


# ------------------------------------------------------------------ helpers
func _mesh(mesh: Mesh, mat: Material, xf: Transform3D, shadows := true, parent: Node3D = null) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	if mat != null:
		mi.material_override = mat
	mi.transform = xf
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	(parent if parent != null else self).add_child(mi)
	return mi


static func _std(c: Color, rough := 0.8, metal := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	return m


static func _box(size: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = size
	return b


static func _cyl(r: float, h: float, segs := 16, r_top := -1.0) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = r if r_top < 0.0 else r_top
	c.bottom_radius = r
	c.height = h
	c.radial_segments = segs
	return c


## Basis whose +Z faces the pitch for an outward normal n (x, z).
static func _facing(n: Vector2) -> Basis:
	var z := Vector3(-n.x, 0.0, -n.y).normalized()
	var x := Vector3.UP.cross(z).normalized()
	return Basis(x, Vector3.UP, z)


static func _put_xf(buf: PackedFloat32Array, b: Basis, o: Vector3) -> void:
	buf.append_array([b.x.x, b.y.x, b.z.x, o.x, b.x.y, b.y.y, b.z.y, o.y, b.x.z, b.y.z, b.z.z, o.z])


func _multimesh(mesh: Mesh, buf: PackedFloat32Array, colors: bool, custom: bool, mat: Material, shadows := false) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = colors
	mm.use_custom_data = custom
	mm.mesh = mesh
	var stride := 12 + (4 if colors else 0) + (4 if custom else 0)
	mm.instance_count = buf.size() / stride
	if mm.instance_count > 0:
		mm.buffer = buf
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	if mat != null:
		mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)
	return mmi


# ------------------------------------------------------------------ pitch
func _build_ground() -> void:
	var pm := PlaneMesh.new()
	pm.size = Vector2(FieldDims.LENGTH + 2.0 * style.setback.x + 4.0, FieldDims.WIDTH + 2.0 * style.setback.y + 4.0)
	pitch_mat = _shader_mat("res://football27/shaders/pitch.gdshader", {"mow": style.mow, "tech_areas": true, "local_space": true})
	var g := _mesh(pm, pitch_mat, Transform3D.IDENTITY, false)
	g.name = "Pitch"


func _build_goal(side: int) -> void:
	var root := Node3D.new()
	root.name = "Goal%s" % ("R" if side > 0 else "L")
	add_child(root)
	var white := _std(Color(0.96, 0.96, 0.97), 0.35, 0.1)
	var grey := _std(Color(0.75, 0.76, 0.78), 0.4, 0.5)
	var r := FieldDims.POST_RADIUS
	var gh := FieldDims.GOAL_HEIGHT
	var gw := FieldDims.GOAL_WIDTH
	var gd := FieldDims.GOAL_DEPTH
	var top := gh + r
	for post in [-1, 1]:
		var base := FieldDims.post_base(side, post)
		_mesh(_cyl(r, top + r), white, Transform3D(Basis.IDENTITY, base + Vector3(0, (top + r) * 0.5, 0)), true, root)
		var back := Vector3(side * (FieldDims.HALF_LENGTH + gd), 0, base.z)
		_mesh(_cyl(0.025, gh), grey, Transform3D(Basis.IDENTITY, back + Vector3(0, gh * 0.5, 0)), true, root)
		var a := base + Vector3(0, top, 0)
		var b := back + Vector3(0, gh, 0)
		var dir := b - a
		_mesh(_cyl(0.025, dir.length()), grey, Transform3D(Basis(Quaternion(Vector3.UP, dir.normalized())), (a + b) * 0.5), true, root)
		var g1 := Vector3(back.x, 0.02, base.z)
		_mesh(_cyl(0.02, absf(back.x - base.x)), grey, Transform3D(Basis(Vector3(0, 0, 1), PI * 0.5), (g1 + Vector3(base.x, 0.02, base.z)) * 0.5), true, root)
	var cb_len := gw + 4.0 * r
	_mesh(_cyl(r, cb_len), white, Transform3D(Basis(Vector3(1, 0, 0), PI * 0.5), Vector3(side * (FieldDims.HALF_LENGTH - r), top, 0)), true, root)
	# Nets: back net billows slightly, roof sags between the frame.
	var half_gw := gw * 0.5 + r
	_net(root, Vector2(half_gw * 2.0, gh), Transform3D(Basis(Vector3.UP, -PI * 0.5 * side), Vector3(side * (FieldDims.HALF_LENGTH + gd), gh * 0.5, 0)), -0.1)
	for post in [-1, 1]:
		_net(root, Vector2(gd, gh), Transform3D(Basis.IDENTITY, Vector3(side * (FieldDims.HALF_LENGTH + gd * 0.5), gh * 0.5, post * half_gw)), 0.05 * post)
	_net(root, Vector2(gd, half_gw * 2.0), Transform3D(Basis(Vector3(1, 0, 0), -PI * 0.5), Vector3(side * (FieldDims.HALF_LENGTH + gd * 0.5), gh, 0)), -0.12)


## Net panel: subdivided so it can sag / billow (`sag` metres at the centre).
func _net(parent: Node3D, size: Vector2, xf: Transform3D, sag: float) -> void:
	var pm := PlaneMesh.new()
	pm.size = size
	pm.orientation = PlaneMesh.FACE_Z
	pm.subdivide_width = 10
	pm.subdivide_depth = 10
	var st := SurfaceTool.new()
	st.create_from(pm, 0)
	var arr := st.commit_to_arrays()
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	for i in verts.size():
		var v := verts[i]
		var fx := 1.0 - pow(v.x / (size.x * 0.5), 2.0)
		var fy := 1.0 - pow(v.y / (size.y * 0.5), 2.0)
		verts[i] = Vector3(v.x, v.y, v.z + sag * fx * fy)
	arr[Mesh.ARRAY_VERTEX] = verts
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	var m := _shader_mat("res://football27/shaders/net.gdshader", {"size": size})
	_mesh(mesh, m, xf, true, parent)


func _build_boards() -> void:
	var bx := FieldDims.HALF_LENGTH + FieldDims.BOARD_OFFSET
	var bz := FieldDims.HALF_WIDTH + FieldDims.BOARD_OFFSET
	var h := 0.9
	var specs := [
		[Vector3(0, h * 0.5, -bz), 0.0, bx * 2.0],
		[Vector3(0, h * 0.5, bz), PI, bx * 2.0],
		[Vector3(-bx, h * 0.5, 0), PI * 0.5, bz * 2.0],
		[Vector3(bx, h * 0.5, 0), -PI * 0.5, bz * 2.0],
	]
	var frame := _std(Color(0.05, 0.05, 0.07), 0.6)
	var ads := screens.ad_texture()
	var i := 0
	for s in specs:
		var pos: Vector3 = s[0]
		var yaw: float = s[1]
		var length: float = s[2]
		var basis := Basis(Vector3.UP, yaw)
		_mesh(_box(Vector3(length, h, 0.12)), frame, Transform3D(basis, pos))
		# Slanted support legs behind (visible from pitch-level cameras).
		var q := QuadMesh.new()
		q.size = Vector2(length, h * 0.92)
		var m := _shader_mat("res://football27/shaders/led_board.gdshader", {"length_m": length, "height_m": h * 0.92,
			"ad_atlas": ads, "ad_count": float(StadiumScreens.ADS.size()), "ad_aspect": float(StadiumScreens.AD_W) / StadiumScreens.AD_H,
			"offset": i * 5.0, "color_a": home_color, "color_b": Color(1, 1, 1), "color_bg": home_color.darkened(0.85)})
		_mesh(q, m, Transform3D(basis, pos + basis * Vector3(0, 0, 0.065)), false)
		i += 1


func _build_railing() -> void:
	var steel := _std(Color(0.7, 0.72, 0.75), 0.4, 0.6)
	var half := Vector2(FieldDims.HALF_LENGTH + FieldDims.BOARD_OFFSET, FieldDims.HALF_WIDTH + FieldDims.BOARD_OFFSET)
	var path := StandMesher.ring_path(half, 0.5, 4)
	var acc := StandMesher.new_acc()
	var rail := [[Vector2(-0.03, 1.0), Vector2(0.03, 1.0), -3.0, -3.0], [Vector2(0.03, 1.0), Vector2(0.03, 1.06), -3.0, -3.0],
		[Vector2(0.03, 1.06), Vector2(-0.03, 1.06), -3.0, -3.0], [Vector2(-0.03, 1.06), Vector2(-0.03, 1.0), -3.0, -3.0]]
	StandMesher.sweep(acc, path, rail, false)
	var mid := [[Vector2(-0.02, 0.5), Vector2(0.02, 0.5), -3.0, -3.0], [Vector2(0.02, 0.5), Vector2(0.02, 0.55), -3.0, -3.0],
		[Vector2(0.02, 0.55), Vector2(-0.02, 0.55), -3.0, -3.0], [Vector2(-0.02, 0.55), Vector2(-0.02, 0.5), -3.0, -3.0]]
	StandMesher.sweep(acc, path, mid, false)
	_mesh(StandMesher.to_mesh(acc, null), steel, Transform3D.IDENTITY, true)
	var buf := PackedFloat32Array()
	for s in StandMesher.samples(path, 0.0, 3.0):
		var p: Vector2 = s[0]
		_put_xf(buf, Basis.IDENTITY, Vector3(p.x, 0.53, p.y))
	_multimesh(_cyl(0.035, 1.06, 6), buf, false, false, steel, true)
	# Ball-stop nets behind both goals.
	for side in [-1, 1]:
		var x: float = side * (FieldDims.HALF_LENGTH + FieldDims.BOARD_OFFSET + 2.5)
		_net(self, Vector2(52.0, 7.0), Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(x, 3.5, 0)), 0.0)
		for z in [-26.0, -13.0, 0.0, 13.0, 26.0]:
			_mesh(_cyl(0.06, 7.2, 8), steel, Transform3D(Basis.IDENTITY, Vector3(x, 3.6, z)))


func _build_corner_flags() -> void:
	var pole := _std(Color(0.95, 0.95, 0.95), 0.5)
	var flag := _shader_mat("res://football27/shaders/flag.gdshader", {"color_a": home_color, "color_b": Color(1, 1, 1), "pattern": 1, "amplitude": 0.05, "speed": 7.0})
	for cx in [-1, 1]:
		for cz in [-1, 1]:
			var p := Vector3(cx * FieldDims.HALF_LENGTH, 0, cz * FieldDims.HALF_WIDTH)
			_mesh(_cyl(0.02, 1.5, 8), pole, Transform3D(Basis.IDENTITY, p + Vector3(0, 0.75, 0)))
			var q := QuadMesh.new()
			q.size = Vector2(0.45, 0.32)
			q.center_offset = Vector3(0.225, 0, 0)
			_mesh(q, flag, Transform3D(Basis(Vector3.UP, PI if cx > 0 else 0.0), p + Vector3(0, 1.33, 0)), false)


# ------------------------------------------------------------------ stands
## Stand sections: path + tier layout + which side (for supporters).
func sections() -> Array:
	var half := style.ring_half()
	var r := style.corner_radius
	var out: Array = []
	if style.bowl:
		out.append({"path": StandMesher.ring_path(half, r, 18), "lay": StadiumStyle.layout(style.sides[0]), "side": -1})
		return out
	for side in 4:
		var tiers: Array = style.sides[side]
		var ext: float = style.side_extent[side]
		if tiers.is_empty() or ext == 0.0:
			continue
		out.append({"path": StandMesher.side_path(side, half, r, ext), "lay": StadiumStyle.layout(tiers), "side": side})
	if style.corners == "filled" and not style.corner_tiers.is_empty():
		for c in [[1, -1], [1, 1], [-1, 1], [-1, -1]]:
			out.append({"path": StandMesher.corner_path(c[0], c[1], half, r, 10), "lay": StadiumStyle.layout(style.corner_tiers), "side": -2})
	return out


func _build_stands() -> void:
	var rail_mat := _std(Color(0.6, 0.62, 0.66), 0.4, 0.7)
	var seat_mesh := _seat_mesh()
	var card := QuadMesh.new()
	card.size = Vector2(0.56, 1.1)
	card.center_offset = Vector3(0, 0.55, 0)
	var flag_mesh := QuadMesh.new()
	flag_mesh.size = Vector2(1.3, 2.4)
	flag_mesh.center_offset = Vector3(0.65, 1.2, 0)
	var flag_mat := _shader_mat("res://football27/shaders/flag.gdshader", {"with_pole": true, "use_instance_color": true, "flag_from": 0.4, "amplitude": 0.18, "speed": 5.0})
	var flag_buf := PackedFloat32Array()
	var half := style.ring_half()
	for sec in sections():
		var path: Dictionary = sec["path"]
		var lay: Array = sec["lay"]
		for ti in lay.size():
			var t: Dictionary = lay[ti]
			var acc := StandMesher.new_acc()
			StandMesher.sweep(acc, path, StandMesher.tier_profile(t), not bool(path["closed"]))
			var mi := _mesh(StandMesher.to_mesh(acc, null), stand_mat, Transform3D.IDENTITY, true)
			mi.name = "Tier_%d_%d" % [int(sec["side"]), ti]
			mi.set_instance_shader_parameter("tier_index", float(ti))
			if bool(t.get("terrace", false)):
				_terrace_barriers(path, t, rail_mat)
			_populate(path, t, int(sec["side"]), half, seat_mesh, card, flag_buf)
	if flag_buf.size() > 0:
		_multimesh(flag_mesh, flag_buf, true, true, flag_mat, false)


func _seat_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for b in [[Vector3(0.44, 0.05, 0.36), Vector3(0, 0.43, 0.0)], [Vector3(0.44, 0.42, 0.05), Vector3(0, 0.64, -0.2)]]:
		var bm := _box(b[0])
		var arr := bm.get_mesh_arrays()
		var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var norms: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		for k in idx:
			st.set_normal(norms[k])
			st.add_vertex(verts[k] + (b[1] as Vector3))
	var m := st.commit()
	return m


## Instanced spectators, empty seats and supporters' flags for one tier.
func _populate(path: Dictionary, t: Dictionary, side: int, half: Vector2, seat_mesh: Mesh, card: Mesh, flag_buf: PackedFloat32Array) -> void:
	var rows := int(t["rows"])
	var depth := float(t["depth"])
	var rise := float(t["rise"])
	var d0 := float(t["d0"]) + StadiumStyle.TIER_SETBACK
	var y0 := float(t["y0"])
	var terrace := bool(t.get("terrace", false))
	var spacing := 0.42 if terrace else SEAT_W
	var crowd_chunks := {}
	var seat_chunks := {}
	var seat_cols: Array = style.seat_colors
	for k in rows:
		var d := d0 + (k + (0.5 if terrace else 0.6)) * depth
		var floor_y := y0 + k * rise
		for s in StandMesher.samples(path, d, spacing, spacing * 0.5):
			var arc: float = s[2]
			if fmod(arc, AISLE) < 1.2:
				continue
			var p: Vector2 = s[0]
			var n: Vector2 = s[1]
			var key := int(arc / CHUNK_LEN)
			var zone := _zone(p, side, half)
			var occ := style.occupancy * (1.0 if zone != 3 else 0.97)
			if terrace:
				occ = minf(1.0, occ + 0.06)
			var b := _facing(n)
			if rng.randf() < occ:
				if not crowd_chunks.has(key):
					crowd_chunks[key] = PackedFloat32Array()
				var buf: PackedFloat32Array = crowd_chunks[key]
				var jitter := Vector3(rng.randf_range(-0.05, 0.05), 0.0, 0.0)
				var base := Vector3(p.x, floor_y + (0.12 if terrace else 0.3), p.y) + b * jitter
				_put_xf(buf, b.rotated(Vector3.UP, rng.randf_range(-0.12, 0.12)), base)
				var c := _fan_colour(zone)
				buf.append_array([c.r, c.g, c.b, rng.randf()])
				var alleg := 0.0 if zone == 1 else (1.0 if zone == 2 else (0.0 if rng.randf() < 0.72 else 0.5))
				if zone == 3:
					alleg = 0.0
				buf.append_array([alleg, rng.randf(), pow(rng.randf(), 1.6), 1.0 if terrace else 0.0])
				spectators += 1
				# Ultras with flags in the supporters' ends.
				if (zone == 2 or zone == 3 or (zone == 1 and k < rows / 2)) and rng.randf() < (0.05 if zone == 3 else 0.025):
					_put_xf(flag_buf, b, base + Vector3(0, 0.9, 0))
					var fc := (home_color if alleg < 0.5 else away_color)
					flag_buf.append_array([fc.r, fc.g, fc.b, 1.0])
					flag_buf.append_array([rng.randf(), rng.randf(), rng.randf_range(0.3, 1.0), 0.0])
			elif not terrace:
				if not seat_chunks.has(key):
					seat_chunks[key] = PackedFloat32Array()
				var sb: PackedFloat32Array = seat_chunks[key]
				_put_xf(sb, b, Vector3(p.x, floor_y, p.y))
				var sc: Color = seat_cols[0]
				if style.seat_pattern == 3 and seat_cols.size() > 1 and rng.randf() < 0.3:
					sc = seat_cols[1]
				sb.append_array([sc.r, sc.g, sc.b, 1.0])
			if not terrace:
				seats += 1
	for key in crowd_chunks:
		var mmi := _multimesh(card, crowd_chunks[key], true, true, crowd_mat, false)
		mmi.name = "Crowd"
		_crowd_nodes.append(mmi)
	var seat_mat := StandardMaterial3D.new()
	seat_mat.vertex_color_use_as_albedo = true
	seat_mat.roughness = 0.4
	for key in seat_chunks:
		var smi := _multimesh(seat_mesh, seat_chunks[key], true, false, seat_mat, false)
		smi.visibility_range_end = 110.0
		smi.visibility_range_end_margin = 10.0
		smi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		_seat_nodes.append(smi)


## 0 neutral seats, 1 home end, 2 away section, 3 safe-standing home wall.
func _zone(p: Vector2, side: int, half: Vector2) -> int:
	var s := side
	if s < 0:
		# Bowl / corner: classify by direction.
		if absf(p.x) / half.x > absf(p.y) / half.y:
			s = 2 if p.x > 0.0 else 3
		else:
			s = 1 if p.y > 0.0 else 0
		if side == -2 and absf(absf(p.x) / half.x - absf(p.y) / half.y) < 0.15:
			return 0
	if s == style.away_side and style.away_side != style.home_side and p.y < -2.0:
		return 2
	if s == style.terrace_side:
		return 3
	if s == style.home_side:
		return 1
	return 0


func _fan_colour(zone: int) -> Color:
	var r := rng.randf()
	var team := home_color
	if zone == 2:
		team = away_color
	var casual := [Color(0.08, 0.08, 0.1), Color(0.2, 0.22, 0.28), Color(0.85, 0.85, 0.86), Color(0.25, 0.3, 0.45),
		Color(0.35, 0.28, 0.2), Color(0.5, 0.1, 0.1), Color(0.12, 0.3, 0.18), Color(0.6, 0.6, 0.62)]
	var team_share := 0.88 if zone != 0 else 0.55
	if atmo["time"] == "night" or atmo["weather"] == "rain":
		team_share -= 0.12
	if r < team_share:
		var v := rng.randf()
		if v < 0.7:
			return team * rng.randf_range(0.8, 1.1)
		elif v < 0.85:
			return Color(0.95, 0.95, 0.96)
		return team.darkened(0.55)
	return casual[rng.randi() % casual.size()] * rng.randf_range(0.85, 1.1)


func _terrace_barriers(path: Dictionary, t: Dictionary, mat: Material) -> void:
	var acc := StandMesher.new_acc()
	var d0 := float(t["d0"]) + StadiumStyle.TIER_SETBACK
	var rows := int(t["rows"])
	for k in range(4, rows, 5):
		var d := d0 + k * float(t["depth"])
		var y := float(t["y0"]) + k * float(t["rise"]) + 1.0
		StandMesher.sweep(acc, path, [[Vector2(d - 0.04, y), Vector2(d + 0.04, y), -3.0, -3.0], [Vector2(d + 0.04, y), Vector2(d + 0.04, y + 0.06), -3.0, -3.0],
			[Vector2(d + 0.04, y + 0.06), Vector2(d - 0.04, y + 0.06), -3.0, -3.0], [Vector2(d - 0.04, y + 0.06), Vector2(d - 0.04, y), -3.0, -3.0]], false)
	_mesh(StandMesher.to_mesh(acc, null), mat, Transform3D.IDENTITY, false)


# ------------------------------------------------------------------ roofs
func _roof_height_at(d: float, d_front: float, d_back: float, h: float, rise: float) -> float:
	return h + rise * clampf((d_back - d) / maxf(d_back - d_front, 0.01), 0.0, 1.0)


func _build_roofs() -> void:
	if style.roof == "none":
		return
	var roof_mat := _shader_mat("res://football27/shaders/roof.gdshader", {"roof_color": style.roof_color})
	_light_mats.append(roof_mat)
	var glass := _shader_mat("res://football27/shaders/roof_glass.gdshader")
	var half := style.ring_half()
	var r := style.corner_radius
	var df := style.roof_cover
	if style.roof == "ring":
		var path := StandMesher.ring_path(half, r, 18)
		var db := style.outer_depth() + 0.5
		var h := style.roof_height(0)
		var rise := style.roof_rise
		var acc := StandMesher.new_acc()
		var band := minf(14.0, (db - df) * 0.45) if style.roof_translucent else 0.0
		var cuts := [df, df + 1.2, df + band, db] if band > 1.5 else [df, db]
		for i in cuts.size() - 1:
			var a: float = cuts[i]
			var b: float = cuts[i + 1]
			var ha := _roof_height_at(a, df, db, h, rise)
			var hb := _roof_height_at(b, df, db, h, rise)
			var glass_part := band > 1.5 and i == 1
			if glass_part:
				var gacc := StandMesher.new_acc()
				StandMesher.sweep(gacc, path, StandMesher.roof_profile(a, b, hb, ha - hb, 0.2), false)
				_mesh(StandMesher.to_mesh(gacc, null), glass, Transform3D.IDENTITY, false).name = "RoofGlass"
			else:
				StandMesher.sweep(acc, path, StandMesher.roof_profile(a, b, hb, ha - hb, 1.4 if i > 0 else 2.2), false)
		_mesh(StandMesher.to_mesh(acc, null), roof_mat, Transform3D.IDENTITY, true).name = "Roof"
		_roof_lamps(path, df + 0.6, _roof_height_at(df, df, db, h, rise) - 0.5, 4.0)
		_roof_trusses(path, df, db, h, rise, 16.0)
		return
	for sec in sections():
		var side := int(sec["side"])
		if side >= 0 and not style.roof_sides[side]:
			continue
		if side == -2 and not (style.roof_sides[0] and style.roof_sides[2]):
			continue
		var lay: Array = sec["lay"]
		var path2: Dictionary = sec["path"]
		var db2 := StadiumStyle.stack_depth(lay) + 0.6
		var h2 := StadiumStyle.stack_height(lay) + (0.5 if style.roof == "gable" else 0.0)
		var acc2 := StandMesher.new_acc()
		if style.roof == "gable":
			StandMesher.sweep(acc2, path2, StandMesher.gable_profile(df, db2, h2), true)
			# Columns along the front (classic obstructed-view stand).
			var steel := _std(Color(0.2, 0.24, 0.3), 0.5, 0.6)
			for s in StandMesher.samples(path2, df - 0.2, 12.0, 4.0):
				var p: Vector2 = s[0]
				_mesh(_cyl(0.16, h2, 8), steel, Transform3D(Basis.IDENTITY, Vector3(p.x, h2 * 0.5, p.y)))
		else:
			StandMesher.sweep(acc2, path2, StandMesher.roof_profile(df, db2, h2, style.roof_rise), true)
			_roof_trusses(path2, df, db2, h2, style.roof_rise, 12.0)
		_mesh(StandMesher.to_mesh(acc2, null), roof_mat, Transform3D.IDENTITY, true).name = "Roof"
		if style.floodlights == "roof":
			_roof_lamps(path2, df + 0.6, _roof_height_at(df, df, db2, h2, style.roof_rise) - 0.5, 4.0)
		if side == 0:
			var label := Label3D.new()
			label.text = style.name.to_upper()
			label.font = UITheme.display_font()
			label.font_size = 220
			label.pixel_size = 0.02
			label.outline_size = 18
			label.modulate = Color(0.95, 0.96, 1.0) if style.facade != "brick" else Color(1.0, 0.92, 0.75)
			label.outline_modulate = Color(0.03, 0.05, 0.12)
			var top_h := _roof_height_at(df, df, db2, h2, style.roof_rise) + (0.7 if style.roof != "gable" else 0.15)
			label.position = Vector3(0, top_h, -(half.y + df) + 0.12 if style.roof != "gable" else -(half.y + df) + 0.5)
			add_child(label)


## Steel girders on top of the roof, every `spacing` metres (aerial detail).
func _roof_trusses(path: Dictionary, df: float, db: float, h: float, rise: float, spacing: float) -> void:
	var steel := _std(Color(0.78, 0.8, 0.84), 0.45, 0.7)
	var buf := PackedFloat32Array()
	var len := db - df
	for s in StandMesher.samples(path, (df + db) * 0.5, spacing, spacing * 0.5):
		var p: Vector2 = s[0]
		var n: Vector2 = s[1]
		var b := _facing(n)
		var mid_h := _roof_height_at((df + db) * 0.5, df, db, h, rise) + 1.4 + 0.5
		var tilt := atan2(rise, len)
		var basis := b * Basis(Vector3.RIGHT, tilt)
		_put_xf(buf, basis.scaled_local(Vector3(0.5, 1.0, len)), Vector3(p.x, mid_h, p.y))
	var mi := _multimesh(_box(Vector3(1, 1, 1)), buf, false, false, steel, true)
	mi.name = "Trusses"


func _roof_lamps(path: Dictionary, d: float, h: float, spacing: float) -> void:
	var buf := PackedFloat32Array()
	var glare_buf := PackedFloat32Array()
	var i := 0
	for s in StandMesher.samples(path, d, spacing, spacing * 0.5):
		var p: Vector2 = s[0]
		var n: Vector2 = s[1]
		var b := _facing(n) * Basis(Vector3.RIGHT, -0.3)
		_put_xf(buf, b, Vector3(p.x, h + 0.15, p.y))
		if i % 5 == 0:
			_put_xf(glare_buf, Basis.IDENTITY.scaled(Vector3(5, 5, 5)), Vector3(p.x, h - 0.4, p.y) + Vector3(-n.x, 0, -n.y) * 0.6)
		i += 1
	var mi := _multimesh(_box(Vector3(0.7, 0.32, 0.4)), buf, false, false, _lamp_mat, false)
	mi.name = "RoofLamps"
	var q := QuadMesh.new()
	q.size = Vector2(1, 1)
	_multimesh(q, glare_buf, false, false, _glare_mat, false).name = "Glare"


# ------------------------------------------------------------------ facade
func _build_facade() -> void:
	var kinds := {"brick": 0, "glass": 1, "fins": 2, "cushion": 3, "cladding": 4}
	var mat := _shader_mat("res://football27/shaders/facade.gdshader", {"kind": kinds.get(style.facade, 0), "base_color": style.facade_color, "glow_color": home_color})
	_light_mats.append(mat)
	var half := style.ring_half()
	if style.facade_ring:
		var d := style.outer_depth() + 0.4
		var h := style.roof_height(0) + (2.0 if style.roof == "ring" else 0.0)
		mat.set_shader_parameter("height", h)
		var acc := StandMesher.new_acc()
		StandMesher.sweep(acc, StandMesher.ring_path(half, style.corner_radius, 18), StandMesher.facade_profile(style.facade, d, h), false)
		_mesh(StandMesher.to_mesh(acc, null), mat, Transform3D.IDENTITY, true).name = "Facade"
		return
	for sec in sections():
		var lay: Array = sec["lay"]
		var d2 := StadiumStyle.stack_depth(lay) + 0.05
		var h2 := StadiumStyle.stack_height(lay)
		mat.set_shader_parameter("height", h2)
		var acc2 := StandMesher.new_acc()
		StandMesher.sweep(acc2, sec["path"], StandMesher.facade_profile(style.facade, d2, h2), true)
		_mesh(StandMesher.to_mesh(acc2, null), mat, Transform3D.IDENTITY, true).name = "Facade"


## Giant arch over the main stand (international style), with roof cables.
func _build_arch() -> void:
	var white := _std(Color(0.95, 0.96, 0.98), 0.35, 0.4)
	var half := outer_half()
	var span := half.x + 30.0
	var peak := roof_top() + 72.0
	var z := -(half.y - 8.0)
	var tilt := deg_to_rad(16.0)   # leans out over the main stand
	var pts: Array[Vector3] = []
	var n := 40
	for i in n + 1:
		var t := float(i) / n
		var x := lerpf(-span, span, t)
		var y := peak * (1.0 - pow(x / span, 2.0))
		pts.append(Vector3(x, y * cos(tilt), z - y * sin(tilt)))
	for i in n:
		var a: Vector3 = pts[i]
		var b: Vector3 = pts[i + 1]
		var dir := b - a
		var r := lerpf(3.2, 2.2, absf(float(i) / n - 0.5) * 2.0)
		_mesh(_cyl(r, dir.length() + 0.4, 10), white, Transform3D(Basis(Quaternion(Vector3.UP, dir.normalized())), (a + b) * 0.5))
	var cable := _std(Color(0.3, 0.3, 0.32), 0.5, 0.8)
	for i in range(6, n - 5, 3):
		var a2: Vector3 = pts[i]
		var target := Vector3(a2.x * 0.92, style.roof_height(0) + 1.5, -(style.ring_half().y + style.roof_cover + 4.0))
		var dir2 := target - a2
		_mesh(_cyl(0.12, dir2.length(), 4), cable, Transform3D(Basis(Quaternion(Vector3.UP, dir2.normalized())), (a2 + target) * 0.5), false)


# ------------------------------------------------------------------ lights
func _build_floodlights() -> void:
	var half := style.ring_half()
	var head_points: Array[Vector3] = []
	match style.floodlights:
		"towers":
			var lattice := _std(Color(0.55, 0.57, 0.6), 0.4, 0.7)
			for cx in [-1, 1]:
				for cz in [-1, 1]:
					var base := Vector3(cx * (half.x + 8.0), 0, cz * (half.y + 8.0))
					var h := 44.0
					_mesh(_cyl(1.4, h, 4, 0.5), lattice, Transform3D(Basis(Vector3.UP, PI * 0.25), base + Vector3(0, h * 0.5, 0)))
					head_points.append(base + Vector3(0, h + 3.0, 0))
		"poles":
			var steel := _std(Color(0.6, 0.62, 0.66), 0.4, 0.7)
			for x in [-42.0, 0.0, 42.0]:
				for cz in [-1, 1]:
					var base2 := Vector3(x, 0, cz * (FieldDims.HALF_WIDTH + FieldDims.BOARD_OFFSET + 3.0))
					_mesh(_cyl(0.25, 20.0, 8, 0.15), steel, Transform3D(Basis.IDENTITY, base2 + Vector3(0, 10, 0)))
					head_points.append(base2 + Vector3(0, 20.5, 0))
		_:
			pass
	var frame := _std(Color(0.3, 0.32, 0.35), 0.5, 0.6)
	var glare_buf := PackedFloat32Array()
	for hp in head_points:
		var head := Node3D.new()
		head.position = hp
		add_child(head)
		head.look_at(Vector3(0, 0, 0), Vector3.UP)
		var big := style.floodlights == "towers"
		var size := Vector2(9, 6) if big else Vector2(3.2, 1.6)
		_mesh(_box(Vector3(size.x, size.y, 0.5)), frame, Transform3D.IDENTITY, true, head)
		for gx in range(int(size.x / 1.5)):
			for gy in range(int(size.y / 1.5)):
				var lp := Vector3(-size.x * 0.5 + 0.75 + gx * 1.5, -size.y * 0.5 + 0.75 + gy * 1.5, -0.3)
				var lm := SphereMesh.new()
				lm.radius = 0.5
				lm.height = 0.5
				lm.radial_segments = 8
				lm.rings = 4
				_mesh(lm, _lamp_mat, Transform3D(Basis.IDENTITY, lp), false, head)
		_put_xf(glare_buf, Basis.IDENTITY.scaled(Vector3(14, 14, 14) if big else Vector3(6, 6, 6)), hp + (Vector3.ZERO - hp).normalized() * 1.0)
	if glare_buf.size() > 0:
		var q := QuadMesh.new()
		q.size = Vector2(1, 1)
		_multimesh(q, glare_buf, false, false, _glare_mat, false).name = "Glare"
	# Real light sources for night / sunset: four corner banks, no shadows
	# (the key directional light provides the shadow).
	var corners: Array[Vector3] = []
	if head_points.size() >= 4 and style.floodlights == "towers":
		corners = head_points
	else:
		var h := style.roof_height(0) if style.roof != "none" else 22.0
		for cx in [-1, 1]:
			for cz in [-1, 1]:
				corners.append(Vector3(cx * (half.x + 4.0), h, cz * (half.y + 4.0)))
	for c in corners.slice(0, 4):
		var s := SpotLight3D.new()
		s.position = c
		add_child(s)
		s.look_at(Vector3(-c.x * 0.15, 0, -c.z * 0.15), Vector3.UP)
		s.spot_angle = 42.0
		s.spot_range = 260.0
		s.spot_attenuation = 0.6
		s.light_color = Color(0.96, 0.97, 1.0)
		s.shadow_enabled = false
		_spots.append(s)


# ------------------------------------------------------------------ screens
func _build_big_screens() -> void:
	var mat := _shader_mat("res://football27/shaders/screen.gdshader", {"screen_tex": screens.screen_texture()})
	var frame := _std(Color(0.08, 0.09, 0.11), 0.5, 0.4)
	var half := style.ring_half()
	for side in [2, 3]:
		var sx := 1.0 if side == 2 else -1.0
		var lay := StadiumStyle.layout(style.tiers_for_side(side))
		var roofed: bool = style.roof != "none" and (style.roof == "ring" or style.roof_sides[side])
		var pos: Vector3
		if roofed:
			var df := style.roof_cover
			var h := style.roof_height(side)
			pos = Vector3(sx * (half.x + maxf(df, 0.0) + 2.0), h - 4.6, 0)
		else:
			pos = Vector3(sx * (half.x + StadiumStyle.stack_depth(lay) + 1.0), StadiumStyle.stack_height(lay) + 5.0, 0)
			var steel := _std(Color(0.4, 0.42, 0.45), 0.5, 0.6)
			for lz in [-6.0, 6.0]:
				_mesh(_box(Vector3(0.4, pos.y, 0.4)), steel, Transform3D(Basis.IDENTITY, Vector3(pos.x + sx * 0.6, pos.y * 0.5, lz)))
		var basis := Basis(Vector3.UP, -sx * PI * 0.5)
		_mesh(_box(Vector3(16.8, 7.6, 0.6)), frame, Transform3D(basis, pos + basis * Vector3(0, 0, -0.35)))
		var q := QuadMesh.new()
		q.size = Vector2(16, 7)
		_mesh(q, mat, Transform3D(basis, pos), false).name = "BigScreen"


# ------------------------------------------------------------------ tunnel, benches
func _build_tunnel_and_benches() -> void:
	var front := style.ring_half().y          # main stand front at z = -front
	var board_z := FieldDims.HALF_WIDTH + FieldDims.BOARD_OFFSET
	# Players' tunnel: retractable canopy from the stand to the touchline area.
	var canopy := StandardMaterial3D.new()
	canopy.albedo_color = Color(home_color.r, home_color.g, home_color.b, 0.82)
	canopy.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	canopy.cull_mode = BaseMaterial3D.CULL_DISABLED
	canopy.roughness = 0.35
	var path := {"pts": PackedVector2Array([Vector2(0, -front), Vector2(0, -(board_z + 0.6))]),
		"nrm": PackedVector2Array([Vector2(1, 0), Vector2(1, 0)]), "closed": false}
	var arch: Array = []
	var prev := Vector2(1.7, 0.0)
	for i in range(1, 13):
		var a := PI * float(i) / 12.0
		var p := Vector2(cos(a) * 1.7, sin(a) * 2.7)
		arch.append([prev, p, -3.0, -3.0])
		prev = p
	var acc := StandMesher.new_acc()
	StandMesher.sweep(acc, path, arch, false)
	_mesh(StandMesher.to_mesh(acc, null), canopy, Transform3D.IDENTITY, true).name = "TunnelCanopy"
	# Lit corridor to the dressing rooms (painted perspective), sign above.
	var corridor := _shader_mat("res://football27/shaders/tunnel_corridor.gdshader", {"accent": home_color})
	var q := QuadMesh.new()
	q.size = Vector2(3.2, 2.7)
	_mesh(q, corridor, Transform3D(Basis.IDENTITY, Vector3(0, 1.35, -front + 0.03)), false).name = "TunnelMouth"
	var sign_l := Label3D.new()
	sign_l.text = "DRESSING ROOMS"
	sign_l.font = UITheme.display_font()
	sign_l.font_size = 64
	sign_l.pixel_size = 0.006
	sign_l.modulate = Color(1, 1, 1)
	sign_l.outline_size = 8
	sign_l.outline_modulate = Color(0, 0, 0)
	sign_l.position = Vector3(0, 3.0, -front + 0.08)
	add_child(sign_l)
	# Dugouts (home on the left of the tunnel, away on the right) + 4th official.
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(0.75, 0.85, 0.95, 0.28)
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.roughness = 0.05
	glass.metallic = 0.3
	glass.cull_mode = BaseMaterial3D.CULL_DISABLED
	var frame := _std(Color(0.15, 0.16, 0.18), 0.5, 0.6)
	var card := QuadMesh.new()
	card.size = Vector2(0.56, 1.1)
	card.center_offset = Vector3(0, 0.55, 0)
	var seat_mesh := _seat_mesh()
	var bench_mats := [_std(home_color, 0.5), _std(away_color, 0.5)]
	for team in 2:
		var cx := -12.0 if team == 0 else 12.0
		var z0 := -(board_z + 0.7)
		var depth := minf(2.4, front - board_z - 1.0)
		var root := Node3D.new()
		root.name = "Dugout%d" % team
		root.position = Vector3(cx, 0, z0 - depth * 0.5)
		add_child(root)
		_mesh(_box(Vector3(8.4, 0.12, depth + 0.4)), frame, Transform3D(Basis.IDENTITY, Vector3(0, 2.3, 0.1)), true, root)
		_mesh(_box(Vector3(8.4, 2.3, 0.08)), glass, Transform3D(Basis.IDENTITY, Vector3(0, 1.15, -depth * 0.5)), false, root)
		for sx in [-1, 1]:
			_mesh(_box(Vector3(0.08, 2.3, depth)), glass, Transform3D(Basis.IDENTITY, Vector3(sx * 4.2, 1.15, 0)), false, root)
			_mesh(_box(Vector3(0.12, 2.3, 0.12)), frame, Transform3D(Basis.IDENTITY, Vector3(sx * 4.2, 1.15, depth * 0.5)), true, root)
		var sbuf := PackedFloat32Array()
		var cbuf := PackedFloat32Array()
		var kit: Color = home_color if team == 0 else away_color
		for i in 12:
			var x := -3.6 + i * 0.65
			var b := Basis.IDENTITY
			_put_xf(sbuf, b, root.position + Vector3(x, 0.0, -depth * 0.15))
			var c := (bench_mats[team] as StandardMaterial3D).albedo_color
			sbuf.append_array([c.r, c.g, c.b, 1.0])
			if i % 2 == 0 or i == 7:
				_put_xf(cbuf, b, root.position + Vector3(x, 0.3, -depth * 0.15 + 0.02))
				cbuf.append_array([kit.r * 0.6, kit.g * 0.6, kit.b * 0.6, rng.randf()])
				cbuf.append_array([float(team), rng.randf(), rng.randf(), 0.0])
		var seat_mat := StandardMaterial3D.new()
		seat_mat.vertex_color_use_as_albedo = true
		_multimesh(seat_mesh, sbuf, true, false, seat_mat, true)
		_crowd_nodes.append(_multimesh(card, cbuf, true, true, crowd_mat, false))
	var desk := _std(Color(0.12, 0.13, 0.16), 0.5)
	_mesh(_box(Vector3(1.6, 0.8, 0.7)), desk, Transform3D(Basis.IDENTITY, Vector3(-4.0, 0.4, -(board_z + 1.2))))


# ------------------------------------------------------------------ weather
func _build_rain() -> void:
	if float(atmo["rain"]) <= 0.0:
		return
	_rain = GPUParticles3D.new()
	_rain.name = "Rain"
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(30, 8, 30)
	pm.direction = Vector3(0.12, -1, 0.05)
	pm.spread = 3.0
	pm.initial_velocity_min = 13.0
	pm.initial_velocity_max = 16.0
	pm.gravity = Vector3(0, -2, 0)
	pm.color = Color(1, 1, 1, 0.8)
	_rain.process_material = pm
	_rain.lifetime = 1.4
	_rain.amount = 6000
	_rain.local_coords = false
	_rain.visibility_aabb = AABB(Vector3(-40, -30, -40), Vector3(80, 50, 80))
	var q := QuadMesh.new()
	q.size = Vector2(0.012, 0.55)
	q.material = _shader_mat("res://football27/shaders/rain.gdshader")
	_rain.draw_pass_1 = q
	_rain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_rain)
