extends TestBase

const DT := 1.0 / 360.0


func test_free_fall_time() -> void:
	var s := BallState.new()
	s.set_state(Vector3(0, 10.0 + BallPhysics.RADIUS, 0))
	var t := 0.0
	while s.position.y > BallPhysics.RADIUS + 0.001 and t < 5.0:
		BallPhysics.step(s, DT)
		t += DT
	# Vacuum: sqrt(2h/g) = 1.428 s; drag at <14 m/s adds ~1-3 %.
	between(t, 1.42, 1.48, "10 m drop time")
	done()


func test_bounce_restitution() -> void:
	var s := BallState.new()
	s.set_state(Vector3(0, 2.0, 0))
	var peak := 0.0
	var bounced := false
	for i in int(2.0 / DT):
		var f := BallPhysics.step(s, DT)
		if f & BallPhysics.HIT_GROUND:
			bounced = true
		if bounced:
			peak = maxf(peak, s.position.y)
	check(bounced, "ball bounced")
	var ratio := (peak - BallPhysics.RADIUS) / (2.0 - BallPhysics.RADIUS)
	between(ratio, 0.3, 0.55, "rebound height ratio (grass)")
	done()


func test_drag_slows_ball() -> void:
	var s := BallState.new()
	s.set_state(Vector3(0, 50, 0), Vector3(30, 0, 0))
	simulate(s, 1.0, DT)
	var hs := Vector2(s.velocity.x, s.velocity.z).length()
	between(hs, 30.0 * 0.65, 30.0 * 0.85, "horizontal speed after 1 s at 30 m/s")
	done()


func test_magnus_curve_direction_and_size() -> void:
	var s := BallState.new()
	# Positive spin about +Y should curl to the ball's left: for +X travel that is -Z.
	s.set_state(Vector3(0, 30, 0), Vector3(25, 0, 0), Vector3(0, 50, 0))
	while s.position.x < 20.0:
		BallPhysics.step(s, DT)
	check(s.position.z < 0.0, "curls to the left with +Y spin")
	between(-s.position.z, 1.0, 5.0, "lateral bend over 20 m with 50 rad/s")
	done()


func test_topspin_dips_backspin_floats() -> void:
	var top := BallState.new()
	top.set_state(Vector3(0, 30, 0), Vector3(25, 0, 0), BallPhysics.rolling_spin(Vector3(25, 0, 0)).normalized() * 40.0)
	var back := BallState.new()
	back.set_state(Vector3(0, 30, 0), Vector3(25, 0, 0), -BallPhysics.rolling_spin(Vector3(25, 0, 0)).normalized() * 40.0)
	simulate(top, 0.8, DT)
	simulate(back, 0.8, DT)
	check(top.position.y < back.position.y - 0.5, "topspin drops faster than backspin (%.2f vs %.2f)" % [top.position.y, back.position.y])
	done()


func test_sliding_ball_starts_rolling() -> void:
	var s := BallState.new()
	s.set_state(Vector3(0, BallPhysics.RADIUS, 0), Vector3(8, 0, 0), Vector3.ZERO)
	simulate(s, 1.5, DT)
	var slip := Vector3(s.velocity.x, 0, s.velocity.z) + s.spin.cross(Vector3(0, -BallPhysics.RADIUS, 0))
	check(slip.length() < 0.3, "contact slip removed (%.3f)" % slip.length())
	between(s.velocity.x, 3.0, 5.2, "speed after skid -> roll transition (40 %% loss for a shell)")
	done()


func test_rolling_ball_stops_and_matches_1d_model() -> void:
	for v0 in [6.0, 12.0, 20.0]:
		var s := BallState.new()
		var vel := Vector3(v0, 0, 0)
		s.set_state(Vector3(0, BallPhysics.RADIUS, 0), vel, BallPhysics.rolling_spin(vel))
		var t := 0.0
		while s.velocity.length() > 0.0 and t < 60.0:
			BallPhysics.step(s, 1.0 / 120.0)
			t += 1.0 / 120.0
		var d1 := BallPhysics.roll_distance(v0, 0.0, 1.0 / 120.0)
		check(t < 60.0, "ball stops (v0=%.0f)" % v0)
		near(s.position.x, d1, d1 * 0.02 + 0.05, "3D roll distance == 1D model (v0=%.0f)" % v0)
	done()


func test_roll_distances_are_realistic() -> void:
	# FIFA ball-roll test territory: ~3.4 m/s roll should travel 4-10 m.
	between(BallPhysics.roll_distance(3.4), 4.0, 10.0, "low-speed roll distance")
	between(BallPhysics.roll_distance(15.0), 35.0, 75.0, "15 m/s pass roll-out distance")
	done()


func test_post_reflects_ball() -> void:
	var w := BallWorld.create_stadium()
	var post := FieldDims.post_base(1, 1)
	var s := BallState.new()
	s.set_state(Vector3(post.x - 5.0, 1.0, post.z), Vector3(20, 0, 0))
	var flags := simulate(s, 0.5, DT, w)
	check(flags & BallPhysics.HIT_POST != 0, "post contact flagged")
	check(s.velocity.x < 0.0, "ball rebounds off the post")
	done()


func test_net_keeps_ball_in_goal() -> void:
	var w := BallWorld.create_stadium()
	var s := BallState.new()
	s.set_state(Vector3(FieldDims.HALF_LENGTH - 10.0, 1.2, 1.0), Vector3(30, 0.5, 0))
	var flags := simulate(s, 3.0, DT, w)
	check(flags & BallPhysics.HIT_NET != 0, "net contact flagged")
	check(FieldDims.is_goal(s.position, BallPhysics.RADIUS, 1), "ball stays inside the goal (x=%.2f)" % s.position.x)
	done()


func test_side_netting_from_outside() -> void:
	var w := BallWorld.create_stadium()
	var s := BallState.new()
	var z := FieldDims.GOAL_WIDTH * 0.5 + 0.6
	s.set_state(Vector3(FieldDims.HALF_LENGTH + 1.0, 1.0, z + 3.0), Vector3(0, 0, -15))
	simulate(s, 0.5, DT, w)
	check(s.position.z > FieldDims.GOAL_WIDTH * 0.5, "side netting stops ball entering from outside")
	done()


func test_determinism() -> void:
	var a := BallState.new()
	var b := BallState.new()
	a.set_state(Vector3(0, 0.11, 0), Vector3(18, 7, 3), Vector3(5, 30, -2))
	b.set_state(Vector3(0, 0.11, 0), Vector3(18, 7, 3), Vector3(5, 30, -2))
	var w := BallWorld.create_stadium()
	simulate(a, 4.0, DT, w)
	simulate(b, 4.0, DT, w)
	check(a.position == b.position and a.velocity == b.velocity, "identical inputs give identical results")
	done()
