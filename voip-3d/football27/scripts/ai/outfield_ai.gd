class_name OutfieldAI
extends PlayerController
## Match outfield player. Team roles come from its TeamBrain; this controller
## is a small state machine plus utility-based decisions on the ball.
##
## Off the ball (states, shown in the AI debug overlay):
##   CHASE    the brain's earliest player to a loose ball (anticipates its path)
##   PRESS    engage the carrier (jockey + well-judged tackles)
##   CONTAIN  stay goal-side at a distance, delay, no tackle (outside the press zone)
##   COVER    second defender behind the presser
##   BLOCK    stand in the most likely passing lane (high press)
##   MARK     goal-side of an assigned opponent, tighter near the ball
##   RECOVER  sprint back into shape after losing the ball
##   SHAPE    hold the (blended) formation position
##   SUPPORT  find open space near the ball (pitch control + clear lane)
##   RUN      an assigned in-behind / overlap / underlap / counter run (timed to stay onside)
## On the ball: every candidate action (shoot, each pass type to each teammate
## in vision, crosses, carries in several directions, clearance) gets an
## expected value: P(success) × value(after) − P(fail) × cost(losing it there),
## values from an expected-threat style pitch model. The choice is a softmax
## over utilities whose temperature, vision and perception error come from the
## difficulty profile — better AI makes better decisions, never faster players.

var brain: TeamBrain
var _def := DefenderAI.new()
var _decide_cd := 0.0
var _restart_wait := -1.0
var _slide_cd := 0.0
var _header_cd := 0.0
var _support_spot := Vector3.INF
var _support_timer := 0.0
var _carry_dir := Vector3.ZERO
var _last_passer: FootballPlayer = null


func _init(b: TeamBrain = null) -> void:
	brain = b


func update(p: FootballPlayer, ctx: SimContext, dt: float) -> void:
	_slide_cd = maxf(0.0, _slide_cd - dt)
	_header_cd = maxf(0.0, _header_cd - dt)
	look_at_ball(p, ctx)
	p.walk_intent = false
	var rules := ctx.rules
	if rules != null and not rules.is_live():
		p.ai_state = "SET PIECE"
		_dead_ball(p, ctx, dt)
		return
	_restart_wait = -1.0
	if p.has_ball():
		p.ai_state = "ON BALL"
		_on_ball(p, ctx, dt)
		return
	var holder := ctx.possession.holder
	if ctx.ball.held_by != null:
		var keeper_team := (ctx.ball.held_by as FootballPlayer).team_id
		_hold_shape(p, ctx, keeper_team == p.team_id)
		return
	if holder == null:
		if brain.chaser == p:
			_chase(p, ctx)
		elif brain.in_possession() and not brain.run_of(p).is_empty():
			_run(p, ctx, null)
		else:
			_hold_shape(p, ctx, brain.in_possession())
		return
	if holder.team_id != p.team_id:
		if p == brain.presser:
			if brain.press_engage:
				_press(p, ctx, dt, holder)
			else:
				_contain(p, ctx, dt, holder)
		elif p == brain.cover:
			p.ai_state = "COVER"
			var goal := brain.own_goal()
			var spot := holder.position + (goal - holder.position).normalized() * 7.0
			p.ai_target = spot
			steer_to(p, spot, 0.5, 6.0)
		else:
			_hold_shape(p, ctx, false)
		return
	_last_passer = holder
	if not brain.run_of(p).is_empty():
		_run(p, ctx, holder)
	else:
		_support(p, ctx, holder, dt)


# ------------------------------------------------------------------ loose ball
func _chase(p: FootballPlayer, ctx: SimContext) -> void:
	p.ai_state = "CHASE"
	var h := brain.intercept_height()
	var ic: Array = ctx.intercept_for(p, h)
	# Anticipation: good players run to where the ball will be, weaker ones
	# partly follow the ball itself.
	var b := ctx.ball.state.position
	var pt: Vector3 = Vector3(b.x, 0, b.z).lerp(ic[0], brain.profile.anticipation * lerpf(0.75, 1.0, PlayerAttributes.n(p.attributes.interceptions)))
	p.ai_target = pt
	steer_to(p, pt, 0.1, 2.5)
	p.sprint_intent = true
	var horiz := Vector2(b.x - p.position.x, b.z - p.position.z).length()
	if p.is_busy() or p.buffered_kick != null:
		return
	var side := brain.side()
	var goal := FieldDims.goal_centre(side)
	# Aerial ball at head height: head it when contested or in either box,
	# otherwise let it drop and control it.
	if b.y > 1.5 and b.y < 2.6 and horiz < 2.2 and _header_cd <= 0.0:
		var own_box := FieldDims.is_inside_penalty_area(p.position, -side)
		var att_box := FieldDims.is_inside_penalty_area(p.position, side)
		var contested := ctx.nearest_opponent_distance(p) < 3.0
		if own_box or att_box or contested:
			_header_cd = 0.6
			var kind := KickRequest.Kind.GROUND_PASS
			if att_box:
				kind = KickRequest.Kind.SHOT
			elif own_box or brain.ax(p.position) < -FieldDims.HALF_LENGTH * 0.4:
				kind = KickRequest.Kind.CLEARANCE
			var req := KickRequest.make(kind, 0.8, (goal - p.position).normalized())
			if kind == KickRequest.Kind.SHOT:
				req.direction = Vector3.ZERO
			p.request_kick(req)
			return
	# First-time clearance from our own box when under pressure.
	if FieldDims.is_inside_penalty_area(p.position, -side) and horiz < 1.6 and b.y < 1.2:
		if ctx.nearest_opponent_distance(p) < 4.0:
			p.request_kick(KickRequest.make(KickRequest.Kind.CLEARANCE, 0.85, Vector3(side, 0, -signf(p.position.z) * 0.5)))
			return
	# Volley at goal when the ball drops in the box.
	if b.y > 0.35 and b.y < 1.2 and horiz < 1.5 and (goal - p.position).length() < 16.0:
		p.request_kick(KickRequest.make(KickRequest.Kind.SHOT, 0.75, Vector3.ZERO))


# ------------------------------------------------------------------ defending
func _press(p: FootballPlayer, ctx: SimContext, dt: float, holder: FootballPlayer) -> void:
	p.ai_state = "PRESS"
	p.ai_note = brain.press_reason
	p.ai_target = holder.position
	# Tackle judgement: good defenders wait for a real chance (heavy touch,
	# side-on); rash ones lunge more often (fouls, beaten more easily).
	var j := brain.profile.tackle_judgement
	_def.aggression = lerpf(0.9, 0.35, j)
	_def.judgement = j
	_def.update(p, ctx, dt)
	p.sprint_intent = p.sprint_intent or (holder.position - p.position).length() > 6.0
	if _slide_cd > 0.0 or p.is_busy():
		return
	var to_ball := ctx.ball.state.position - p.position
	to_ball.y = 0.0
	var d := to_ball.length()
	if d < 2.4 and d > 1.1 and p.velocity.length() > 4.0 and p.facing.dot(to_ball / d) > 0.85:
		var loose := Vector2(ctx.ball.state.position.x - holder.control_point().x, ctx.ball.state.position.z - holder.control_point().z).length()
		var escaping := holder.velocity.length() > 4.5
		# Never slide in from behind the carrier (a foul, often a card).
		var hv := holder.velocity
		hv.y = 0.0
		var from_behind := hv.length() > 1.0 and (p.position - holder.position).normalized().dot(hv.normalized()) < -0.5
		if from_behind and ctx.rng.randf() < j:
			return
		if (loose > 0.9 or escaping) and ctx.rng.randf() < lerpf(2.0, 0.9, j) * dt:
			p.start_slide()
			_slide_cd = 3.5


func _contain(p: FootballPlayer, ctx: SimContext, _dt: float, holder: FootballPlayer) -> void:
	p.ai_state = "CONTAIN"
	p.ai_note = "outside press zone"
	var goal := brain.own_goal()
	var to_goal := goal - holder.position
	to_goal.y = 0.0
	var spot := holder.position + to_goal.normalized() * 5.0
	p.ai_target = spot
	steer_to(p, spot, 0.6, 8.0)
	p.has_look_target = true
	p.look_target = holder.position


func _hold_shape(p: FootballPlayer, ctx: SimContext, attacking: bool) -> void:
	var t := brain.base_position(p)
	var d := (t - p.position).length()
	if not attacking and brain.marks.has(p):
		p.ai_state = "MARK"
	elif not attacking and brain.lane_blocks.has(p):
		p.ai_state = "BLOCK"
	elif not attacking and d > 12.0 and brain.ax(p.position) > brain.ax(t) + 6.0:
		p.ai_state = "RECOVER"
	else:
		p.ai_state = "SHAPE"
	t = _spread(p, ctx, t)
	p.ai_target = t
	steer_to(p, t, 0.8, 10.0 if attacking else 7.0)
	if p.ai_state == "RECOVER":
		p.sprint_intent = p.stamina > 0.15
	if d < 4.0 and not attacking:
		p.has_look_target = true
		p.look_target = ctx.ball.state.position


## Keeps teammates from bunching (each player avoids standing within ~4 m of
## a teammate unless his job puts him there).
func _spread(p: FootballPlayer, ctx: SimContext, t: Vector3) -> Vector3:
	var push := Vector3.ZERO
	for m in ctx.teammates_of(p):
		if m.role == FootballPlayer.Role.GOALKEEPER:
			continue
		var rel := t - m.position
		rel.y = 0.0
		var d := rel.length()
		if d < 4.0 and d > 0.01:
			push += rel / d * (4.0 - d) * 0.6
	return FieldDims.clamp_to_pitch(t + push, 1.0)


# ------------------------------------------------------------------ attacking
func _support(p: FootballPlayer, ctx: SimContext, holder: FootballPlayer, dt: float) -> void:
	p.ai_state = "SUPPORT"
	_support_timer -= dt
	var dist := (holder.position - p.position).length()
	# Re-evaluate the best open spot every ~0.8 s.
	if _support_timer <= 0.0 or _support_spot == Vector3.INF:
		_support_timer = ctx.rng.randf_range(0.6, 1.0)
		_support_spot = _best_support_spot(p, ctx, holder, brain.base_position(p), dist)
	var target := _support_spot
	# Never run offside.
	var line := maxf(brain.offside_line(), brain.ax(ctx.ball.state.position)) - 0.8
	if brain.ax(target) > line:
		target.x = brain.side() * line
	target = _spread(p, ctx, target)
	p.ai_target = target
	steer_to(p, FieldDims.clamp_to_pitch(target, 1.5), 0.8, 9.0)


func _best_support_spot(p: FootballPlayer, ctx: SimContext, holder: FootballPlayer, base: Vector3, dist: float) -> Vector3:
	var s := brain.side()
	var candidates: Array[Vector3] = [base]
	var r := 6.0
	for k in 8:
		var a := TAU * k / 8.0
		candidates.append(base + Vector3(cos(a) * r, 0, sin(a) * r))
	# Close players also offer an angled short option.
	if dist < 22.0:
		var lateral := signf(p.position.z - holder.position.z)
		if lateral == 0.0:
			lateral = 1.0
		candidates.append(holder.position + Vector3(s * 3.0, 0, lateral * 11.0))
		candidates.append(holder.position + Vector3(-s * 6.0, 0, lateral * 9.0))
	var best := base
	var best_score := -INF
	for c in candidates:
		c = FieldDims.clamp_to_pitch(c, 2.0)
		var dh := (c - holder.position).length()
		var score := brain.control_at(c) * 1.0
		score += 0.35 if lane_clear(ctx, holder, holder.position, c, 1.3) else -0.3
		score += (brain.ax(c) - brain.ax(holder.position)) * 0.012 * brain.live_tactics.progress_weight()
		score -= (c - base).length() * 0.035 * brain.profile.discipline
		if dh < 7.0 or dh > 35.0:
			score -= 0.4
		if score > best_score:
			best_score = score
			best = c
	return best


func _run(p: FootballPlayer, ctx: SimContext, holder: FootballPlayer) -> void:
	var run := brain.run_of(p)
	p.ai_state = "RUN"
	p.ai_note = str(run.get("kind", ""))
	var target: Vector3 = run["target"]
	# Timing: while the carrier still has the ball, bend the run along the
	# offside line rather than straying offside (the better the AI, the better
	# the timing).
	if holder != null:
		var line := brain.offside_line() - 0.4
		if brain.ax(p.position) > line - 1.0 and brain.ax(target) > line and ctx.rng.randf() < 0.5 + 0.5 * brain.profile.runs:
			target = Vector3(brain.side() * (line - 0.6), 0, target.z)
	p.ai_target = target
	steer_to(p, target, 0.8, 0.0)
	p.sprint_intent = p.stamina > 0.2


# ------------------------------------------------------------------ on the ball
func _on_ball(p: FootballPlayer, ctx: SimContext, dt: float) -> void:
	var side := brain.side()
	var goal := FieldDims.goal_centre(side)
	var to_goal := goal - p.position
	to_goal.y = 0.0
	var dist := to_goal.length()
	var pressure := ctx.nearest_opponent_distance(p)
	if _carry_dir == Vector3.ZERO:
		_carry_dir = _default_carry(p, ctx, to_goal / maxf(dist, 0.01))
	var space := _space_ahead(p, ctx, _carry_dir)
	p.move_intent = _avoid(p, ctx, _carry_dir) * (1.0 if space > 6.0 else 0.7)
	p.sprint_intent = space > 12.0 and dist > 22.0 and p.stamina > 0.3
	p.ai_target = p.position + _carry_dir * 5.0
	_decide_cd -= dt
	if p.is_busy() or p.buffered_kick != null:
		return
	if ctx.possession.holder_time < 0.25:
		return
	if _decide_cd > 0.0 and pressure > 2.2:
		return
	var prof := brain.profile
	_decide_cd = ctx.rng.randf_range(prof.decide_interval.x, prof.decide_interval.y)
	var t0 := Time.get_ticks_usec() if SimContext.profile else 0
	_decide(p, ctx, dist, pressure)
	if SimContext.profile: SimContext._pt("c.decide", t0)


## Builds every candidate action with an expected value and picks one.
func _decide(p: FootballPlayer, ctx: SimContext, dist: float, pressure: float) -> void:
	var side := brain.side()
	var goal := FieldDims.goal_centre(side)
	var prof := brain.profile
	var tac := brain.live_tactics
	var here := p.position
	var actions: Array = []   # [utility, kind, data, label]

	# --- shoot
	var xg := _shot_quality(p, ctx, goal, pressure)
	var shot_min := lerpf(0.02, tac.shot_threshold(), prof.shot_selection) * 0.7
	if dist < 35.0 and xg > shot_min:
		# A shot that does not score usually gives the ball away, but it also
		# wins corners and rebounds: a modest bonus keeps shot volume realistic.
		var u_shot := xg * 1.35 + 0.01 - (1.0 - xg) * TeamBrain.POSSESSION_VALUE * 0.5
		actions.append([u_shot, "shoot", null, "SHOT %.2f" % xg])

	# --- passes
	var opts: Array = []
	for mate in ctx.teammates_of(p):
		var o := _pass_option(p, ctx, mate)
		if o.is_empty():
			continue
		opts.append(o)
		actions.append([o["u"], "pass", o, "%s→%d %.2f" % [KickRequest.kind_name(o["kind"]).left(5), mate.shirt_number, o["u"]]])
	if AIDebugOverlay.enabled:
		brain.debug_pass_options = opts

	# --- cross from wide in the final third
	if absf(here.z) > 17.0 and brain.ax(here) > FieldDims.HALF_LENGTH - 24.0:
		var att_in := 0
		var def_in := 0
		for q in ctx.players:
			if q.role == FootballPlayer.Role.OUTFIELD and FieldDims.is_inside_penalty_area(q.position, side):
				if q.team_id == p.team_id:
					att_in += 1
				else:
					def_in += 1
		if att_in > 0:
			var u := clampf(0.02 + 0.05 * mini(att_in, 3) - 0.025 * def_in, 0.005, 0.2) * (0.8 + 0.4 * PlayerAttributes.n(p.attributes.crossing))
			actions.append([u, "cross", null, "CROSS %.2f" % u])

	# --- carry / dribble / shield in several directions
	var to_goal := (goal - here)
	to_goal.y = 0.0
	to_goal = to_goal.normalized()
	var fwd := Vector3(side, 0, 0)
	var dirs: Array[Vector3] = [to_goal, fwd, fwd.rotated(Vector3.UP, 0.7), fwd.rotated(Vector3.UP, -0.7),
		fwd.rotated(Vector3.UP, 1.5), fwd.rotated(Vector3.UP, -1.5), -fwd]
	var drib := PlayerAttributes.n(p.attributes.dribbling)
	for d in dirs:
		var dest := FieldDims.clamp_to_pitch(here + d * 5.0, 2.0)
		# Never carry it toward our own goal inside our own box.
		if brain.ax(dest) < -FieldDims.HALF_LENGTH + 18.0 and d.dot(fwd) < -0.2:
			continue
		var space := _space_ahead(p, ctx, d)
		var p_keep := clampf(1.0 / (1.0 + exp(-(space - 3.2) * 0.9)) + (drib - 0.5) * 0.25, 0.05, 0.97)
		if pressure < 1.4:
			p_keep *= 0.75 + 0.2 * drib
		var u := p_keep * brain.threat(dest) - (1.0 - p_keep) * brain.loss_cost(here) * tac.risk_weight()
		actions.append([u, "carry", d, "CARRY %.2f" % u])

	# --- clearance (own third, under pressure)
	if brain.ax(here) < -FieldDims.HALF_LENGTH * 0.45:
		var u_clear := 0.4 * 0.05 - 0.6 * brain.loss_cost(here + fwd * 40.0)
		actions.append([u_clear, "clear", null, "CLEAR %.2f" % u_clear])

	# Choose (utilities ×10 so the profile temperature is meaningful).
	var utils := PackedFloat32Array()
	for a in actions:
		utils.append(float(a[0]) * 10.0)
	var pick := prof.choose(ctx.rng, utils)
	if pick < 0:
		return
	var choice: Array = actions[pick]
	if AIDebugOverlay.enabled:
		var sorted := actions.duplicate()
		sorted.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) > float(b[0]))
		var lines := PackedStringArray()
		for k in mini(3, sorted.size()):
			lines.append(str(sorted[k][3]))
		p.ai_note = "→ %s\n%s" % [choice[3], "\n".join(lines)]
	match str(choice[1]):
		"shoot":
			_shoot(p, ctx, dist)
		"pass":
			var o: Dictionary = choice[2]
			p.set_meta("pass_p", o["p"])
			_pass_to(p, ctx, o["mate"], o["kind"], o["aim"])
		"cross":
			p.request_kick(KickRequest.make(KickRequest.Kind.CROSS, ctx.rng.randf_range(0.45, 0.85), Vector3.ZERO))
		"clear":
			p.request_kick(KickRequest.make(KickRequest.Kind.CLEARANCE, 0.85, Vector3(side, 0, -signf(here.z) * 0.3)))
		"carry":
			_carry_dir = choice[2]
			var space := _space_ahead(p, ctx, _carry_dir)
			# Knock it into space when there is lots of room to run into.
			if space > 14.0 and p.velocity.length() > 5.0 and _carry_dir.dot(fwd) > 0.6 and ctx.rng.randf() < 0.2:
				p.request_kick(KickRequest.make(KickRequest.Kind.KNOCK_ON, 0.5, _carry_dir))


## Shot quality from here: geometry, blockers, pressure, finishing.
func _shot_quality(p: FootballPlayer, ctx: SimContext, goal: Vector3, pressure: float) -> float:
	var q := TeamBrain.chance_quality(p.position, goal)
	var blockers := 0
	var seg := goal - p.position
	seg.y = 0.0
	var len2 := seg.length_squared()
	for o in ctx.opponents_of(p):
		if o.role == FootballPlayer.Role.GOALKEEPER:
			continue
		var rel := o.position - p.position
		rel.y = 0.0
		var t := clampf(rel.dot(seg) / maxf(len2, 0.01), 0.0, 1.0)
		if t > 0.02 and (rel - seg * t).length() < 0.9 + t * 1.5:
			blockers += 1
	q *= pow(0.68, blockers)
	if pressure < 1.5:
		q *= 0.75
	q *= 0.75 + 0.5 * PlayerAttributes.n(p.attributes.shot_skill((goal - p.position).length()))
	# Keeper off his line makes a chip / placed shot easier.
	var keeper := ctx.goalkeeper_defending(brain.side())
	if keeper != null:
		var off_line := FieldDims.HALF_LENGTH - absf(keeper.position.x)
		if off_line > 5.0 and (p.position - goal).length() < 22.0:
			q *= 1.2
	return q


## Evaluates passing to `mate`: {mate, kind, aim, u, p} or {} if not seen / impossible.
func _pass_option(p: FootballPlayer, ctx: SimContext, mate: FootballPlayer) -> Dictionary:
	var prof := brain.profile
	var tac := brain.live_tactics
	var side := brain.side()
	var bp := ctx.ball.state.position
	var to := mate.position - p.position
	to.y = 0.0
	var d := to.length()
	if d < 4.0 or d > prof.vision:
		return {}
	# Vision: teammates outside the cone are not noticed (except under no pressure
	# for good players, who scan).
	if p.facing.dot(to / d) < prof.vision_cone:
		return {}
	if ctx.rules != null and ctx.rules.is_offside_position(mate, bp):
		return {}
	var kind := KickRequest.Kind.GROUND_PASS
	var aim := mate.position + mate.velocity * clampf(d / 15.0, 0.3, 1.5)
	var margin := ground_pass_margin(ctx, p, bp, aim) + ctx.rng.randfn(0.0, prof.perception_error / 7.0)
	var value := brain.threat(aim)
	# Through ball into the space ahead of a run.
	var run := mate.velocity
	run.y = 0.0
	var running := run.x * side > 3.0 or not brain.run_of(mate).is_empty()
	if running and (mate.position.x - p.position.x) * side > 0.0:
		var dir := (run.normalized() * 0.6 + Vector3(side, 0, 0) * 0.4).normalized() if run.length() > 0.5 else Vector3(side, 0, 0)
		var spot := mate.position + dir * 8.0
		if absf(spot.z) < FieldDims.HALF_WIDTH - 2.0 and spot.x * side < FieldDims.HALF_LENGTH - 6.0:
			var tm := minf(ground_pass_margin(ctx, p, bp, spot), race_margin(ctx, p, mate, spot, (spot - bp).length() / 12.0))
			tm += ctx.rng.randfn(0.0, prof.perception_error / 7.0)
			var v_spot := brain.threat(spot)
			if tm > 0.2 and v_spot * _p_from_margin(tm) > value * _p_from_margin(margin):
				kind = KickRequest.Kind.THROUGH_PASS
				margin = tm
				aim = spot
				value = v_spot
	if kind == KickRequest.Kind.GROUND_PASS and margin < 0.15 and d > 14.0:
		# Lane blocked: chip it over if he wins the race to the landing spot.
		var lm := race_margin(ctx, p, mate, aim, 0.7 + d * 0.045)
		if lm > 0.8:
			kind = KickRequest.Kind.LOB_PASS
			margin = lm - 0.6
	var p_ok := _p_from_margin(margin)
	# Technique: long and lofted balls depend on long passing, short ones on short.
	var tech := PlayerAttributes.n(p.attributes.short_passing if d < 25.0 and kind != KickRequest.Kind.LOB_PASS else p.attributes.long_passing)
	p_ok *= clampf(0.82 + 0.18 * tech - maxf(d - 25.0, 0.0) * 0.004, 0.4, 1.0)
	# Receiving under pressure is worth less; open space (pitch control) more.
	var open := minf(ctx.nearest_opponent_distance(mate), 8.0)
	value *= 0.7 + 0.04 * open + 0.15 * brain.control_at(aim)
	var v_here := brain.threat(p.position)
	value = v_here + (value - v_here) * tac.progress_weight()
	var lost_at := p.position.lerp(aim, 0.5)
	var u := p_ok * value - (1.0 - p_ok) * brain.loss_cost(lost_at) * tac.risk_weight()
	if mate == _last_passer and ctx.possession.holder_time < 1.5:
		u -= 0.01   # avoid instant ping-pong
	if mate.role == FootballPlayer.Role.GOALKEEPER:
		# Back to the keeper only as a safe reset, never into pressure.
		if ctx.nearest_opponent_distance(mate) < 9.0 or kind != KickRequest.Kind.GROUND_PASS:
			return {}
		u -= 0.015
	return {"mate": mate, "kind": kind, "aim": aim, "u": u, "p": p_ok}


static func _p_from_margin(margin: float) -> float:
	# Calibrated against the simulation's pass outcomes (kick error, first
	# touch and defenders reacting make a "just in time" pass a coin flip).
	return 1.0 / (1.0 + exp(-(margin - 0.3) * 5.0))


func _default_carry(p: FootballPlayer, ctx: SimContext, to_goal: Vector3) -> Vector3:
	var side := brain.side()
	if brain.ax(p.position) < FieldDims.HALF_LENGTH - 30.0:
		return (Vector3(side, 0, 0) * 0.8 + to_goal * 0.2).normalized()
	return to_goal


## Carry direction nudged away from nearby opponents and the touchline.
func _avoid(p: FootballPlayer, ctx: SimContext, dir: Vector3) -> Vector3:
	for q in ctx.opponents_of(p):
		var away := p.position - q.position
		away.y = 0.0
		var d := away.length()
		if d < 4.0 and d > 0.01:
			dir = (dir + away / d * (4.0 - d) * 0.18).normalized()
	if absf(p.position.z) > FieldDims.HALF_WIDTH - 3.0:
		dir.z -= signf(p.position.z) * 0.6
	var bx := FieldDims.HALF_LENGTH - absf(p.position.x)
	if bx < 3.0 and dir.x * signf(p.position.x) > 0.0:
		dir.x = 0.0
		if dir.length() < 0.1:
			dir = Vector3(-signf(p.position.x), 0, 0)
	return Vector3(dir.x, 0, dir.z).normalized()


## Distance to the nearest opponent inside a forward cone.
func _space_ahead(p: FootballPlayer, ctx: SimContext, dir: Vector3) -> float:
	var best := 30.0
	for q in ctx.opponents_of(p):
		var to := q.position - p.position
		to.y = 0.0
		var d := to.length()
		if d < 0.01:
			return 0.0
		if dir.dot(to / d) > 0.5:
			best = minf(best, d)
	# The touchline / goal line also ends the space.
	var probe := p.position + dir * best
	if absf(probe.z) > FieldDims.HALF_WIDTH - 1.0 or absf(probe.x) > FieldDims.HALF_LENGTH - 1.0:
		var lim := best
		for k in range(1, 31):
			var q2 := p.position + dir * float(k)
			if absf(q2.z) > FieldDims.HALF_WIDTH - 1.0 or absf(q2.x) > FieldDims.HALF_LENGTH - 1.0:
				lim = float(k)
				break
		best = minf(best, lim)
	return best


## Time margin (s) by which the ball beats every opponent along a ground pass
## from `from` to `to` (negative = likely intercepted).
static func ground_pass_margin(ctx: SimContext, p: FootballPlayer, from: Vector3, to: Vector3) -> float:
	var seg := to - from
	seg.y = 0.0
	var dist := seg.length()
	if dist < 0.5:
		return 1.0
	var dir := seg / dist
	var avg_speed := 7.0 + dist * 0.12
	var worst := INF
	for q in ctx.opponents_of(p):
		var rel := q.position - from
		rel.y = 0.0
		var along := clampf(rel.dot(dir), 0.0, dist)
		var off := (rel - dir * along).length()
		# Standing in the lane (within leg reach): the ball simply runs into
		# him, no reaction needed.
		if off < 1.0 and rel.dot(dir) > -0.3 and rel.dot(dir) < dist + 0.5:
			return -1.0
		var t_ball := along / avg_speed
		var q_speed := q.attributes.sprint_speed() * 0.85
		var t_opp := q.attributes.reaction_time() + maxf(off - 1.1, 0.0) / q_speed
		worst = minf(worst, t_opp - t_ball)
	return worst


## Margin by which `mate` reaches `spot` before any opponent (lofted / through balls).
static func race_margin(ctx: SimContext, p: FootballPlayer, mate: FootballPlayer, spot: Vector3, flight: float) -> float:
	var t_mate := maxf((spot - mate.position).length() - 0.8, 0.0) / (mate.attributes.sprint_speed() * 0.9)
	var best_opp := INF
	for q in ctx.opponents_of(p):
		var t := q.attributes.reaction_time() + maxf((spot - q.position).length() - 0.8, 0.0) / (q.attributes.sprint_speed() * 0.9)
		best_opp = minf(best_opp, t)
	return best_opp - maxf(t_mate, flight)


## Best pass by utility: [receiver, utility, kind] (used for restarts).
func _best_pass(p: FootballPlayer, ctx: SimContext) -> Array:
	var best: Dictionary = {}
	for mate in ctx.teammates_of(p):
		var o := _pass_option(p, ctx, mate)
		if not o.is_empty() and (best.is_empty() or float(o["u"]) > float(best["u"])):
			best = o
	if best.is_empty():
		return [null, -INF, KickRequest.Kind.GROUND_PASS, Vector3.INF]
	return [best["mate"], best["u"], best["kind"], best["aim"]]


func _pass_to(p: FootballPlayer, ctx: SimContext, mate: FootballPlayer, kind: int = KickRequest.Kind.GROUND_PASS, aim: Vector3 = Vector3.INF) -> void:
	var tgt := mate.position if aim == Vector3.INF else aim
	var to := tgt - p.position
	to.y = 0.0
	var d := to.length()
	var power := clampf(d / 40.0, 0.25, 0.85)
	p.request_kick(KickRequest.make(kind, power, to / maxf(d, 0.01)).with_receiver(mate))


func _shoot(p: FootballPlayer, ctx: SimContext, dist: float) -> void:
	var side := brain.side()
	var keeper := ctx.goalkeeper_defending(side)
	var kind := KickRequest.Kind.SHOT
	var off_line := 0.0
	if keeper != null:
		off_line = FieldDims.HALF_LENGTH - keeper.position.x * side
	if dist < 20.0 and off_line > 4.0 and ctx.rng.randf() < 0.4 + 0.3 * brain.profile.shot_selection:
		kind = KickRequest.Kind.CHIP_SHOT
	elif absf(p.position.z) > 6.0 and ctx.rng.randf() < 0.35 + 0.25 * PlayerAttributes.n(p.attributes.curve):
		kind = KickRequest.Kind.FINESSE_SHOT
	var power := clampf(0.45 + dist / 40.0, 0.5, 0.92)
	if kind == KickRequest.Kind.CHIP_SHOT:
		power = 0.5
	p.request_kick(KickRequest.make(kind, power, Vector3.ZERO))


# ------------------------------------------------------------------ dead ball
func _dead_ball(p: FootballPlayer, ctx: SimContext, dt: float) -> void:
	var rules := ctx.rules
	_carry_dir = Vector3.ZERO
	if rules.is_taker(p):
		p.move_intent = Vector3.ZERO
		p.sprint_intent = false
		if rules.phase != MatchRules.Phase.WAIT_RESTART:
			return
		if _restart_wait < 0.0:
			_restart_wait = ctx.rng.randf_range(0.7, 1.6)
			if rules.restart == MatchRules.Restart.PENALTY:
				_restart_wait = 1.6
		_restart_wait -= dt
		if _restart_wait <= 0.0 and not p.is_busy() and p.buffered_kick == null:
			take_restart(p, ctx)
			_restart_wait = 1.5  # retry later if the kick could not start
		return
	_restart_wait = -1.0
	if p.has_set_piece_target:
		var t := p.set_piece_target
		var d := (t - p.position).length()
		p.ai_target = t
		steer_to(p, t, 0.3, 6.0)
		p.sprint_intent = d > 10.0
	else:
		p.move_intent = Vector3.ZERO
		p.sprint_intent = false


## Chooses and requests the restart kick for the taker (also used for the
## human team's taker in automated runs).
func take_restart(p: FootballPlayer, ctx: SimContext) -> void:
	var rules := ctx.rules
	var side := ctx.attack_side(p.team_id)
	var goal := FieldDims.goal_centre(side)
	match rules.restart:
		MatchRules.Restart.KICK_OFF:
			var back := _nearest_mate(p, ctx, func(m: FootballPlayer) -> bool: return m.position.x * side < -2.0 and m.role == FootballPlayer.Role.OUTFIELD)
			if back != null:
				p.request_kick(KickRequest.make(KickRequest.Kind.GROUND_PASS, 0.35, back.position - p.position).with_receiver(back))
			else:
				p.request_kick(KickRequest.make(KickRequest.Kind.GROUND_PASS, 0.3, Vector3(-side, 0, 0.3)))
		MatchRules.Restart.THROW_IN:
			var mate := _nearest_mate(p, ctx, func(m: FootballPlayer) -> bool:
				return m.role == FootballPlayer.Role.OUTFIELD and (m.position - p.position).length() < 22.0 and ctx.nearest_opponent_distance(m) > 2.5)
			if mate == null:
				mate = _nearest_mate(p, ctx, func(m: FootballPlayer) -> bool: return m.role == FootballPlayer.Role.OUTFIELD)
			var dirv := (mate.position - p.position) if mate != null else Vector3(side, 0, -signf(p.position.z))
			var req := KickRequest.make(KickRequest.Kind.THROW, 0.6, dirv)
			if mate != null:
				req.with_receiver(mate)
			p.request_kick(req)
		MatchRules.Restart.CORNER:
			if ctx.rng.randf() < 0.85:
				p.request_kick(KickRequest.make(KickRequest.Kind.CROSS, ctx.rng.randf_range(0.5, 0.8), Vector3.ZERO))
			else:
				_pass_any(p, ctx)
		MatchRules.Restart.PENALTY:
			var z := ctx.rng.randf_range(1.6, 3.1) * (1.0 if ctx.rng.randf() < 0.5 else -1.0)
			var y := ctx.rng.randf_range(0.3, 1.7)
			var preq := KickRequest.make(KickRequest.Kind.SHOT, 0.78, Vector3.ZERO).with_target(Vector3(goal.x, y, z))
			p.request_kick(preq)
		MatchRules.Restart.FREE_KICK:
			var d := (goal - p.position).length()
			if d < 30.0 and absf(p.position.z) < 20.0 and ctx.rng.randf() < 0.65:
				var kind := KickRequest.Kind.FINESSE_SHOT if ctx.rng.randf() < 0.6 else KickRequest.Kind.SHOT
				p.request_kick(KickRequest.make(kind, 0.8, Vector3.ZERO))
			elif d < 40.0 and ctx.rng.randf() < 0.5:
				p.request_kick(KickRequest.make(KickRequest.Kind.CROSS, 0.6, Vector3.ZERO))
			else:
				_pass_any(p, ctx)
		_:
			_pass_any(p, ctx)


func _pass_any(p: FootballPlayer, ctx: SimContext) -> void:
	# Restarts: everyone is visible to the taker (he has time to look around).
	var best: Dictionary = {}
	for mate in ctx.teammates_of(p):
		var o := _pass_option_restart(p, ctx, mate)
		if not o.is_empty() and (best.is_empty() or float(o["u"]) > float(best["u"])):
			best = o
	if not best.is_empty():
		_pass_to(p, ctx, best["mate"], best["kind"], best["aim"])
	else:
		p.request_kick(KickRequest.make(KickRequest.Kind.LOB_PASS, 0.6, Vector3(brain.side(), 0, 0)))


func _pass_option_restart(p: FootballPlayer, ctx: SimContext, mate: FootballPlayer) -> Dictionary:
	var saved_cone := brain.profile.vision_cone
	brain.profile.vision_cone = -1.0
	var o := _pass_option(p, ctx, mate)
	brain.profile.vision_cone = saved_cone
	return o


func _nearest_mate(p: FootballPlayer, ctx: SimContext, ok: Callable) -> FootballPlayer:
	var best: FootballPlayer = null
	var bd := INF
	for m in ctx.teammates_of(p):
		if not ok.call(m):
			continue
		var d := (m.position - p.position).length()
		if d < bd:
			bd = d
			best = m
	return best
