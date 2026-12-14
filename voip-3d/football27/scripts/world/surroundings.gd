class_name Surroundings
extends RefCounted
## Everything outside the stadium walls, cheap and instanced: zoned ground
## (plaza, ring road, car parks, streets / fields), buildings with lit windows,
## trees, parked cars, distant hills; for the training centre a clubhouse and
## neighbouring practice pitches. Seen from aerial and intro cameras.


const PLAZA := 16.0


static func build(st: StadiumBuilder, style: StadiumStyle, rng: RandomNumberGenerator) -> void:
	var kind := {"city": 0, "suburb": 1, "training": 2}.get(style.surroundings, 0) as int
	var outer := st.outer_half()
	var radius := style.corner_radius + style.outer_depth()
	var ground := ShaderMaterial.new()
	ground.shader = load("res://football27/shaders/ground.gdshader")
	ground.set_shader_parameter("kind", kind)
	ground.set_shader_parameter("outer_half", outer)
	ground.set_shader_parameter("outer_radius", minf(radius, minf(outer.x, outer.y)))
	ground.set_shader_parameter("wetness", st.atmo["wetness"])
	ground.set_shader_parameter("plaza", PLAZA)
	ground.set_shader_parameter("night", st.atmo["night"])
	st.register_light_material(ground)
	var pm := PlaneMesh.new()
	pm.size = Vector2(2600, 2600)
	pm.subdivide_width = 8
	pm.subdivide_depth = 8
	var g := MeshInstance3D.new()
	g.mesh = pm
	g.material_override = ground
	g.position.y = -0.03
	g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	g.name = "Ground"
	st.add_child(g)
	var bmat := ShaderMaterial.new()
	bmat.shader = load("res://football27/shaders/building.gdshader")
	st.register_light_material(bmat)
	bmat.set_shader_parameter("night", st.atmo["night"])
	var buf := PackedFloat32Array()
	var r0 := maxf(outer.x, outer.y) + (60.0 if kind == 2 else 150.0)
	match kind:
		0:
			_scatter(buf, rng, 240, r0, 950.0, Vector2(18, 45), Vector2(10, 55), [0, 1], 0.6)
			_scatter(buf, rng, 40, 600.0, 1200.0, Vector2(25, 50), Vector2(60, 150), [0], 0.5)
		1:
			_scatter(buf, rng, 380, r0, 900.0, Vector2(8, 14), Vector2(6, 10), [1], 0.45)
			_scatter(buf, rng, 30, r0 + 100.0, 900.0, Vector2(20, 40), Vector2(14, 30), [1, 2], 0.5)
		_:
			# Clubhouse + maintenance building behind the main stand.
			var z := -(outer.y + 22.0)
			_put_building(buf, Vector3(0, 0, z), Vector3(46, 9, 16), 0.0, Color(0.32, 0.36, 0.42), 0.0, rng.randf(), 0.7)
			_put_building(buf, Vector3(-60, 0, z - 8.0), Vector3(22, 6, 14), 0.0, Color(0.42, 0.4, 0.38), 2.0, rng.randf(), 0.3)
			_scatter(buf, rng, 120, 420.0, 1000.0, Vector2(8, 14), Vector2(6, 10), [1], 0.4)
	var box := BoxMesh.new()
	box.size = Vector3(1, 1, 1)
	box.material = null
	var mm := _mm(st, _base_box(), buf, true, true, bmat)
	mm.name = "Buildings"
	mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_trees(st, rng, kind, outer, radius)
	if kind != 2:
		_cars(st, rng, outer, radius)
	_hills(st, rng, kind)
	if kind == 2:
		_practice_pitches(st)


static func _base_box() -> ArrayMesh:
	# Unit box with its origin at the centre of the base.
	var b := BoxMesh.new()
	b.size = Vector3(1, 1, 1)
	var arr := b.get_mesh_arrays()
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	for i in v.size():
		v[i] += Vector3(0, 0.5, 0)
	arr[Mesh.ARRAY_VERTEX] = v
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m


static func _put_building(buf: PackedFloat32Array, pos: Vector3, size: Vector3, yaw: float, c: Color, kind: float, seed: float, lit: float) -> void:
	var b := Basis(Vector3.UP, yaw).scaled_local(size)
	buf.append_array([b.x.x, b.y.x, b.z.x, pos.x, b.x.y, b.y.y, b.z.y, pos.y, b.x.z, b.y.z, b.z.z, pos.z])
	buf.append_array([c.r, c.g, c.b, 1.0])
	buf.append_array([kind, seed, lit, 0.0])


static func _scatter(buf: PackedFloat32Array, rng: RandomNumberGenerator, count: int, r_min: float, r_max: float, footprint: Vector2, height: Vector2, kinds: Array, lit: float) -> void:
	var palette := [Color(0.55, 0.5, 0.45), Color(0.62, 0.6, 0.57), Color(0.45, 0.28, 0.22), Color(0.7, 0.68, 0.62),
		Color(0.35, 0.38, 0.42), Color(0.5, 0.55, 0.6), Color(0.6, 0.45, 0.35)]
	for i in count:
		var a := rng.randf() * TAU
		var r := sqrt(lerpf(r_min * r_min, r_max * r_max, rng.randf()))
		var pos := Vector3(cos(a) * r, 0, sin(a) * r)
		# Align to a street grid most of the time.
		var yaw := 0.0 if rng.randf() < 0.7 else rng.randf() * PI
		var size := Vector3(rng.randf_range(footprint.x, footprint.y), rng.randf_range(height.x, height.y), rng.randf_range(footprint.x, footprint.y))
		var kind: float = float(kinds[rng.randi() % kinds.size()])
		var c: Color = palette[rng.randi() % palette.size()]
		if kind == 0.0:
			c = Color(0.35, 0.45, 0.55).lerp(c, 0.3)
		_put_building(buf, pos, size, yaw, c, kind, rng.randf(), lit)


static func _mm(st: StadiumBuilder, mesh: Mesh, buf: PackedFloat32Array, colors: bool, custom: bool, mat: Material) -> MultiMeshInstance3D:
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
	mmi.material_override = mat
	st.add_child(mmi)
	return mmi


static func _trees(st: StadiumBuilder, rng: RandomNumberGenerator, kind: int, outer: Vector2, radius: float) -> void:
	var crown := SphereMesh.new()
	crown.radius = 0.5
	crown.height = 1.0
	crown.radial_segments = 8
	crown.rings = 5
	var trunk := CylinderMesh.new()
	trunk.top_radius = 0.12
	trunk.bottom_radius = 0.18
	trunk.height = 1.0
	trunk.radial_segments = 6
	var cbuf := PackedFloat32Array()
	var tbuf := PackedFloat32Array()
	var count: int = [220, 520, 650][kind]
	var r_min := maxf(outer.x, outer.y) + (60.0 if kind == 2 else 45.0)
	for i in count:
		var a := rng.randf() * TAU
		var r := sqrt(lerpf(r_min * r_min, 1000.0 * 1000.0, pow(rng.randf(), 1.6)))
		var p := Vector3(cos(a) * r, 0, sin(a) * r)
		if kind == 2 and absf(p.x) < 200.0 and p.z > 0.0 and p.z < 190.0:
			continue   # keep the practice pitches clear
		var h := rng.randf_range(7.0, 16.0)
		var w := h * rng.randf_range(0.45, 0.7)
		var cb := Basis.IDENTITY.scaled(Vector3(w, h * 0.75, w))
		var co := p + Vector3(0, h * 0.62, 0)
		cbuf.append_array([cb.x.x, cb.y.x, cb.z.x, co.x, cb.x.y, cb.y.y, cb.z.y, co.y, cb.x.z, cb.y.z, cb.z.z, co.z])
		var green := Color(0.16, 0.28, 0.1).lerp(Color(0.3, 0.36, 0.12), rng.randf())
		cbuf.append_array([green.r, green.g, green.b, 1.0])
		var tb := Basis.IDENTITY.scaled(Vector3(1.0, h * 0.4, 1.0))
		var to := p + Vector3(0, h * 0.2, 0)
		tbuf.append_array([tb.x.x, tb.y.x, tb.z.x, to.x, tb.x.y, tb.y.y, tb.z.y, to.y, tb.x.z, tb.y.z, tb.z.z, to.z])
	var cmat := StandardMaterial3D.new()
	cmat.vertex_color_use_as_albedo = true
	cmat.albedo_color = Color(1, 1, 1) * lerpf(1.0, 0.1, float(st.atmo["night"]))
	cmat.roughness = 0.95
	var tmat := StadiumBuilder._std(Color(0.25, 0.18, 0.12) * lerpf(1.0, 0.1, float(st.atmo["night"])), 0.95)
	var a1 := _mm(st, crown, cbuf, true, false, cmat)
	a1.name = "Trees"
	var a2 := _mm(st, trunk, tbuf, false, false, tmat)
	a2.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


static func _cars(st: StadiumBuilder, rng: RandomNumberGenerator, outer: Vector2, radius: float) -> void:
	var body := BoxMesh.new()
	body.size = Vector3(1.8, 1.0, 4.3)
	var buf := PackedFloat32Array()
	var colors := [Color(0.85, 0.85, 0.86), Color(0.08, 0.08, 0.09), Color(0.45, 0.47, 0.5), Color(0.55, 0.08, 0.08), Color(0.12, 0.2, 0.42), Color(0.7, 0.7, 0.72)]
	var plaza := PLAZA
	var rr := minf(radius, minf(outer.x, outer.y))
	for xi in range(-160, 161):
		var x := (xi + 0.5) * 2.6
		for zi in range(-30, 31):
			var zc := zi * 12.0 + 6.0
			for half in [-1.0, 1.0]:
				var z: float = zc + half * 2.3
				var p := Vector2(x, z)
				var q := p.abs()
				if q.x <= outer.x * 0.35 or q.y <= outer.y * 0.2:
					continue
				var dv := q - outer + Vector2(rr, rr)
				var d := Vector2(maxf(dv.x, 0.0), maxf(dv.y, 0.0)).length() + minf(maxf(dv.x, dv.y), 0.0) - rr
				if d < plaza + 16.0 or d > plaza + 108.0:
					continue
				if rng.randf() > 0.55:
					continue
				var b := Basis(Vector3.UP, rng.randf_range(-0.04, 0.04)).scaled(Vector3(1, 1.4 if rng.randf() < 0.2 else 1.0, 1))
				var o := Vector3(x, 0.5, z)
				buf.append_array([b.x.x, b.y.x, b.z.x, o.x, b.x.y, b.y.y, b.z.y, o.y, b.x.z, b.y.z, b.z.z, o.z])
				var c: Color = colors[rng.randi() % colors.size()]
				buf.append_array([c.r, c.g, c.b, 1.0])
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.albedo_color = Color(1, 1, 1) * lerpf(1.0, 0.15, float(st.atmo["night"]))
	mat.roughness = 0.3
	mat.metallic = 0.5
	var mmi := _mm(st, body, buf, true, false, mat)
	mmi.name = "Cars"
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


static func _hills(st: StadiumBuilder, rng: RandomNumberGenerator, kind: int) -> void:
	var segs := 96
	var verts := PackedVector3Array()
	var idx := PackedInt32Array()
	var base := [1300.0, 1550.0, 1950.0]
	for i in segs + 1:
		var a := TAU * i / segs
		var h := 60.0 + 70.0 * sin(a * 3.0 + 1.0) * 0.5 + 60.0 * sin(a * 7.0 + 2.0) * 0.5 + rng.randf() * 25.0
		if kind == 0:
			h *= 0.6
		var dir := Vector3(cos(a), 0, sin(a))
		verts.append(dir * base[0])
		verts.append(dir * base[1] + Vector3(0, h, 0))
		verts.append(dir * base[2])
	for i in segs:
		var o := i * 3
		var n := o + 3
		for k in 2:
			idx.append_array([o + k, n + k, o + k + 1])
			idx.append_array([o + k + 1, n + k, n + k + 1])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_INDEX] = idx
	var st2 := SurfaceTool.new()
	st2.create_from_arrays(arr)
	st2.generate_normals()
	var mesh := st2.commit()
	var mat := StadiumBuilder._std(Color(0.18, 0.24, 0.15) * lerpf(1.0, 0.1, float(st.atmo["night"])), 1.0)
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.name = "Hills"
	st.add_child(mi)


static func _practice_pitches(st: StadiumBuilder) -> void:
	var white := StadiumBuilder._std(Color(0.95, 0.95, 0.96), 0.4)
	for origin in [Vector2(0, 120), Vector2(-125, 120), Vector2(125, 120)]:
		var pm := PlaneMesh.new()
		pm.size = Vector2(FieldDims.LENGTH + 10.0, FieldDims.WIDTH + 10.0)
		var mat := ShaderMaterial.new()
		mat.shader = load("res://football27/shaders/pitch.gdshader")
		mat.set_shader_parameter("pitch_origin", origin)
		mat.set_shader_parameter("tech_areas", false)
		mat.set_shader_parameter("wear_amount", 0.6)
		mat.set_shader_parameter("wetness", st.atmo["wetness"])
		var mi := MeshInstance3D.new()
		mi.mesh = pm
		mi.material_override = mat
		mi.position = Vector3(origin.x, -0.01, origin.y)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		st.add_child(mi)
		for side in [-1.0, 1.0]:
			var gx: float = origin.x + side * FieldDims.HALF_LENGTH
			for post in [-1.0, 1.0]:
				var c := CylinderMesh.new()
				c.top_radius = 0.06
				c.bottom_radius = 0.06
				c.height = 2.44
				var p := MeshInstance3D.new()
				p.mesh = c
				p.material_override = white
				p.position = Vector3(gx, 1.22, origin.y + post * 3.66)
				st.add_child(p)
			var bar := CylinderMesh.new()
			bar.top_radius = 0.06
			bar.bottom_radius = 0.06
			bar.height = 7.32
			var b := MeshInstance3D.new()
			b.mesh = bar
			b.material_override = white
			b.rotation.x = PI * 0.5
			b.position = Vector3(gx, 2.44, origin.y)
			st.add_child(b)
