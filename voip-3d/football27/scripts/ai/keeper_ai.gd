class_name KeeperAI
extends PlayerController
## Goalkeeper brain:
##  * Angle play: stands on the ball-goal bisector, deeper/shallower with range.
##  * Reacts to every strike after his reaction time, predicts where the ball
##    crosses his plane with the real ball physics and either sets, shuffles or
##    dives (dive reach and speed from attributes).
##  * Catches or parries depending on ball speed vs. handling.
##  * Rushes out to smother 1v1s and claims loose balls in his box.
##  * Rushes out to smother 1v1s and claims loose balls in his box.
##  * Sweeper-keeper: stands higher behind a high line and races out (feet,
##    outside the box) for balls played in behind.
##  * Comes for crosses he can reach first (catch, or punch when contested).
##  * Parries hard shots wide, away from the middle.
##  * Distributes to suit the team's style: quick throws on the counter, short
##    rolls to free defenders in possession play, long kicks when pressed.
## Difficulty (AIProfile) changes only his reaction and positional reading;
## reach and handling come from his attributes.

var return_target: FootballPlayer = null
## Training-drill difficulty: scales reaction and dive commitment only.
var skill_scale := 1.0
var brain: TeamBrain = null
var profile: AIProfile = null

var _last_serial := -1
var _react_left := 0.0
var _planned := true
var _shuffle_to := Vector3.ZERO
var _has_shuffle := false
var _parry_cd := 0.0
var _restart_wait := -1.0
var _punch := false
var _rush := false


func update(p: FootballPlayer, ctx: SimContext, dt: float) -> void:
	_parry_cd = maxf(0.0, _parry_cd - dt)
	look_at_ball(p, ctx)
	var own_side := -ctx.attack_side(p.team_id)
	var goal := FieldDims.goal_centre(own_side)

	var rules := ctx.rules
	if rules != null and not rules.is_live():
		_dead_ball(p, ctx, dt)
		return
	_restart_wait = -1.0
	if p.is_holding_ball_in_hands():
		p.ai_state = "DISTRIBUTE"
		_distribute(p, ctx)
		return
	if p.has_ball():
		# Ball at his feet outside the box (after sweeping): move it on.
		p.ai_state = "SWEEP"
		_feet(p, ctx)
		return
	if p.is_diving():
		p.move_intent = Vector3.ZERO
		_try_handle(p, ctx)
		return

	if ctx.ball.kick_serial != _last_serial:
		_last_serial = ctx.ball.kick_serial
		_react_left = p.attributes.reaction_time() / skill_scale * (profile.keeper_reaction if profile != null else 1.0)
		_planned = false
		_has_shuffle = false
	if _react_left > 0.0:
		_react_left -= dt
	elif not _planned:
		_planned = true
		_plan_save(p, ctx, own_side)

	_try_handle(p, ctx)
	if p.is_diving():
		return

	if _has_shuffle:
		steer_to(p, _shuffle_to, 0.08, 0.5)
		if (_shuffle_to - p.position).length() < 0.1:
			_has_shuffle = false
		return

	var b := ctx.ball.ground_position()
	var holder := ctx.possession.holder
	_rush = false
	# 1v1: close the angle and stay big; smother only a heavy touch.
	if holder != null and holder.team_id != p.team_id:
		var hd := (holder.position - goal).length()
		if hd < 16.0 and FieldDims.is_inside_penalty_area(holder.position, own_side):
			var to_goal := (goal - holder.position).normalized()
			var bpos := ctx.ball.state.position
			var cp := holder.control_point()
			var heavy := Vector2(bpos.x - cp.x, bpos.z - cp.z).length() > 1.3
			if heavy and (Vector3(bpos.x, 0, bpos.z) - p.position).length() < (Vector3(bpos.x, 0, bpos.z) - holder.position).length() + 0.5:
				p.ai_state = "SMOTHER"
				steer_to(p, Vector3(bpos.x, 0, bpos.z), 0.1, 0.0)
				return
			p.ai_state = "1V1"
			var stand_off := lerpf(2.5, 5.5, clampf(hd / 16.0, 0.0, 1.0))
			var spot := holder.position + to_goal * stand_off
			if (spot - goal).length() > hd - 1.0:
				spot = goal + (holder.position - goal).normalized() * maxf(hd - stand_off, 1.0)
			p.ai_target = spot
			steer_to(p, spot, 0.3, 3.0)
			return
	if holder == null and ctx.ball.held_by == null:
		# A pass to him, or a ball running toward the goal mouth: go and get it.
		if ctx.pass_receiver == p or (_ball_going_in(ctx, own_side) and not _planned_dive(p)):
			var ic0: Array = ctx.intercept_for(p, 2.2)
			p.ai_state = "COLLECT"
			p.ai_target = ic0[0]
			steer_to(p, ic0[0], 0.05, 3.0)
			return
		# Cross / high ball into the box he can reach first: come and claim it.
		if _come_for_cross(p, ctx, own_side):
			return
		# Loose ball (in the box, or in behind the defence within sweeping
		# range) that he reaches clearly first.
		var ic: Array = ctx.intercept_for(p, 2.2 if FieldDims.is_inside_penalty_area(b, own_side) else 1.0)
		var ipt: Vector3 = ic[0]
		var in_box := FieldDims.is_inside_penalty_area(ipt, own_side)
		var sweep_range := (ipt - goal).length() < (18.0 + _line_depth(ctx, own_side) * 0.35)
		if (in_box or sweep_range) and is_first_to_ball(p, ctx):
			var margin := 0.1 if in_box else 0.45
			var close := true
			for q in ctx.opponents_of(p):
				if float(ctx.intercept_for(q)[1]) < float(ic[1]) + margin - 0.2:
					close = false
			if close:
				p.ai_state = "CLAIM" if in_box else "SWEEPER"
				_rush = true
				p.ai_target = ipt
				steer_to(p, ipt, 0.1, 0.0 if not in_box else 2.0)
				return
	# Angle play; behind a high line he stands higher (sweeper-keeper).
	p.ai_state = "POSITION"
	var to_ball := b - goal
	to_ball.y = 0.0
	var dist := to_ball.length()
	var depth := clampf(0.8 + dist * 0.075, 0.8, 5.0) * clampf(p.attributes.gk_positioning / 70.0, 0.7, 1.15)
	if dist > 35.0:
		depth = maxf(depth, clampf((_line_depth(ctx, own_side) - 16.0) * 0.4, 0.0, 12.0))
	if profile != null and profile.keeper_position_error > 0.0:
		# Weaker keepers misjudge their angle a little (slowly varying error).
		depth += sin(ctx.time * 0.37 + p.team_id) * profile.keeper_position_error * 0.6
	var target := goal + to_ball.normalized() * depth if dist > 0.1 else goal + Vector3(-own_side, 0, 0)
	if depth < 6.0:
		target.z = clampf(target.z, -FieldDims.GOAL_WIDTH * 0.5 + 0.3, FieldDims.GOAL_WIDTH * 0.5 - 0.3)
	p.ai_target = target
	if own_side * target.x > FieldDims.HALF_LENGTH - 0.4:
		target.x = own_side * (FieldDims.HALF_LENGTH - 0.4)
	steer_to(p, target, 0.15, 6.0)


func _plan_save(p: FootballPlayer, ctx: SimContext, own_side: int) -> void:
	var v := ctx.ball.state.velocity
	if v.x * own_side < 3.0 or ctx.ball.held_by != null:
		return
	if p.back_pass_restricted() and not _ball_going_in(ctx, own_side):
		return   # a back-pass: meet it with the feet, no dive
	var pred := ctx.ball_prediction()
	var plane_x := p.position.x
	var crossing := Vector3.ZERO
	var t_cross := -1.0
	for i in range(1, pred.size()):
		var a: Vector3 = pred[i - 1]
		var c: Vector3 = pred[i]
		if (a.x - plane_x) * own_side < 0.0 and (c.x - plane_x) * own_side >= 0.0:
			var f := (plane_x - a.x) / (c.x - a.x)
			crossing = a.lerp(c, f)
			t_cross = (i - 1 + f) * SimContext.PRED_DT
			break
	if t_cross < 0.0:
		return
	# Penalty: the keeper must commit early and may guess the wrong way.
	var rules := ctx.rules
	if rules != null and rules.last_restart == MatchRules.Restart.PENALTY and rules.phase_time < 1.2:
		if ctx.rng.randf() < 0.42:
			crossing.z = -crossing.z
		p.start_dive(crossing, clampf(t_cross, 0.25, 0.5))
		return
	# Would it be on target? Check the goal-line crossing too.
	var on_target := false
	var line_x := own_side * FieldDims.HALF_LENGTH
	for i in range(1, pred.size()):
		var a2: Vector3 = pred[i - 1]
		var c2: Vector3 = pred[i]
		if (a2.x - line_x) * own_side < 0.0 and (c2.x - line_x) * own_side >= 0.0:
			var f2 := (line_x - a2.x) / (c2.x - a2.x)
			var g := a2.lerp(c2, f2)
			on_target = absf(g.z) < FieldDims.GOAL_WIDTH * 0.5 + 0.35 and g.y < FieldDims.GOAL_HEIGHT + 0.3
			break
	var lateral := Vector2(crossing.x - p.position.x, crossing.z - p.position.z).length()
	if not on_target and lateral > 1.2:
		return
	var shuffle_speed := 4.0
	if lateral < 0.55 and crossing.y < 2.0:
		_shuffle_to = Vector3(crossing.x, 0, crossing.z)
		_has_shuffle = true
	elif lateral / shuffle_speed < t_cross - 0.15 and crossing.y < 1.9:
		_shuffle_to = Vector3(crossing.x, 0, crossing.z)
		_has_shuffle = true
	else:
		# A dive has a physical minimum duration: launching takes ~0.25 s and
		# every metre sideways ~0.14 s more (better divers a little faster).
		# Shots that arrive sooner beat him unless they are close to his body.
		var dive_skill := PlayerAttributes.n(p.attributes.gk_diving)
		var min_t := (0.25 + lateral * lerpf(0.16, 0.12, dive_skill)) / clampf(skill_scale, 0.6, 1.4)
		var dive_t := maxf(clampf(t_cross, 0.18, 0.6), min_t)
		p.start_dive(crossing, dive_t)


func _try_handle(p: FootballPlayer, ctx: SimContext) -> void:
	var ball := ctx.ball
	if ball.held_by != null or _parry_cd > 0.0:
		return
	if ctx.rules != null and not ctx.rules.is_live():
		return
	var bp := ball.state.position
	if not p.can_use_hands(bp) or p.kick_ignore_time > 0.0:
		return
	# Never re-gather a ball he just released unless it comes back toward goal.
	var own := -ctx.attack_side(p.team_id)
	if ball.last_kicker == p and ball.state.velocity.x * own <= 0.5:
		return
	var reach := 0.38 + PlayerAttributes.n(p.attributes.gk_diving) * 0.16
	var hands := p.hand_position()
	var near_hands := bp.distance_to(hands) < reach
	var body_rel := bp - p.position
	var near_body := not p.is_diving() and Vector2(body_rel.x, body_rel.z).length() < 0.65 and bp.y < 2.25
	if not near_hands and not near_body:
		return
	var speed := ball.state.velocity.length()
	var handling := PlayerAttributes.n(p.attributes.gk_handling)
	var limit := lerpf(13.0, 25.0, clampf(handling, 0.0, 1.0)) + (6.0 if near_body else 0.0)
	if p.is_diving():
		limit *= 0.8
	if not _punch and speed < limit and ctx.rng.randf() < 0.72 + 0.25 * handling:
		ball.held_by = p
		ball.state.velocity = Vector3.ZERO
		ball.state.spin = Vector3.ZERO
		ball.last_kicker = p
		ctx.possession.force_holder(p)
		ctx.events.keeper_save.emit(p, true)
	else:
		_deflect(p, ctx)


## Parry (or punch, if `_punch`) the ball away from goal.
func _deflect(p: FootballPlayer, ctx: SimContext) -> void:
	var ball := ctx.ball
	var bp := ball.state.position
	if true:
		var own_side := -ctx.attack_side(p.team_id)
		var v := ball.state.velocity
		var out := Vector3(-absf(v.x) * own_side * 0.35, absf(v.y) * 0.3 + 1.5, v.z * 0.45)
		if _punch:
			# Punch: clear and high, away from goal.
			out = Vector3(-own_side * 9.0, 6.0, signf(bp.z if absf(bp.z) > 0.3 else ctx.rng.randf() - 0.5) * 5.0)
		else:
			# Parry wide, away from the middle of the goal.
			var wide := signf(bp.z) if absf(bp.z) > 0.25 else (1.0 if ctx.rng.randf() < 0.5 else -1.0)
			out.z = wide * maxf(absf(v.z) * 0.45, 3.5 + ctx.rng.randf() * 3.0)
		out = out.rotated(Vector3.UP, ctx.rng.randfn(0.0, 0.2))
		if out.x * own_side > -2.0:
			out.x = -own_side * 3.0
		_punch = false
		ball.kick(out, Vector3.ZERO, p)
		ctx.possession.force_holder(null)
		_parry_cd = 0.45
		p.kick_ignore_time = 0.45
		ctx.events.keeper_save.emit(p, false)


## Depth of our defensive line from our goal line (m); used for sweeping.
func _line_depth(_ctx: SimContext, _own_side: int) -> float:
	if brain != null:
		return brain.line_x + FieldDims.HALF_LENGTH
	return 18.0   # training: no team brain


## True if the ball (loose) is predicted to cross our goal line inside the goal.
func _ball_going_in(ctx: SimContext, own_side: int) -> bool:
	var v := ctx.ball.state.velocity
	if v.x * own_side <= 0.3:
		return false
	var pred := ctx.ball_prediction()
	var line_x := own_side * FieldDims.HALF_LENGTH
	for i in range(1, pred.size()):
		var a: Vector3 = pred[i - 1]
		var c: Vector3 = pred[i]
		if (a.x - line_x) * own_side < 0.0 and (c.x - line_x) * own_side >= 0.0:
			var f := (line_x - a.x) / (c.x - a.x)
			var g := a.lerp(c, f)
			return absf(g.z) < FieldDims.GOAL_WIDTH * 0.5 + 0.5 and g.y < FieldDims.GOAL_HEIGHT + 0.2
	return false


func _planned_dive(p: FootballPlayer) -> bool:
	return p.is_diving() or _has_shuffle


## High ball dropping into the box: claim it if he gets there first.
func _come_for_cross(p: FootballPlayer, ctx: SimContext, own_side: int) -> bool:
	var bpos := ctx.ball.state.position
	var v := ctx.ball.state.velocity
	if bpos.y < 1.3 and v.y <= 0.0:
		return false
	if v.length() < 6.0:
		return false
	var ic: Array = ctx.intercept_for(p, 2.75)
	var ipt: Vector3 = ic[0]
	var t_me: float = ic[1]
	var goal := FieldDims.goal_centre(own_side)
	if not FieldDims.is_inside_penalty_area(ipt, own_side) or absf(ipt.x - goal.x) > 13.0:
		return false
	var best_opp := INF
	var contested := false
	for q in ctx.opponents_of(p):
		var tq: float = ctx.intercept_for(q, TeamBrain.HEAD_REACH)[1]
		best_opp = minf(best_opp, tq)
		if (q.position - ipt).length() < 2.0:
			contested = true
	# Good keepers judge it well; weak ones come for balls they cannot get.
	var judgement := 0.25 if profile == null else lerpf(-0.1, 0.25, 1.0 - profile.keeper_position_error)
	if t_me > best_opp - judgement:
		return false
	p.ai_state = "CROSS"
	_punch = contested
	p.ai_target = ipt
	steer_to(p, ipt, 0.1, 0.0)
	return true


## Ball at his feet: pass to a free teammate, or clear.
func _feet(p: FootballPlayer, ctx: SimContext) -> void:
	p.move_intent = Vector3.ZERO
	if p.is_busy() or p.buffered_kick != null or ctx.possession.holder_time < 0.2:
		return
	var side := ctx.attack_side(p.team_id)
	var target: FootballPlayer = null
	var best := 0.0
	for mate in ctx.teammates_of(p):
		var free := ctx.nearest_opponent_distance(mate)
		var d := (mate.position - p.position).length()
		if free > 6.0 and d > 8.0 and d < 35.0 and lane_clear(ctx, p, p.position, mate.position, 1.5) and free > best:
			best = free
			target = mate
	if target != null and ctx.nearest_opponent_distance(p) > 3.0:
		p.request_kick(KickRequest.make(KickRequest.Kind.GROUND_PASS, 0.5, target.position - p.position).with_receiver(target))
	else:
		p.request_kick(KickRequest.make(KickRequest.Kind.CLEARANCE, 0.9, Vector3(side, 0, -signf(p.position.z) * 0.4)))


func _dead_ball(p: FootballPlayer, ctx: SimContext, dt: float) -> void:
	var rules := ctx.rules
	look_at_ball(p, ctx)
	if rules.is_taker(p):
		p.move_intent = Vector3.ZERO
		if rules.phase != MatchRules.Phase.WAIT_RESTART:
			return
		if _restart_wait < 0.0:
			_restart_wait = ctx.rng.randf_range(1.0, 2.0)
		_restart_wait -= dt
		if _restart_wait <= 0.0 and not p.is_busy() and p.buffered_kick == null:
			_restart_wait = 1.5
			_goal_kick(p, ctx)
		return
	_restart_wait = -1.0
	if p.has_set_piece_target:
		steer_to(p, p.set_piece_target, 0.2, 8.0)
	else:
		p.move_intent = Vector3.ZERO


## Goal kick: short to a free defender, otherwise long to a midfielder / forward.
func _goal_kick(p: FootballPlayer, ctx: SimContext) -> void:
	var side := ctx.attack_side(p.team_id)
	var short: FootballPlayer = null
	var long_t: FootballPlayer = null
	var best_long := -INF
	for mate in ctx.teammates_of(p):
		var d := (mate.position - p.position).length()
		var free := ctx.nearest_opponent_distance(mate)
		if d < 25.0 and free > 6.0 and (short == null or free > ctx.nearest_opponent_distance(short)):
			short = mate
		var adv := mate.position.x * side
		if d > 30.0 and d < 60.0 and free + adv * 0.05 > best_long:
			best_long = free + adv * 0.05
			long_t = mate
	var short_pref := 0.55
	if brain != null:
		short_pref = [0.5, 0.85, 0.35, 0.15][brain.live_tactics.style]
	if short != null and ctx.rng.randf() < short_pref:
		p.request_kick(KickRequest.make(KickRequest.Kind.GROUND_PASS, 0.45, short.position - p.position).with_receiver(short))
	elif long_t != null:
		p.request_kick(KickRequest.make(KickRequest.Kind.LOB_PASS, 0.8, long_t.position - p.position).with_receiver(long_t))
	else:
		p.request_kick(KickRequest.make(KickRequest.Kind.CLEARANCE, 0.85, Vector3(side, 0, 0)))


func _distribute(p: FootballPlayer, ctx: SimContext) -> void:
	p.move_intent = Vector3.ZERO
	var style := brain.live_tactics.style if brain != null else 0
	# Counter-attacking sides release quickly; others let the team reorganise.
	var wait := 0.7 if style == 2 else 1.4
	if ctx.possession.holder_time < wait or p.is_busy():
		return
	var side := ctx.attack_side(p.team_id)
	var target: FootballPlayer = null
	var best := INF
	var long_t: FootballPlayer = null
	var best_long := -INF
	for mate in ctx.teammates_of(p):
		var d := (mate.position - p.position).length()
		var free := ctx.nearest_opponent_distance(mate)
		# Counter: look for a free runner further up first.
		var fwd := mate.position.x * side
		if style == 2 and free > 6.0 and d < 38.0 and fwd > -25.0 and fwd > best_long:
			best_long = fwd
			long_t = mate
		if free > 4.0 and d < best:
			best = d
			target = mate
	if long_t != null:
		target = long_t
	if target == null and brain != null and return_target == null:
		# Nobody free nearby: long kick to the most advanced teammate.
		var far: FootballPlayer = null
		for mate in ctx.teammates_of(p):
			if far == null or mate.position.x * side > far.position.x * side:
				far = mate
		if far != null:
			p.request_kick(KickRequest.make(KickRequest.Kind.LOB_PASS, 0.85, far.position - p.position).with_receiver(far))
			return
	if target == null:
		target = return_target
	if target == null:
		var own_side := -ctx.attack_side(p.team_id)
		p.request_kick(KickRequest.make(KickRequest.Kind.CLEARANCE, 0.9, Vector3(-own_side, 0, 0)))
		return
	p.look_target = target.position
	var req := KickRequest.make(KickRequest.Kind.THROW, 0.6, target.position - p.position)
	req.with_target(target.position + (target.position - p.position).normalized() * -1.0)
	p.request_kick(req)
