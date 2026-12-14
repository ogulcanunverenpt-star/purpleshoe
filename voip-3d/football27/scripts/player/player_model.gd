class_name PlayerModel
extends Node3D
## Procedural, skeleton-free humanoid built from primitive meshes on joint
## pivots, with procedural animation (run cycle, kick, tackle, keeper set
## position, dive, hold, throw). Local +Z is the facing direction.
##
## This is a placeholder-quality body designed to be swapped for a rigged glTF
## character later: animate() is the only entry point the gameplay code uses.

var body: Node3D
var spine: Node3D
var head: Node3D
var hip_l: Node3D
var hip_r: Node3D
var knee_l: Node3D
var knee_r: Node3D
var shoulder_l: Node3D
var shoulder_r: Node3D
var elbow_l: Node3D
var elbow_r: Node3D
var ring: MeshInstance3D
var marker: Label3D

var phase := 0.0
var _touch_kick := 0.0
var _kick_foot := 1.0
var _is_keeper := false


static func _mat(c: Color, rough: float = 0.7, sheen: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	if sheen > 0.0:
		m.rim_enabled = true
		m.rim = sheen
		m.rim_tint = 0.4
	return m


func _pivot(parent: Node3D, pos: Vector3, nm: String) -> Node3D:
	var n := Node3D.new()
	n.name = nm
	n.position = pos
	parent.add_child(n)
	return n


func _part(parent: Node3D, mesh: Mesh, mat: Material, pos: Vector3, scl: Vector3 = Vector3.ONE, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.scale = scl
	mi.rotation = rot
	parent.add_child(mi)
	return mi


static func _capsule(r: float, h: float) -> CapsuleMesh:
	var c := CapsuleMesh.new()
	c.radius = r
	c.height = maxf(h, r * 2.0)
	c.radial_segments = 16
	c.rings = 6
	return c


static func _sphere(r: float, hemi: bool = false) -> SphereMesh:
	var s := SphereMesh.new()
	s.radius = r
	s.height = r * (1.0 if hemi else 2.0)
	s.is_hemisphere = hemi
	s.radial_segments = 20
	s.rings = 10
	return s


func build(p: FootballPlayer) -> void:
	_is_keeper = p.role == FootballPlayer.Role.GOALKEEPER
	var shirt := _mat(p.kit_primary, 0.62, 0.15)
	var shorts := _mat(p.kit_shorts, 0.6)
	var socks := _mat(p.kit_socks, 0.75)
	var skin := _mat(p.skin_tone, 0.55, 0.1)
	var hair := _mat(p.hair_color, 0.85)
	var boot := _mat(Color(0.06, 0.06, 0.08) if p.team_id == 0 else Color(0.95, 0.95, 0.98), 0.35)
	var glove := _mat(Color(0.95, 0.95, 0.2) if _is_keeper else p.skin_tone, 0.5)
	var dark := _mat(Color(0.05, 0.04, 0.04), 0.3)

	body = _pivot(self, Vector3.ZERO, "Body")
	# Pelvis / shorts
	var hips := _pivot(body, Vector3(0, 0.95, 0), "Hips")
	_part(hips, _capsule(0.155, 0.42), shorts, Vector3(0, 0.0, 0), Vector3(1.0, 0.75, 0.82), Vector3(0, 0, PI * 0.5))
	# Legs
	hip_l = _pivot(hips, Vector3(-0.1, -0.02, 0), "HipL")
	hip_r = _pivot(hips, Vector3(0.1, -0.02, 0), "HipR")
	for hip in [hip_l, hip_r]:
		var h: Node3D = hip
		_part(h, _capsule(0.1, 0.3), shorts, Vector3(0, -0.1, 0))
		_part(h, _capsule(0.082, 0.48), skin, Vector3(0, -0.22, 0))
		var knee := _pivot(h, Vector3(0, -0.45, 0), "Knee")
		_part(knee, _capsule(0.058, 0.2), skin, Vector3(0, -0.06, 0))
		_part(knee, _capsule(0.064, 0.36), socks, Vector3(0, -0.25, 0))
		var bootbox := BoxMesh.new()
		bootbox.size = Vector3(0.1, 0.075, 0.27)
		_part(knee, bootbox, boot, Vector3(0, -0.465, 0.05))
		if h == hip_l:
			knee_l = knee
		else:
			knee_r = knee
	# Torso
	spine = _pivot(body, Vector3(0, 1.0, 0), "Spine")
	_part(spine, _capsule(0.19, 0.62), shirt, Vector3(0, 0.27, 0), Vector3(1.16, 1.0, 0.74))
	_part(spine, _capsule(0.055, 0.14), skin, Vector3(0, 0.6, 0))
	head = _pivot(spine, Vector3(0, 0.64, 0), "Head")
	_part(head, _sphere(0.112), skin, Vector3(0, 0.1, 0), Vector3(0.95, 1.1, 1.0))
	_part(head, _sphere(0.122, true), hair, Vector3(0, 0.125, -0.012), Vector3(0.97, 0.9, 1.04))
	for sx in [-1.0, 1.0]:
		_part(head, _sphere(0.014), dark, Vector3(sx * 0.038, 0.115, 0.098))
		var brow := BoxMesh.new()
		brow.size = Vector3(0.035, 0.008, 0.01)
		_part(head, brow, hair, Vector3(sx * 0.04, 0.14, 0.104))
	_part(head, _sphere(0.02), skin, Vector3(0, 0.085, 0.112), Vector3(0.8, 1.0, 1.0))  # nose
	# Arms
	shoulder_l = _pivot(spine, Vector3(-0.235, 0.5, 0), "ShoulderL")
	shoulder_r = _pivot(spine, Vector3(0.235, 0.5, 0), "ShoulderR")
	for sh in [shoulder_l, shoulder_r]:
		var s: Node3D = sh
		_part(s, _capsule(0.068, 0.22), shirt, Vector3(0, -0.07, 0))
		_part(s, _capsule(0.05, 0.3), shirt if _is_keeper else skin, Vector3(0, -0.16, 0))
		var elbow := _pivot(s, Vector3(0, -0.29, 0), "Elbow")
		_part(elbow, _capsule(0.044, 0.28), shirt if _is_keeper else skin, Vector3(0, -0.12, 0))
		_part(elbow, _sphere(0.068 if _is_keeper else 0.05), glove, Vector3(0, -0.28, 0.0))
		if s == shoulder_l:
			elbow_l = elbow
		else:
			elbow_r = elbow
	# Shirt number on the back
	var num := Label3D.new()
	num.text = str(p.shirt_number)
	num.font_size = 72
	num.pixel_size = 0.0032
	num.outline_size = 10
	num.modulate = p.kit_shorts if p.kit_shorts.get_luminance() > 0.5 and p.kit_primary.get_luminance() < 0.6 else Color(0.06, 0.07, 0.12)
	num.outline_modulate = p.kit_primary.darkened(0.3)
	num.position = Vector3(0, 0.32, -0.15)
	num.rotation = Vector3(0, PI, 0)
	num.shaded = true
	spine.add_child(num)

	# Control ring + marker (shown for the user-controlled player).
	ring = MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.5
	torus.outer_radius = 0.62
	torus.rings = 32
	ring.mesh = torus
	var rmat := StandardMaterial3D.new()
	rmat.albedo_color = Color(0.78, 1.0, 0.24)
	rmat.emission_enabled = true
	rmat.emission = Color(0.78, 1.0, 0.24)
	rmat.emission_energy_multiplier = 1.6
	rmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring.material_override = rmat
	ring.scale = Vector3(1, 0.05, 1)
	ring.position = Vector3(0, 0.03, 0)
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring.visible = false
	add_child(ring)
	marker = Label3D.new()
	marker.text = "▼"
	marker.font_size = 64
	marker.pixel_size = 0.006
	marker.outline_size = 8
	marker.modulate = Color(0.78, 1.0, 0.24)
	marker.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	marker.no_depth_test = true
	marker.position = Vector3(0, 2.35, 0)
	marker.visible = false
	add_child(marker)
	for c in find_children("*", "MeshInstance3D", true, false):
		(c as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func set_controlled(on: bool, color: Color = Color(0.78, 1.0, 0.24)) -> void:
	if ring == null:
		return
	ring.visible = on
	marker.visible = on
	marker.modulate = color
	(ring.material_override as StandardMaterial3D).albedo_color = color
	(ring.material_override as StandardMaterial3D).emission = color


func on_touch() -> void:
	_touch_kick = 0.18
	_kick_foot = -_kick_foot


func animate(dt: float, p: FootballPlayer) -> void:
	if body == null:
		return
	var spd := p.velocity.length()
	var run := clampf(spd / 7.5, 0.0, 1.0)
	var stride := 1.15 + spd * 0.13
	phase = fposmod(phase + spd * dt / stride * TAU, TAU)
	var s := sin(phase)
	var leg_amp := 0.12 + 0.62 * run
	var arm_amp := 0.1 + 0.6 * run

	# Base pose: run cycle (or idle stance).
	var hl := -s * leg_amp
	var hr := s * leg_amp
	var kl := (0.12 + 1.0 * run) * maxf(0.0, sin(phase + 1.3)) + 0.06
	var kr := (0.12 + 1.0 * run) * maxf(0.0, sin(phase + 1.3 + PI)) + 0.06
	var sl := s * arm_amp
	var sr := -s * arm_amp
	var el := -0.35 - 0.8 * run
	var er := el
	var lean := 0.05 + 0.22 * run
	var bob := absf(cos(phase)) * 0.045 * run
	var roll := 0.0
	var tilt := 0.0
	var lift := p.jump_offset
	var arm_side_l := 0.08
	var arm_side_r := -0.08

	if _is_keeper and spd < 2.5 and p.action == FootballPlayer.Action.NONE and not p.is_holding_ball_in_hands():
		# Keeper "set" position: crouched, hands ready.
		kl = 0.55
		kr = 0.55
		hl = -0.35 + hl * 0.5
		hr = -0.35 + hr * 0.5
		lean = 0.32
		bob = -0.1
		sl = -0.7
		sr = -0.7
		el = -0.9
		er = -0.9
		arm_side_l = 0.35
		arm_side_r = -0.35

	if p.is_holding_ball_in_hands() and p.action != FootballPlayer.Action.THROW:
		sl = -1.15
		sr = -1.15
		el = -0.6
		er = -0.6
		arm_side_l = 0.25
		arm_side_r = -0.25

	# Dribble touch flick
	if _touch_kick > 0.0:
		_touch_kick -= dt
		var k := sin((1.0 - _touch_kick / 0.18) * PI) * 0.45
		if _kick_foot > 0.0:
			hr -= k
		else:
			hl -= k

	match p.action:
		FootballPlayer.Action.KICK:
			var ct := p.kick_contact_time
			var t := p.action_time
			var swing := 0.0
			var knee := 0.0
			if t < ct * 0.45:
				var u := t / (ct * 0.45)
				swing = lerpf(0.0, 0.85, u)
				knee = lerpf(0.1, 1.4, u)
			elif t < ct:
				var u2 := (t - ct * 0.45) / (ct * 0.55)
				swing = lerpf(0.85, -0.55, u2)
				knee = lerpf(1.4, 0.15, u2)
			else:
				var u3 := clampf((t - ct) / 0.28, 0.0, 1.0)
				swing = lerpf(-0.55, -1.25, minf(u3 * 2.0, 1.0)) * (1.0 - u3) + hr * u3
				knee = lerpf(0.15, 0.3, u3)
			hr = swing
			kr = knee
			hl = 0.15
			kl = 0.25
			sl = -0.6
			sr = 0.4
			arm_side_l = 0.55
			arm_side_r = -0.3
			lean = 0.18
		FootballPlayer.Action.TACKLE:
			var u4 := clampf(p.action_time / 0.25, 0.0, 1.0)
			hr = -1.15 * u4
			kr = 0.1
			hl = 0.4 * u4
			kl = 0.8 * u4
			lean = 0.35 * u4
			bob = -0.18 * u4
		FootballPlayer.Action.STUMBLE:
			var u5 := sin(clampf(p.action_time / p.action_duration, 0.0, 1.0) * PI)
			lean = 0.55 * u5
			sl = -0.9 * u5
			sr = -0.9 * u5
			bob = -0.15 * u5
		FootballPlayer.Action.DIVE, FootballPlayer.Action.GETUP:
			var t2 := clampf(p.action_time / maxf(p.action_duration, 0.01), 0.0, 1.0)
			var e := 1.0 - pow(1.0 - t2, 2.0)
			if p.action == FootballPlayer.Action.GETUP:
				e = 1.0 - smoothstep(0.35, 1.0, t2)
			var height_f := clampf(p.dive_height / 2.2, 0.0, 1.0)
			# Model local right is -X, so a positive Z-roll tips the body to its right.
			roll = p.dive_side * 1.35 * e
			lift = (0.25 + 0.55 * height_f) * sin(clampf(t2, 0.0, 1.0) * PI) * (1.0 if p.action == FootballPlayer.Action.DIVE else 0.0)
			sl = -2.9 * e
			sr = -2.9 * e
			el = -0.2
			er = -0.2
			hl = 0.2 * e
			hr = -0.3 * e
			kl = 0.4
			kr = 0.2
			lean = 0.0
		FootballPlayer.Action.SLIDE:
			# Lead leg out, body leaning back onto the grass.
			var u7 := clampf(p.action_time / 0.15, 0.0, 1.0)
			hr = -1.45 * u7
			kr = 0.05
			hl = -0.2 * u7
			kl = 1.6 * u7
			tilt = -1.05 * u7
			bob = -0.62 * u7
			lean = -0.25 * u7
			sl = 0.6 * u7
			sr = -0.5 * u7
			arm_side_l = 0.7
			arm_side_r = -0.7
		FootballPlayer.Action.HEADER:
			var u8 := clampf(p.action_time / 0.5, 0.0, 1.0)
			var arch := sin(u8 * PI)
			sl = -1.3 * arch
			sr = -1.3 * arch
			el = -0.5
			er = -0.5
			arm_side_l = 0.5
			arm_side_r = -0.5
			kl = 0.9 * arch
			kr = 0.9 * arch
			hl = -0.3 * arch
			hr = -0.3 * arch
			# Arch back, then snap the head through the ball.
			lean = lerpf(-0.35, 0.45, smoothstep(0.25, 0.55, u8)) * arch
		FootballPlayer.Action.THROW:
			var u6 := clampf(p.action_time / p.action_duration, 0.0, 1.0)
			sr = lerpf(1.2, -2.6, smoothstep(0.2, 0.6, u6))
			sl = -0.6
			lean = 0.2

	hip_l.rotation.x = hl
	hip_r.rotation.x = hr
	knee_l.rotation.x = kl
	knee_r.rotation.x = kr
	shoulder_l.rotation = Vector3(sl, 0, -arm_side_l)
	shoulder_r.rotation = Vector3(sr, 0, -arm_side_r)
	elbow_l.rotation.x = el
	elbow_r.rotation.x = er
	spine.rotation.x = lean
	body.position.y = bob + lift
	body.rotation.z = roll
	body.rotation.x = tilt
	if tilt != 0.0:
		body.position.z = sin(tilt) * 0.5
	if roll != 0.0:
		body.position.x = -sin(roll) * 0.9
		body.position.y += (1.0 - cos(roll)) * -0.55
	else:
		body.position.x = 0.0
	if tilt == 0.0:
		body.position.z = 0.0
	# Look at the ball a little.
	if p.ctx != null:
		var to_ball := p.ctx.ball.state.position - (p.position + Vector3(0, 1.7, 0))
		var local := p.global_transform.basis.inverse() * to_ball
		head.rotation.y = clampf(atan2(local.x, local.z), -0.9, 0.9)
		head.rotation.x = clampf(-atan2(local.y, Vector2(local.x, local.z).length()), -0.5, 0.6)
