extends TestBase

const DT := 1.0 / 360.0


func _run_until_distance(s: BallState, from: Vector3, dir: Vector3, dist: float) -> bool:
	var t := 0.0
	while (s.position - from).dot(dir) < dist and t < 15.0:
		BallPhysics.step(s, DT)
		t += DT
		if s.velocity.length() < 0.01:
			return false
	return true


func test_ground_pass_arrives_with_requested_pace() -> void:
	for d in [10.0, 20.0, 35.0]:
		for arrive in [3.0, 6.0]:
			var from := Vector3(0, BallPhysics.RADIUS, 0)
			var to := Vector3(d, 0, 0)
			var r := KickSolver.ground_pass(from, to, arrive)
			var s := BallState.new()
			s.set_state(from, r.velocity, r.spin)
			var reached := _run_until_distance(s, from, Vector3(1, 0, 0), d)
			check(reached, "pass reaches %.0f m" % d)
			near(s.velocity.length(), arrive, 0.35, "arrival speed at %.0f m" % d)
	done()


func test_lofted_pass_lands_on_target() -> void:
	for d in [20.0, 35.0, 50.0]:
		var from := Vector3(0, BallPhysics.RADIUS, 0)
		var to := Vector3(d * 0.8, 0, d * 0.6)
		var r := KickSolver.lofted(from, to, deg_to_rad(35.0), 8.0)
		var s := BallState.new()
		s.set_state(from, r.velocity, r.spin)
		var t := 0.0
		while t < 8.0:
			var f := BallPhysics.step(s, DT)
			t += DT
			if f & BallPhysics.HIT_GROUND:
				break
		var err := Vector2(s.position.x - to.x, s.position.z - to.z).length()
		check(err < 1.2, "lofted %.0f m lands within 1.2 m (err %.2f)" % [d, err])
	done()


func test_driven_shot_hits_target_point() -> void:
	var cases := [
		[Vector3(30, 0.11, 5), Vector3(52.5, 0.6, -3.0), 26.0, 0.0, 9.0],
		[Vector3(36, 0.11, -12), Vector3(52.5, 2.0, 2.8), 30.0, 0.0, 9.0],
		[Vector3(32, 0.11, 10), Vector3(52.5, 1.4, -3.1), 22.0, -45.0, 4.0],  # curler
		[Vector3(25, 0.11, -15), Vector3(52.5, 1.6, 3.0), 27.0, 50.0, 4.0]  # 33 m curler needs real pace,
	]
	for c in cases:
		var from: Vector3 = c[0]
		var target: Vector3 = c[1]
		var r := KickSolver.driven(from, target, c[2], c[3], c[4])
		var axis := Vector3(target.x - from.x, 0, target.z - from.z).normalized()
		var hit := KickSolver._crossing(from, r.velocity, r.spin, target, axis)
		check(not hit.is_empty(), "shot reaches the target plane")
		if not hit.is_empty():
			var p: Vector3 = hit[0]
			check(p.distance_to(target) < 0.3, "shot from %s passes within 0.3 m of %s (err %.2f)" % [from, target, p.distance_to(target)])
		near(r.velocity.length(), c[2], 0.01, "launch speed preserved")
	done()


func test_live_physics_matches_solver_at_game_rate() -> void:
	# The live ball runs at 120 Hz x 3 substeps; the solver at 60 Hz.
	var from := Vector3(34, 0.11, -6)
	var target := Vector3(52.5, 1.2, 2.5)
	var r := KickSolver.driven(from, target, 27.0, -30.0, 6.0)
	var s := BallState.new()
	s.set_state(from, r.velocity, r.spin)
	while s.position.x < target.x:
		BallPhysics.step(s, 1.0 / 360.0)
	check(Vector2(s.position.y - target.y, s.position.z - target.z).length() < 0.35, "live shot within 0.35 m of solved target")
	done()


func test_execution_error_scales_with_skill() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var spread_good := 0.0
	var spread_bad := 0.0
	for i in 200:
		var a := KickSolver.Result.new()
		a.velocity = Vector3(20, 0, 0)
		KickSolver.apply_error(a, 0.01, 0.01, rng)
		spread_good += absf(atan2(a.velocity.z, a.velocity.x))
		var b := KickSolver.Result.new()
		b.velocity = Vector3(20, 0, 0)
		KickSolver.apply_error(b, 0.07, 0.07, rng)
		spread_bad += absf(atan2(b.velocity.z, b.velocity.x))
	check(spread_bad > spread_good * 3.0, "larger sigma gives larger spread")
	done()
