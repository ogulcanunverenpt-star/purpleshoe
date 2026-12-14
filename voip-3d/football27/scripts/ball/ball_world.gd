class_name BallWorld
extends RefCounted
## Collision geometry the ball interacts with besides the ground:
## goal frames (capsule segments), nets and advertising boards (finite panels),
## and per-tick dynamic capsules for player bodies.


class Segment:
	extends RefCounted
	var a: Vector3
	var b: Vector3
	var radius: float
	var restitution: float
	var friction_keep: float
	var flag: int
	var velocity := Vector3.ZERO
	var owner: Object = null

	func _init(pa: Vector3, pb: Vector3, r: float, e: float, keep: float, f: int) -> void:
		a = pa
		b = pb
		radius = r
		restitution = e
		friction_keep = keep
		flag = f


class NetPanel:
	extends RefCounted
	var centre: Vector3
	var normal: Vector3
	var u: Vector3
	var v: Vector3
	var half_u: float
	var half_v: float
	var restitution: float
	var friction_keep: float
	var flag: int

	func _init(c: Vector3, n: Vector3, pu: Vector3, hu: float, pv: Vector3, hv: float, e: float, keep: float, f: int) -> void:
		centre = c
		normal = n.normalized()
		u = pu.normalized()
		v = pv.normalized()
		half_u = hu
		half_v = hv
		restitution = e
		friction_keep = keep
		flag = f


var segments: Array = []
var panels: Array = []
## Rebuilt by the simulation every tick (player bodies).
var dynamic_segments: Array = []


static func create_stadium() -> BallWorld:
	var w := BallWorld.new()
	for side in [-1, 1]:
		w.add_goal(side)
	w.add_boards()
	return w


func add_goal(side: int) -> void:
	var r := FieldDims.POST_RADIUS
	var gh := FieldDims.GOAL_HEIGHT
	var gw := FieldDims.GOAL_WIDTH
	var gd := FieldDims.GOAL_DEPTH
	var hl := FieldDims.HALF_LENGTH
	var top := gh + r
	for post in [-1, 1]:
		var base := FieldDims.post_base(side, post)
		segments.append(Segment.new(base, base + Vector3(0, top, 0), r, 0.68, 0.85, BallPhysics.HIT_POST))
	var left := FieldDims.post_base(side, -1) + Vector3(0, top, 0)
	var right := FieldDims.post_base(side, 1) + Vector3(0, top, 0)
	segments.append(Segment.new(left, right, r, 0.68, 0.85, BallPhysics.HIT_POST))

	var back_x := side * (hl + gd)
	var mid_x := side * (hl + gd * 0.5)
	var half_gw := gw * 0.5 + r
	# Back net
	panels.append(NetPanel.new(Vector3(back_x, gh * 0.5, 0), Vector3(side, 0, 0),
		Vector3(0, 0, 1), half_gw, Vector3.UP, gh * 0.5, 0.04, 0.35, BallPhysics.HIT_NET))
	# Side nets
	for post in [-1, 1]:
		panels.append(NetPanel.new(Vector3(mid_x, gh * 0.5, post * half_gw), Vector3(0, 0, 1),
			Vector3(1, 0, 0), gd * 0.5, Vector3.UP, gh * 0.5, 0.10, 0.45, BallPhysics.HIT_NET))
	# Roof net
	panels.append(NetPanel.new(Vector3(mid_x, gh, 0), Vector3.UP,
		Vector3(1, 0, 0), gd * 0.5, Vector3(0, 0, 1), half_gw, 0.12, 0.5, BallPhysics.HIT_NET))


func add_boards() -> void:
	var bx := FieldDims.HALF_LENGTH + FieldDims.BOARD_OFFSET
	var bz := FieldDims.HALF_WIDTH + FieldDims.BOARD_OFFSET
	var h := 0.5
	for s in [-1, 1]:
		panels.append(NetPanel.new(Vector3(s * bx, h, 0), Vector3(1, 0, 0),
			Vector3(0, 0, 1), bz, Vector3.UP, h, 0.45, 0.8, BallPhysics.HIT_BOARD))
		panels.append(NetPanel.new(Vector3(0, h, s * bz), Vector3(0, 0, 1),
			Vector3(1, 0, 0), bx, Vector3.UP, h, 0.45, 0.8, BallPhysics.HIT_BOARD))


func collide(s: BallState, prev: Vector3) -> int:
	var flags := 0
	for seg: Segment in segments:
		flags |= _collide_segment(s, seg)
	for seg: Segment in dynamic_segments:
		flags |= _collide_segment(s, seg)
	for p: NetPanel in panels:
		flags |= _collide_panel(s, p, prev)
	return flags


static func _collide_segment(s: BallState, seg: Segment) -> int:
	var ab := seg.b - seg.a
	var len2 := ab.length_squared()
	var t := 0.0
	if len2 > 1e-9:
		t = clampf((s.position - seg.a).dot(ab) / len2, 0.0, 1.0)
	var q := seg.a + ab * t
	var d := s.position - q
	var min_d := BallPhysics.RADIUS + seg.radius
	var dist2 := d.length_squared()
	if dist2 >= min_d * min_d or dist2 < 1e-12:
		return 0
	var dist := sqrt(dist2)
	var n := d / dist
	s.position = q + n * min_d
	var rel := s.velocity - seg.velocity
	var vn := rel.dot(n)
	if vn >= 0.0:
		return 0
	var vt := rel - n * vn
	s.velocity = vt * seg.friction_keep - n * (vn * seg.restitution) + seg.velocity
	s.spin *= 0.6
	s.last_contact = seg.owner
	return seg.flag


static func _collide_panel(s: BallState, p: NetPanel, prev: Vector3) -> int:
	var r := BallPhysics.RADIUS
	var d := (s.position - p.centre).dot(p.normal)
	var d_prev := (prev - p.centre).dot(p.normal)
	var crossed := d * d_prev < 0.0
	if not crossed and absf(d) >= r:
		return 0
	var rel := s.position - p.centre
	if absf(rel.dot(p.u)) > p.half_u + r * 0.5 or absf(rel.dot(p.v)) > p.half_v + r * 0.5:
		return 0
	var side := signf(d_prev)
	if side == 0.0:
		side = 1.0 if d >= 0.0 else -1.0
	s.position += p.normal * (side * r - d)
	var vn := s.velocity.dot(p.normal)
	if vn * side >= 0.0:
		return 0
	var vt := s.velocity - p.normal * vn
	s.velocity = vt * p.friction_keep - p.normal * (vn * p.restitution)
	s.spin *= 0.5
	return p.flag
