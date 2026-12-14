extends TestBase
## Match engine: restarts and their positions, goals and kick-offs, offside,
## fouls / cards / penalties, clock and halves, possession, new techniques
## (chip, cross, header, slide tackle), key bindings, and full AI matches.

const DT := 1.0 / 120.0
const R := 0.11


# ------------------------------------------------------------------ helpers
func _match(five: bool = false, half_seconds: float = 600.0, with_ai: bool = false, seed_value: int = 5) -> Array:
	var ball := Ball.new()
	ball.world = BallWorld.create_stadium()
	var ctx := SimContext.new(ball, seed_value)
	var rules := MatchRules.new(ctx, half_seconds)
	var teams := [ClubLibrary.make(0), ClubLibrary.make(1)]
	var fs: Array[Formation] = [Formation.create("5v5" if five else "4-3-3"), Formation.create("5v5" if five else "4-4-2")]
	MatchFactory.build(ctx, rules, teams, fs)
	if not with_ai:
		for p in ctx.players:
			p.controller = null
	return [ctx, rules]


func _ctx() -> SimContext:
	var ball := Ball.new()
	ball.world = BallWorld.create_stadium()
	return SimContext.new(ball, 3)


func _player(ctx: SimContext, team: int, pos: Vector3, role := FootballPlayer.Role.OUTFIELD, attrs: PlayerAttributes = null) -> FootballPlayer:
	var p := FootballPlayer.new()
	p.setup(role, team, attrs if attrs != null else PlayerAttributes.new(), "P%d" % ctx.players.size(), 9)
	p.position = pos
	p.facing = Vector3(ctx.attack_side(team), 0, 0)
	ctx.add_player(p)
	return p


func _run(ctx: SimContext, seconds: float) -> void:
	for i in int(seconds / DT):
		ctx.tick(DT)


func _run_until(ctx: SimContext, cond: Callable, max_seconds: float) -> bool:
	for i in int(max_seconds / DT):
		ctx.tick(DT)
		if cond.call():
			return true
	return false


func _cleanup(ctx: SimContext) -> void:
	for p in ctx.players:
		p.free()
	ctx.players.clear()
	ctx.ball.free()


func _team_player(ctx: SimContext, team: int, slot: int) -> FootballPlayer:
	for p in ctx.players:
		if p.team_id == team and p.formation_slot == slot:
			return p
	return null


func _start_play(rules: MatchRules) -> void:
	rules.begin(0)
	rules._begin_play()


## Clears the area so a scripted situation is not disturbed by other bodies.
func _park_everyone(ctx: SimContext, except: Array) -> void:
	var i := 0
	for p in ctx.players:
		if p in except:
			continue
		p.position = Vector3(-45.0 + i * 3.0, 0, -32.0)
		p.velocity = Vector3.ZERO
		i += 1


func _ready_restart(ctx: SimContext, rules: MatchRules) -> bool:
	return _run_until(ctx, func() -> bool: return rules.phase == MatchRules.Phase.WAIT_RESTART, 8.0)


# ------------------------------------------------------------------ out of play
func test_throw_in_awarded_and_taken() -> void:
	var m := _match()
	var ctx: SimContext = m[0]
	var rules: MatchRules = m[1]
	_start_play(rules)
	var toucher := _team_player(ctx, 0, 6)
	_park_everyone(ctx, [])
	ctx.ball.place(Vector3(12, R, 30))
	ctx.ball.state.velocity = Vector3(0, 0, 9)
	ctx.possession.last_touch = toucher
	_run_until(ctx, func() -> bool: return rules.phase != MatchRules.Phase.PLAYING, 3.0)
	check(rules.restart == MatchRules.Restart.THROW_IN, "touchline -> throw-in")
	check(rules.restart_team == 1, "throw-in to the other team")
	near(rules.restart_spot.z, FieldDims.HALF_WIDTH, 0.01, "throw-in on the touchline")
	near(rules.restart_spot.x, 12.0, 1.5, "throw-in where the ball left")
	check(_ready_restart(ctx, rules), "throw-in becomes ready")
	var taker := rules.taker
	check(taker != null and taker.team_id == 1 and ctx.ball.held_by == taker, "taker holds the ball")
	taker.request_kick(KickRequest.make(KickRequest.Kind.THROW, 0.5, Vector3(0, 0, -1)))
	_run(ctx, 0.6)
	check(rules.phase == MatchRules.Phase.PLAYING and rules.last_restart == MatchRules.Restart.THROW_IN, "ball in play after the throw")
	_cleanup(ctx)
	done()


func test_goal_kick_and_corner() -> void:
	var m := _match()
	var ctx: SimContext = m[0]
	var rules: MatchRules = m[1]
	_start_play(rules)
	_park_everyone(ctx, [])
	var attacker := _team_player(ctx, 0, 9)
	var defender := _team_player(ctx, 1, 2)
	# Team 1 defends the +X goal. Attacker's shot goes wide -> goal kick.
	ctx.ball.place(Vector3(50, R, 12))
	ctx.ball.state.velocity = Vector3(12, 0, 0)
	ctx.possession.last_touch = attacker
	_run_until(ctx, func() -> bool: return rules.phase != MatchRules.Phase.PLAYING, 2.0)
	check(rules.restart == MatchRules.Restart.GOAL_KICK and rules.restart_team == 1, "wide shot -> goal kick for defenders")
	check(FieldDims.HALF_LENGTH - rules.restart_spot.x <= FieldDims.GOAL_AREA_DEPTH and absf(rules.restart_spot.z) <= FieldDims.GOAL_AREA_WIDTH * 0.5, "goal kick inside the goal area")
	check(rules.taker != null and rules.taker.role == FootballPlayer.Role.GOALKEEPER, "keeper takes the goal kick")
	check(_ready_restart(ctx, rules), "goal kick ready")
	for p in ctx.players:
		if p.team_id == 0:
			check(not FieldDims.is_inside_penalty_area(p.position, 1), "opponents outside the box at a goal kick")
	rules._begin_play()
	# Defender's clearance goes behind -> corner on the correct side.
	_park_everyone(ctx, [])
	ctx.ball.place(Vector3(50, R, -12))
	ctx.ball.state.velocity = Vector3(12, 0, 0)
	ctx.possession.last_touch = defender
	_run_until(ctx, func() -> bool: return rules.phase != MatchRules.Phase.PLAYING, 2.0)
	check(rules.restart == MatchRules.Restart.CORNER and rules.restart_team == 0, "defender last touch -> corner")
	check(rules.restart_spot.x > FieldDims.HALF_LENGTH - 1.0 and rules.restart_spot.z < -FieldDims.HALF_WIDTH + 1.0, "corner from the correct corner")
	check(rules.stats[0]["corners"] == 1, "corner counted")
	check(_ready_restart(ctx, rules), "corner ready")
	for p in ctx.players:
		if p.team_id == 1:
			check((p.position - rules.restart_spot).length() >= MatchRules.FK_DISTANCE - 0.01, "defenders 9.15 m from the corner")
	_cleanup(ctx)
	done()


# ------------------------------------------------------------------ goals / kick-off
func test_goal_scores_and_kick_off_positions() -> void:
	var m := _match()
	var ctx: SimContext = m[0]
	var rules: MatchRules = m[1]
	_start_play(rules)
	var scorer := _team_player(ctx, 0, 9)
	_park_everyone(ctx, [])
	ctx.ball.place(Vector3(48, 0.5, 1.0))
	ctx.ball.state.velocity = Vector3(20, 0, 0)
	ctx.possession.last_touch = scorer
	var goals := [0]
	rules.goal_scored.connect(func(team: int, _s: Node3D, og: bool) -> void:
		if goals[0] == 0:
			check(team == 0 and not og, "goal credited to the attacking team")
		else:
			check(team == 0 and og, "own goal flagged and credited to the opponents")
		goals[0] += 1)
	_run_until(ctx, func() -> bool: return rules.phase == MatchRules.Phase.GOAL, 2.0)
	check(goals[0] == 1 and rules.score[0] == 1 and rules.score[1] == 0, "score 1-0")
	check(_ready_restart(ctx, rules), "kick-off set up after the goal")
	check(rules.restart == MatchRules.Restart.KICK_OFF and rules.restart_team == 1, "conceding team kicks off")
	near(ctx.ball.state.position.x, 0.0, 0.3, "ball on the centre spot")
	for p in ctx.players:
		if p == rules.taker:
			continue
		var own := rules.own_goal_side(p.team_id)
		check(p.position.x * own >= 0.3, "%s in own half at kick-off" % p.name)
		if p.team_id == 0:
			check(Vector2(p.position.x, p.position.z).length() >= FieldDims.CENTRE_CIRCLE_RADIUS, "opponents outside the centre circle")
	# Own goal: team 1 player puts it into his own (+X) net -> team 0 scores.
	rules._begin_play()
	_park_everyone(ctx, [])
	ctx.ball.place(Vector3(48, 0.5, -1.0))
	ctx.ball.state.velocity = Vector3(18, 0, 0)
	ctx.possession.last_touch = _team_player(ctx, 1, 3)
	_run_until(ctx, func() -> bool: return rules.phase == MatchRules.Phase.GOAL, 2.0)
	check(rules.score[0] == 2, "own goal counts for the opponents")
	_cleanup(ctx)
	done()


# ------------------------------------------------------------------ offside
func _offside_setup(attacker_x: float) -> Array:
	var m := _match()
	var ctx: SimContext = m[0]
	var rules: MatchRules = m[1]
	_start_play(rules)
	var passer := _team_player(ctx, 0, 6)
	var striker := _team_player(ctx, 0, 9)
	_park_everyone(ctx, [passer, striker])
	# Team 1 (defending +X): keeper on his line, last defender at x = 20.
	for p in ctx.players:
		if p.team_id == 1:
			p.position = Vector3(52.0, 0, 0) if p.role == FootballPlayer.Role.GOALKEEPER else Vector3(20.0 - p.formation_slot * 0.5, 0, -30.0)
	passer.position = Vector3(5, 0, 0)
	passer.facing = Vector3(1, 0, 0)
	striker.position = Vector3(attacker_x, 0, 6)
	striker.facing = Vector3(-1, 0, 0)
	ctx.ball.place(Vector3(5.6, R, 0))
	return [ctx, rules, passer, striker]


func test_offside_called_on_receiving() -> void:
	var s := _offside_setup(30.0)
	var ctx: SimContext = s[0]
	var rules: MatchRules = s[1]
	var passer: FootballPlayer = s[2]
	var striker: FootballPlayer = s[3]
	check(rules.is_offside_position(striker, ctx.ball.state.position), "beyond the second-last defender = offside position")
	var called := [null]
	rules.offside_called.connect(func(p: Node3D) -> void: called[0] = p)
	passer.request_kick(KickRequest.make(KickRequest.Kind.GROUND_PASS, 0.6, striker.position - passer.position).with_receiver(striker))
	_run_until(ctx, func() -> bool: return rules.phase != MatchRules.Phase.PLAYING, 5.0)
	check(called[0] == striker, "offside called when he plays the ball")
	check(rules.restart == MatchRules.Restart.INDIRECT_FREE_KICK and rules.restart_team == 1, "indirect free kick to the defenders")
	check((rules.restart_spot - Vector3(striker.position.x, 0, striker.position.z)).length() < 3.0, "free kick where the offence happened")
	check(rules.stats[0]["offsides"] == 1, "offside counted")
	_cleanup(ctx)
	done()


func test_onside_and_throw_in_exemption() -> void:
	var s := _offside_setup(19.5)
	var ctx: SimContext = s[0]
	var rules: MatchRules = s[1]
	var passer: FootballPlayer = s[2]
	var striker: FootballPlayer = s[3]
	check(not rules.is_offside_position(striker, ctx.ball.state.position), "behind the last defender = onside")
	var called := [0]
	rules.offside_called.connect(func(_p: Node3D) -> void: called[0] += 1)
	passer.request_kick(KickRequest.make(KickRequest.Kind.GROUND_PASS, 0.6, striker.position - passer.position).with_receiver(striker))
	_run_until(ctx, func() -> bool: return ctx.possession.holder == striker, 5.0)
	check(ctx.possession.holder == striker and called[0] == 0, "onside striker receives, no offside")
	# Throw-in: no offside even from an offside position.
	rules.award(MatchRules.Restart.THROW_IN, 0, Vector3(25, 0, FieldDims.HALF_WIDTH))
	check(_ready_restart(ctx, rules), "throw-in ready")
	var thrower := rules.taker
	striker.position = Vector3(36, 0, 26)
	striker.velocity = Vector3.ZERO
	for p in ctx.players:
		if p.team_id == 1 and p.role == FootballPlayer.Role.OUTFIELD:
			p.position = Vector3(10.0 + p.formation_slot, 0, -30.0)
	check(rules.is_offside_position(striker, ctx.ball.state.position), "striker would be offside")
	thrower.request_kick(KickRequest.make(KickRequest.Kind.THROW, 0.6, striker.position - thrower.position).with_receiver(striker))
	_run(ctx, 4.0)
	check(called[0] == 0, "no offside from a throw-in")
	_cleanup(ctx)
	done()


# ------------------------------------------------------------------ fouls / cards
func test_fouls_free_kicks_penalties_and_cards() -> void:
	var m := _match()
	var ctx: SimContext = m[0]
	var rules: MatchRules = m[1]
	_start_play(rules)
	var off := _team_player(ctx, 1, 6)
	var victim := _team_player(ctx, 0, 9)
	_park_everyone(ctx, [off, victim])
	victim.position = Vector3(-5, 0, 3)
	off.position = Vector3(-5.5, 0, 3)
	ctx.ball.place(Vector3(-4, R, 3))
	ctx.events.foul.emit(off, victim, 1)
	check(rules.restart == MatchRules.Restart.FREE_KICK and rules.restart_team == 0, "foul -> direct free kick to the fouled team")
	check((rules.restart_spot - Vector3(-5, 0, 3)).length() < 0.5, "free kick at the place of the foul")
	check(off.yellow_cards == 1 and rules.stats[1]["yellow"] == 1, "reckless foul -> yellow card")
	check(_ready_restart(ctx, rules), "free kick ready")
	for p in ctx.players:
		if p.team_id == 1:
			check((p.position - rules.restart_spot).length() >= MatchRules.FK_DISTANCE - 0.01, "opponents 9.15 m away")
	rules._begin_play()
	# Second caution -> sent off and removed from play.
	off.position = Vector3(0, 0, 0)
	victim.position = Vector3(0.5, 0, 0)
	ctx.events.foul.emit(off, victim, 1)
	check(off.sent_off and not ctx.players.has(off), "second yellow -> red card, player leaves the pitch")
	check(rules.stats[1]["red"] == 1, "red card counted")
	# Foul inside the penalty area -> penalty on the spot.
	rules._begin_play()
	var off2 := _team_player(ctx, 1, 3)
	_park_everyone(ctx, [off2, victim])
	victim.position = Vector3(44, 0, 6)
	off2.position = Vector3(43.5, 0, 6)
	# Keep the cover so this is not a DOGSO case.
	var cover := _team_player(ctx, 1, 2)
	cover.position = Vector3(47, 0, 2)
	var cover2 := _team_player(ctx, 1, 4)
	cover2.position = Vector3(48, 0, -3)
	ctx.events.foul.emit(off2, victim, 0)
	check(rules.restart == MatchRules.Restart.PENALTY and rules.restart_team == 0, "foul in the box -> penalty")
	near(rules.restart_spot.x, FieldDims.HALF_LENGTH - FieldDims.PENALTY_SPOT_DIST, 0.01, "ball on the penalty spot")
	check(_ready_restart(ctx, rules), "penalty ready")
	var keeper := ctx.goalkeeper_defending(1)
	for p in ctx.players:
		if p == rules.taker or p == keeper:
			continue
		check(not FieldDims.is_inside_penalty_area(p.position, 1) and (p.position - rules.restart_spot).length() >= MatchRules.FK_DISTANCE - 0.01,
			"%s outside the box and arc at the penalty" % p.name)
	check(keeper != null and absf(keeper.position.x - FieldDims.HALF_LENGTH) < 0.5, "keeper on his line")
	_cleanup(ctx)
	done()


func test_denying_goal_chance_is_red() -> void:
	var m := _match()
	var ctx: SimContext = m[0]
	var rules: MatchRules = m[1]
	_start_play(rules)
	var victim := _team_player(ctx, 0, 9)
	var off := _team_player(ctx, 1, 2)
	_park_everyone(ctx, [victim, off])
	# Clean through on goal 22 m out; only the keeper is goal-side.
	victim.position = Vector3(30, 0, 0)
	off.position = Vector3(29.4, 0, 0.3)
	ctx.ball.place(Vector3(30.6, R, 0))
	for p in ctx.players:
		if p.team_id == 1 and p != off and p.role == FootballPlayer.Role.OUTFIELD:
			p.position.x = minf(p.position.x, 20.0)
	ctx.events.foul.emit(off, victim, 0)
	check(off.sent_off, "DOGSO outside the box -> red card")
	check(rules.restart == MatchRules.Restart.FREE_KICK, "free kick for DOGSO outside the box")
	_cleanup(ctx)
	done()


# ------------------------------------------------------------------ clock
func test_clock_halves_and_full_time() -> void:
	var m := _match(false, 10.0)
	var ctx: SimContext = m[0]
	var rules: MatchRules = m[1]
	near(rules.time_scale, 270.0, 0.01, "10 s per half = 270x clock")
	var events := []
	rules.half_time.connect(func() -> void: events.append("HT"))
	rules.full_time.connect(func() -> void: events.append("FT"))
	rules.begin(0)
	var side0 := ctx.attack_side(0)
	check(rules.phase == MatchRules.Phase.WAIT_RESTART and rules.restart == MatchRules.Restart.KICK_OFF, "match starts with a kick-off")
	_run(ctx, 1.0)
	near(rules.game_time, 0.0, 0.001, "clock waits for the kick-off")
	rules._begin_play()
	_run(ctx, 9.5)
	check(events.is_empty() and rules.half == 1, "no whistle before 45 minutes")
	_run_until(ctx, func() -> bool: return rules.phase == MatchRules.Phase.HALF_TIME, 3.0)
	check(events == ["HT"], "half-time after 45 + stoppage")
	check(rules.game_time >= MatchRules.HALF_GAME_SECONDS, "clock past 45:00")
	rules.start_second_half()
	check(ctx.attack_side(0) == -side0, "teams change ends")
	check(rules.restart == MatchRules.Restart.KICK_OFF and rules.restart_team == 1, "other team kicks off the second half")
	near(rules.game_time, MatchRules.HALF_GAME_SECONDS, 0.01, "second half starts at 45:00")
	rules._begin_play()
	_run_until(ctx, func() -> bool: return rules.phase == MatchRules.Phase.FULL_TIME, 14.0)
	check(events == ["HT", "FT"], "full-time after 90 + stoppage")
	check(rules.clock_text().begins_with("90+"), "stoppage shown as 90+N (%s)" % rules.clock_text())
	_cleanup(ctx)
	done()


# ------------------------------------------------------------------ possession
func test_possession_changes_on_interception() -> void:
	var ctx := _ctx()
	var a := _player(ctx, 0, Vector3(0, 0, 0))
	var b := _player(ctx, 0, Vector3(20, 0, 0))
	var c := _player(ctx, 1, Vector3(10, 0, 0.3))
	c.facing = Vector3(-1, 0, 0)
	ctx.ball.place(Vector3(0.6, R, 0))
	var changes := []
	ctx.events.possession_changed.connect(func(nh: Node3D, _o: Node3D) -> void: changes.append(nh))
	_run(ctx, 0.3)
	check(ctx.possession.holder == a and ctx.possession.team_in_possession() == 0, "passer has the ball")
	a.request_kick(KickRequest.make(KickRequest.Kind.GROUND_PASS, 0.4, Vector3(1, 0, 0)).with_receiver(b))
	_run_until(ctx, func() -> bool: return ctx.possession.holder != null and ctx.possession.holder != a, 4.0)
	check(ctx.possession.holder == c, "opponent in the lane intercepts")
	check(ctx.possession.team_in_possession() == 1, "possession switches team")
	check(changes.has(c), "possession_changed emitted for the interceptor")
	_cleanup(ctx)
	done()


# ------------------------------------------------------------------ techniques
func test_chip_shot_clears_advanced_keeper() -> void:
	var goals := 0
	var over_keeper := 0
	for seed_value in 6:
		var ctx := _ctx()
		ctx.rng.seed = 100 + seed_value
		var attrs := PlayerAttributes.new()
		attrs.finishing = 85
		attrs.curve = 85
		var k := _player(ctx, 0, Vector3(36, 0, 0), FootballPlayer.Role.OUTFIELD, attrs)
		var gk := _player(ctx, 1, Vector3(47.5, 0, 0), FootballPlayer.Role.GOALKEEPER)
		gk.facing = Vector3(-1, 0, 0)
		ctx.ball.place(Vector3(36.6, R, 0))
		_run(ctx, 0.2)
		k.request_kick(KickRequest.make(KickRequest.Kind.CHIP_SHOT, 0.5, Vector3(1, 0, 0)))
		var min_y_at_keeper := [INF]
		var scored := [false]
		for i in int(3.0 / DT):
			var prev_x := ctx.ball.state.position.x
			ctx.tick(DT)
			var bp := ctx.ball.state.position
			if prev_x < 47.5 and bp.x >= 47.5:
				min_y_at_keeper[0] = bp.y
			if FieldDims.is_goal(bp, R, 1):
				scored[0] = true
				break
		if min_y_at_keeper[0] > 2.1 and min_y_at_keeper[0] < INF:
			over_keeper += 1
		if scored[0]:
			goals += 1
		_cleanup(ctx)
	print("        chip: %d/6 over the keeper, %d/6 goals" % [over_keeper, goals])
	check(over_keeper >= 5, "chip clears a keeper 5 m off his line")
	check(goals >= 4, "chip drops under the bar")
	done()


func test_cross_lands_in_the_box() -> void:
	var ctx := _ctx()
	var winger := _player(ctx, 0, Vector3(38, 0, -30))
	winger.facing = Vector3(0.3, 0, 1).normalized()
	var striker := _player(ctx, 0, Vector3(44, 0, 3))
	ctx.ball.place(Vector3(38.3, R, -29.4))
	var req := KickRequest.make(KickRequest.Kind.CROSS, 0.6, Vector3.ZERO)
	var res := KickPlanner.plan(winger, req, ctx)
	var s := BallState.new()
	s.set_state(ctx.ball.state.position, res.velocity, res.spin)
	var landing := Vector3.ZERO
	var apex := 0.0
	for i in int(5.0 / (1.0 / 360.0)):
		var flags := BallPhysics.step(s, 1.0 / 360.0)
		apex = maxf(apex, s.position.y)
		if flags & BallPhysics.HIT_GROUND:
			landing = s.position
			break
	check(FieldDims.is_inside_penalty_area(landing, 1), "cross lands inside the penalty area")
	check(Vector2(landing.x - striker.position.x, landing.z - striker.position.z).length() < 4.0, "cross finds the striker's zone")
	between(apex, 2.5, 12.0, "cross is lofted over defenders")
	_cleanup(ctx)
	done()


func test_header_redirects_ball_toward_goal() -> void:
	var ctx := _ctx()
	var p := _player(ctx, 0, Vector3(40, 0, 0))
	var headers := [0]
	ctx.events.header.connect(func(_pl: Node3D) -> void: headers[0] += 1)
	ctx.ball.place(Vector3(40.5, 2.5, -4.0))
	ctx.ball.state.velocity = Vector3(0, 1.5, 7.0)
	p.request_kick(KickRequest.make(KickRequest.Kind.SHOT, 0.7, Vector3.ZERO))
	var hit := _run_until(ctx, func() -> bool: return headers[0] > 0, 1.2)
	check(hit, "player jumps and heads the ball")
	_run(ctx, 0.02)
	check(ctx.ball.state.velocity.x > 5.0, "header sends the ball toward goal (vx=%.1f)" % ctx.ball.state.velocity.x)
	check(ctx.ball.last_kicker == p, "header counts as the player's touch")
	_cleanup(ctx)
	done()


func test_slide_tackle_wins_ball_or_fouls() -> void:
	# From the front: the sliding foot reaches a loose ball first.
	var ctx := _ctx()
	var slider := _player(ctx, 1, Vector3(10, 0, 0))
	slider.facing = Vector3(-1, 0, 0)
	slider.velocity = Vector3(-6, 0, 0)
	ctx.ball.place(Vector3(8.2, R, 0))
	ctx.ball.state.velocity = Vector3(2, 0, 0)
	var won := [false]
	ctx.events.slide_tackle.connect(func(_p: Node3D, ok: bool) -> void: won[0] = won[0] or ok)
	slider.start_slide()
	_run(ctx, 0.8)
	check(won[0], "slide tackle wins a ball in front")
	check(ctx.ball.state.velocity.x < -2.0, "ball knocked away in the slide direction")
	_cleanup(ctx)
	# From behind, through the carrier's legs: foul.
	var ctx2 := _ctx()
	var carrier := _player(ctx2, 0, Vector3(0, 0, 0))
	carrier.velocity = Vector3(5, 0, 0)
	var chaser := _player(ctx2, 1, Vector3(-1.4, 0, 0))
	chaser.facing = Vector3(1, 0, 0)
	chaser.velocity = Vector3(7, 0, 0)
	ctx2.ball.place(Vector3(1.2, R, 0))
	ctx2.ball.state.velocity = Vector3(5.5, 0, 0)
	var fouls := []
	ctx2.events.foul.connect(func(o: Node3D, v: Node3D, sev: int) -> void: fouls.append([o, v, sev]))
	chaser.start_slide()
	_run(ctx2, 0.8)
	check(fouls.size() == 1 and fouls[0][0] == chaser and fouls[0][1] == carrier, "slide through the legs from behind is a foul")
	check(fouls.size() == 1 and fouls[0][2] >= 1, "tackle from behind is at least reckless")
	_cleanup(ctx2)
	done()


func test_ball_cannot_tunnel_through_post() -> void:
	# 3 sub-steps at 120 Hz: at 45 m/s the ball moves 4 cm per step, far less
	# than the 34 cm ball + post diameter, so the post is never skipped.
	var world := BallWorld.create_stadium()
	var post := FieldDims.post_base(1, 1)
	var min_d := BallPhysics.RADIUS + FieldDims.POST_RADIUS
	var deepest := INF
	var deflected := 0
	var head_on_rebound := false
	for off in [-0.15, -0.1, -0.05, 0.0, 0.05, 0.1, 0.15]:
		var s := BallState.new()
		s.set_state(Vector3(post.x - 6.0, 1.0, post.z + off), Vector3(45, 0, 0))
		for i in int(0.3 * 360.0):
			BallPhysics.step(s, 1.0 / 360.0, world)
			var d := Vector2(s.position.x - post.x, s.position.z - post.z).length()
			deepest = minf(deepest, d)
		if absf(s.velocity.z) > 1.0 or s.velocity.x < 0.0:
			deflected += 1
		if off == 0.0 and s.velocity.x < 0.0:
			head_on_rebound = true
	check(deepest >= min_d - 0.01, "ball never penetrates the post (closest %.3f m, contact %.3f m)" % [deepest, min_d])
	check(deflected == 7, "every 45 m/s shot that meets the post is deflected (%d/7)" % deflected)
	check(head_on_rebound, "head-on hit rebounds")
	done()


# ------------------------------------------------------------------ bindings
func test_key_rebinding_swaps_conflicts() -> void:
	var gs: Node = (Engine.get_main_loop() as SceneTree).root.get_node("GameSettings")
	var saved: Dictionary = gs.bindings.duplicate(true)
	gs.reset_bindings()
	var pass_key: int = gs.binding("pass")["key"]
	var shoot_key: int = gs.binding("shoot")["key"]
	gs.set_binding("pass", "key", shoot_key)
	check(int(gs.binding("pass")["key"]) == shoot_key, "pass rebound")
	check(int(gs.binding("shoot")["key"]) == pass_key, "conflicting action takes the old key")
	var ev := InputEventKey.new()
	ev.physical_keycode = shoot_key as Key
	check(InputMap.event_is_action(ev, "pass") and not InputMap.event_is_action(ev, "shoot"), "input map rebuilt")
	gs.set_binding("sprint", "joy", JOY_BUTTON_A)
	check(int(gs.binding("pass")["joy"]) == 101 + JOY_AXIS_TRIGGER_RIGHT * 2, "pad conflicts swap too")
	gs.reset_bindings()
	check(int(gs.binding("pass")["key"]) == pass_key, "reset restores defaults")
	gs.bindings = saved
	gs.rebuild_input_map()
	done()


# ------------------------------------------------------------------ full matches
func _ai_match(five: bool, seconds: float, seed_value: int) -> Dictionary:
	var m := _match(five, 600.0, true, seed_value)
	var ctx: SimContext = m[0]
	var rules: MatchRules = m[1]
	rules.begin(0)
	var dead := 0.0
	var max_dead := 0.0
	var live := 0.0
	var escaped := 0
	for i in int(seconds / DT):
		ctx.tick(DT)
		if rules.phase == MatchRules.Phase.PLAYING:
			live += DT
			dead = 0.0
		elif rules.phase in [MatchRules.Phase.STOPPED, MatchRules.Phase.SETUP, MatchRules.Phase.WAIT_RESTART]:
			dead += DT
			max_dead = maxf(max_dead, dead)
		if i % 60 == 0:
			for p in ctx.players:
				if absf(p.position.x) > FieldDims.HALF_LENGTH + FieldDims.BOARD_OFFSET or absf(p.position.z) > FieldDims.HALF_WIDTH + FieldDims.BOARD_OFFSET:
					escaped += 1
	var passes: int = rules.stats[0]["passes"] + rules.stats[1]["passes"]
	var done_p: int = rules.stats[0]["passes_completed"] + rules.stats[1]["passes_completed"]
	var shots: int = rules.stats[0]["shots"] + rules.stats[1]["shots"]
	var r := {"passes": passes, "completed": done_p, "shots": shots, "live": live / seconds, "max_dead": max_dead,
		"escaped": escaped, "score": "%d-%d" % [rules.score[0], rules.score[1]]}
	_cleanup(ctx)
	return r


func test_full_11v11_ai_match_flows() -> void:
	var r := _ai_match(false, 180.0, 11)
	print("        11v11 180 s: %s" % r)
	check(r["passes"] >= 15, "teams pass the ball")
	check(r["completed"] >= r["passes"] * 0.5, "at least half of passes find a team-mate")
	check(r["shots"] >= 1, "chances are created")
	check(r["live"] > 0.6, "ball is in play most of the time")
	check(r["max_dead"] < 10.0, "no restart stalls")
	check(r["escaped"] == 0, "players stay inside the stadium")
	done()


func test_small_sided_ai_match_flows() -> void:
	# 180 s: shorter samples are dominated by a couple of loose passes.
	var r := _ai_match(true, 180.0, 12)
	print("        5v5 180 s: %s" % r)
	check(r["passes"] >= 6, "teams pass the ball")
	check(r["completed"] >= r["passes"] * 0.45, "passes reach team-mates")
	check(r["live"] > 0.6, "ball is in play most of the time")
	check(r["max_dead"] < 10.0, "no restart stalls")
	check(r["escaped"] == 0, "players stay inside the stadium")
	done()
