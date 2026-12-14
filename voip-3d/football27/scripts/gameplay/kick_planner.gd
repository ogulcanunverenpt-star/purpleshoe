class_name KickPlanner
extends RefCounted
## Turns a KickRequest (intent) into a ball launch (velocity + spin) for a given
## kicker at the moment of contact: chooses the receiver / aim point, calls the
## physics solvers, then applies attribute-driven execution error.


static func select_receiver(kicker: FootballPlayer, dir: Vector3, ctx: SimContext, through: bool) -> FootballPlayer:
	var aim := dir
	var cone := 1.1
	if aim.length() < 0.2:
		aim = kicker.facing
		cone = 1.7
	aim = Vector3(aim.x, 0, aim.z).normalized()
	var best: FootballPlayer = null
	var best_score := INF
	for mate in ctx.teammates_of(kicker):
		var to := mate.position - kicker.position
		to.y = 0.0
		var d := to.length()
		if d < 3.0 or d > 60.0:
			continue
		var ang := aim.angle_to(to)
		if ang > cone:
			continue
		var score := ang * 2.2 + d / 35.0
		if through:
			score -= clampf(mate.velocity.dot(Vector3(ctx.attack_side(kicker.team_id), 0, 0)) / 8.0, 0.0, 0.5)
		if score < best_score:
			best_score = score
			best = mate
	return best


## Point in the goal mouth the kicker is aiming at.
static func shot_target(kicker: FootballPlayer, req: KickRequest, ctx: SimContext) -> Vector3:
	var side := ctx.attack_side(kicker.team_id)
	var goal_x := side * FieldDims.HALF_LENGTH
	var max_z := FieldDims.GOAL_WIDTH * 0.5 - 0.4
	var p := ctx.ball.state.position
	var z := 0.0
	var dir := req.direction
	if req.has_target_point:
		return req.target_point
	if dir.length() > 0.3 and dir.x * side > 0.15:
		var t := (goal_x - p.x) / dir.x
		z = clampf(p.z + dir.z * t, -max_z, max_z)
	else:
		var keeper := ctx.goalkeeper_defending(side)
		var kz := keeper.position.z if keeper != null else 0.0
		var gap_neg := kz + FieldDims.GOAL_WIDTH * 0.5
		var gap_pos := FieldDims.GOAL_WIDTH * 0.5 - kz
		# No aim input: pick the bigger gap, a safe margin inside the post.
		var safe := FieldDims.GOAL_WIDTH * 0.5 - 0.8
		z = safe if gap_pos >= gap_neg else -safe
	var height := 0.35 + req.power * req.power * 1.35
	if req.kind == KickRequest.Kind.FINESSE_SHOT:
		height = 0.9 + req.power * 0.7
	return Vector3(goal_x, minf(height, FieldDims.GOAL_HEIGHT - 0.35), z)


## Best cross target: a team-mate attacking the box, else the far-post zone.
static func cross_target(kicker: FootballPlayer, ctx: SimContext) -> Vector3:
	var side := ctx.attack_side(kicker.team_id)
	var from := ctx.ball.state.position
	var best: FootballPlayer = null
	var best_score := INF
	for mate in ctx.teammates_of(kicker):
		if mate.role == FootballPlayer.Role.GOALKEEPER:
			continue
		if not FieldDims.is_inside_penalty_area(mate.position, side):
			continue
		var d_goal := (mate.position - FieldDims.goal_centre(side)).length()
		var score := d_goal * 0.4 - minf(ctx.nearest_opponent_distance(mate), 4.0)
		if score < best_score:
			best_score = score
			best = mate
	if best != null:
		var t := best.position + best.velocity * 1.1
		t.x = side * minf(side * t.x, FieldDims.HALF_LENGTH - 4.0)
		return t
	var far_z := -signf(from.z) * 2.5 if absf(from.z) > 1.0 else 0.0
	return Vector3(side * (FieldDims.HALF_LENGTH - 8.0), 0, far_z)


## Headed ball: limited pace, aimed with the neck muscles — less accurate.
static func _plan_header(kicker: FootballPlayer, req: KickRequest, ctx: SimContext) -> KickSolver.Result:
	var a := kicker.attributes
	var from := ctx.ball.state.position
	var side := ctx.attack_side(kicker.team_id)
	var hq := PlayerAttributes.n(a.heading)
	var incoming := ctx.ball.state.velocity.length()
	var speed := lerpf(7.0, 13.0, req.power) * (0.8 + 0.35 * hq) + incoming * 0.25
	var target: Vector3
	var res: KickSolver.Result
	if req.is_shot():
		target = shot_target(kicker, req, ctx)
		target.y = clampf(0.35 + req.power * 0.9, 0.3, 1.9)
		speed = maxf(speed, 10.0 + Vector2(target.x - from.x, target.z - from.z).length() * 0.35)
		res = KickSolver.driven(from, target, speed, 0.0, 2.0)
	elif req.kind == KickRequest.Kind.CLEARANCE or req.kind == KickRequest.Kind.LOB_PASS:
		var dir := req.direction if req.direction.length() > 0.2 else Vector3(side, 0, -signf(from.z) * 0.5)
		dir = Vector3(dir.x, 0, dir.z).normalized()
		res = KickSolver.Result.new()
		res.velocity = dir * speed * 1.15 * cos(0.55) + Vector3.UP * speed * 1.15 * sin(0.55)
		res.spin = dir.cross(Vector3.UP) * 6.0
		target = from + dir * 15.0
	else:
		var mate: FootballPlayer = req.target_player as FootballPlayer
		if mate == null:
			mate = select_receiver(kicker, req.direction, ctx, false)
		if mate != null:
			target = mate.position + mate.velocity * 0.6
		else:
			var dir2 := req.direction if req.direction.length() > 0.2 else kicker.facing
			target = from + Vector3(dir2.x, 0, dir2.z).normalized() * 10.0
		target = FieldDims.clamp_to_pitch(target, 0.5)
		target.y = BallPhysics.RADIUS
		var dist := Vector2(target.x - from.x, target.z - from.z).length()
		res = KickSolver.driven(from, target, clampf(4.0 + dist * 0.55, 5.0, speed), 0.0, 0.0)
	var sigma := lerpf(0.11, 0.025, hq) * (0.8 + 0.4 * req.power)
	sigma *= 1.0 + 0.5 * clampf(1.0 - ctx.nearest_opponent_distance(kicker) / 2.0, 0.0, 1.0)
	KickSolver.apply_error(res, sigma, sigma, ctx.rng, 0.0)
	return res


## True when the ball is on the side of the player's weaker foot.
static func uses_weak_foot(kicker: FootballPlayer, ball_pos: Vector3) -> bool:
	var right := kicker.facing.cross(Vector3.UP)   # player's right-hand side
	var on_right := right.dot(ball_pos - kicker.position) >= 0.0
	return on_right == kicker.attributes.left_footed


static func plan(kicker: FootballPlayer, req: KickRequest, ctx: SimContext) -> KickSolver.Result:
	var a := kicker.attributes
	var from := ctx.ball.state.position
	var side := ctx.attack_side(kicker.team_id)
	if kicker.action == FootballPlayer.Action.HEADER:
		return _plan_header(kicker, req, ctx)
	var res: KickSolver.Result
	var skill := a.short_passing
	var aim_dir := Vector3.ZERO
	var pitch_bias := 0.0
	# Outfield throw-in: two-handed overhead throw, a looping ball.
	if req.kind == KickRequest.Kind.THROW and kicker.role == FootballPlayer.Role.OUTFIELD:
		var tm: FootballPlayer = req.target_player as FootballPlayer
		var tt: Vector3
		if req.has_target_point:
			tt = req.target_point
		elif tm != null:
			tt = tm.position + tm.velocity * 0.8
		else:
			var td := req.direction if req.direction.length() > 0.2 else kicker.facing
			tt = from + Vector3(td.x, 0, td.z).normalized() * lerpf(6.0, 22.0, req.power)
		var flat := Vector2(tt.x - from.x, tt.z - from.z)
		if flat.length() > 24.0:
			tt = from + Vector3(flat.x, 0, flat.y).normalized() * 24.0
		tt = FieldDims.clamp_to_pitch(tt, 0.5)
		var tr := KickSolver.lofted(from, tt, deg_to_rad(24.0), 2.0)
		KickSolver.apply_error(tr, 0.03, 0.03, ctx.rng, 0.0)
		return tr
	match req.kind:
		KickRequest.Kind.GROUND_PASS, KickRequest.Kind.THROUGH_PASS, KickRequest.Kind.THROW:
			var through := req.kind == KickRequest.Kind.THROUGH_PASS
			var mate: FootballPlayer = req.target_player as FootballPlayer
			if mate == null and not req.has_target_point:
				mate = select_receiver(kicker, req.direction, ctx, through)
				req.target_player = mate
			var target: Vector3
			var arrive := 2.0
			if req.has_target_point:
				target = req.target_point
				arrive = lerpf(2.5, 6.0, req.power)
			elif mate != null:
				var d0 := (mate.position - from).length()
				var travel := d0 / 15.0
				target = mate.position + mate.velocity * travel
				if through:
					var run := mate.velocity
					run.y = 0.0
					var forward := Vector3(side, 0, 0)
					run = (run.normalized() * 0.6 + forward * 0.4).normalized() if run.length() > 1.5 else forward
					target += run * lerpf(5.0, 13.0, req.power)
					arrive = 3.5
				else:
					arrive = clampf(3.5 + d0 * 0.12, 4.0, 8.5) * lerpf(0.8, 1.25, req.power)
			else:
				var dir := req.direction if req.direction.length() > 0.2 else kicker.facing
				target = from + Vector3(dir.x, 0, dir.z).normalized() * lerpf(8.0, 38.0, req.power)
			target = FieldDims.clamp_to_pitch(target, 0.5)
			res = KickSolver.ground_pass(from, target, arrive)
			aim_dir = (target - from)
			skill = a.short_passing if (target - from).length() < 30.0 else a.long_passing
		KickRequest.Kind.LOB_PASS, KickRequest.Kind.CLEARANCE:
			var target2: Vector3
			if req.kind == KickRequest.Kind.CLEARANCE:
				target2 = from + Vector3(side * lerpf(30.0, 50.0, req.power), 0, -from.z * 0.4)
			elif req.has_target_point:
				target2 = req.target_point
			else:
				var mate2: FootballPlayer = req.target_player as FootballPlayer
				if mate2 == null:
					mate2 = select_receiver(kicker, req.direction, ctx, true)
					req.target_player = mate2
				if mate2 != null:
					target2 = mate2.position + mate2.velocity * 1.6
				else:
					var dir2 := req.direction if req.direction.length() > 0.2 else kicker.facing
					target2 = from + Vector3(dir2.x, 0, dir2.z).normalized() * lerpf(15.0, 50.0, req.power)
			target2 = FieldDims.clamp_to_pitch(target2, 0.5)
			var angle := deg_to_rad(lerpf(26.0, 40.0, req.power) if req.kind == KickRequest.Kind.LOB_PASS else 38.0)
			res = KickSolver.lofted(from, target2, angle, 10.0)
			aim_dir = target2 - from
			skill = a.long_passing
			if kicker.role == FootballPlayer.Role.GOALKEEPER:
				skill = a.gk_kicking
		KickRequest.Kind.CROSS:
			var ct := req.target_point if req.has_target_point else cross_target(kicker, ctx)
			ct = FieldDims.clamp_to_pitch(ct, 0.5)
			# Whipped delivery: flatter and faster with more power.
			res = KickSolver.lofted(from, ct, deg_to_rad(lerpf(30.0, 19.0, req.power)), 5.0)
			aim_dir = ct - from
			skill = a.crossing
		KickRequest.Kind.CHIP_SHOT:
			var gt := shot_target(kicker, req, ctx)
			# Land just over the line so the ball drops under the bar behind the keeper.
			var land := Vector3(side * (FieldDims.HALF_LENGTH + 0.9), 0.0, gt.z * 0.85)
			var chip_d := Vector2(land.x - from.x, land.z - from.z).length()
			var chip_angle := deg_to_rad(clampf(62.0 - chip_d * 0.9, 38.0, 56.0))
			res = KickSolver.lofted(from, land, chip_angle, 14.0)
			aim_dir = land - from
			skill = int((a.finishing + a.curve) / 2.0)
		KickRequest.Kind.SHOT, KickRequest.Kind.FINESSE_SHOT:
			var t := shot_target(kicker, req, ctx)
			var finesse := req.kind == KickRequest.Kind.FINESSE_SHOT
			var speed := lerpf(15.0, 33.0, req.power) * (0.82 + 0.18 * PlayerAttributes.n(a.shot_power))
			var side_spin := 0.0
			var top := 9.0
			if finesse:
				speed *= 0.8
				# Curl back in toward the middle of the goal from outside the target.
				var lateral := (t - from).normalized().cross(Vector3.UP)
				var toward_centre := signf((Vector3(t.x, 0, 0) - t).dot(lateral))
				if toward_centre == 0.0:
					toward_centre = 1.0
				# positive side spin curls to the ball's left (-lateral)
				side_spin = -toward_centre * lerpf(30.0, 55.0, PlayerAttributes.n(a.curve))
				top = 4.0
			# Distance shots need enough pace to arrive (avoid loopy, unrealistic solutions).
			var flat_d := Vector2(t.x - from.x, t.z - from.z).length()
			if finesse:
				skill = int((a.shot_skill(flat_d) + a.curve) / 2.0)
			else:
				skill = a.shot_skill(flat_d)
			speed = maxf(speed, 11.0 + flat_d * 0.48)
			res = KickSolver.driven(from, t, speed, side_spin, top)
			aim_dir = t - from
			if req.power > 0.88:
				pitch_bias = (req.power - 0.88) * 0.55 * (1.0 - 0.5 * PlayerAttributes.n(a.finishing))
		KickRequest.Kind.KNOCK_ON:
			var dir3 := req.direction if req.direction.length() > 0.2 else kicker.facing
			dir3 = Vector3(dir3.x, 0, dir3.z).normalized()
			var target3 := from + dir3 * lerpf(5.0, 11.0, req.power)
			res = KickSolver.ground_pass(from, FieldDims.clamp_to_pitch(target3, 0.3), kicker.velocity.length() * 0.45)
			aim_dir = dir3
			skill = a.dribbling
		_:
			res = KickSolver.ground_pass(from, from + kicker.facing * 10.0, 2.0)
			aim_dir = kicker.facing

	# ---- execution error -------------------------------------------------
	var sigma := lerpf(0.075, 0.010, PlayerAttributes.n(skill))
	sigma *= 0.65 + 0.9 * req.power * req.power
	sigma *= 1.0 + 0.35 * clampf(kicker.velocity.length() / maxf(a.sprint_speed(), 0.1), 0.0, 1.0)
	var flat_aim := Vector3(aim_dir.x, 0, aim_dir.z)
	if flat_aim.length() > 0.01:
		var awk := kicker.facing.angle_to(flat_aim.normalized()) / PI
		sigma *= 1.0 + 1.2 * awk
	sigma *= 1.0 + 1.5 * clampf((from.y - BallPhysics.RADIUS) / 0.6, 0.0, 1.0)
	var opp_d := ctx.nearest_opponent_distance(kicker)
	sigma *= 1.0 + 0.5 * clampf(1.0 - opp_d / 3.0, 0.0, 1.0) * a.pressure_factor()
	# Weaker foot: the foot on the ball's side strikes it.
	if kicker.role == FootballPlayer.Role.OUTFIELD and req.kind != KickRequest.Kind.THROW and uses_weak_foot(kicker, from):
		sigma *= a.weak_foot_factor()
	if req.kind == KickRequest.Kind.KNOCK_ON:
		sigma *= 0.6
	# Fatigue costs precision.
	sigma *= 1.0 + 0.5 * clampf(1.0 - kicker.stamina / 0.4, 0.0, 1.0)
	KickSolver.apply_error(res, sigma, sigma * 0.8, ctx.rng, pitch_bias)
	return res
