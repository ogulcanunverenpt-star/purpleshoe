extends TestBase

const DT := 1.0 / 120.0


class ScriptedCtl:
	extends PlayerController
	var dir := Vector3.ZERO
	var sprint := false

	func update(p: FootballPlayer, _ctx: SimContext, _dt: float) -> void:
		p.move_intent = dir
		p.sprint_intent = sprint


func _make_ctx(seed_value: int = 1) -> SimContext:
	var ball := Ball.new()
	ball.world = BallWorld.create_stadium()
	return SimContext.new(ball, seed_value)


func _make_player(ctx: SimContext, team: int, pos: Vector3, role := FootballPlayer.Role.OUTFIELD, attrs: PlayerAttributes = null) -> FootballPlayer:
	var p := FootballPlayer.new()
	var a := attrs if attrs != null else PlayerAttributes.new()
	if role == FootballPlayer.Role.GOALKEEPER and attrs == null:
		a.gk_diving = 75
		a.gk_handling = 72
		a.gk_reflexes = 75
		a.gk_positioning = 72
		a.reactions = 75
	p.setup(role, team, a, "P", 9)
	p.position = pos
	p.facing = Vector3(ctx.attack_side(team), 0, 0)
	ctx.add_player(p)
	return p


func _run(ctx: SimContext, seconds: float) -> void:
	for i in int(seconds / DT):
		ctx.tick(DT)


func _cleanup(ctx: SimContext) -> void:
	for p in ctx.players:
		p.free()
	ctx.ball.free()


func test_acceleration_and_top_speed() -> void:
	var ctx := _make_ctx()
	var p := _make_player(ctx, 0, Vector3(-30, 0, 0))
	var ctl := ScriptedCtl.new()
	ctl.dir = Vector3(1, 0, 0)
	ctl.sprint = true
	p.controller = ctl
	ctx.ball.state.position = Vector3(0, 0.11, 30)  # out of the way
	var top := p.attributes.sprint_speed()
	var t := 0.0
	while p.velocity.length() < top * 0.9 and t < 6.0:
		ctx.tick(DT)
		t += DT
	between(t, 0.9, 2.5, "time to 90 %% of top speed")
	_run(ctx, 2.0)
	near(p.velocity.length(), top, 0.35, "reaches attribute top speed")
	check(p.stamina < 1.0, "sprinting drains stamina")
	_cleanup(ctx)
	done()


func test_dribble_keeps_ball() -> void:
	var ctx := _make_ctx()
	var p := _make_player(ctx, 0, Vector3(-20, 0, 0))
	var ctl := ScriptedCtl.new()
	ctl.dir = Vector3(1, 0, 0)
	p.controller = ctl
	ctx.ball.state.set_state(Vector3(-19.4, 0.11, 0))
	_run(ctx, 0.5)
	check(ctx.possession.holder == p, "player takes possession")
	ctl.sprint = true
	_run(ctx, 4.0)
	ctl.dir = Vector3(0, 0, 1)
	ctl.sprint = false
	_run(ctx, 2.0)
	check(ctx.possession.holder == p, "keeps the ball through a sprint and a 90 degree turn")
	var d := (ctx.ball.state.position - p.position).length()
	check(d < 2.3, "ball stays close (%.2f m)" % d)
	check(p.position.x > -5.0, "moved forward while dribbling (x=%.1f)" % p.position.x)
	_cleanup(ctx)
	done()


func test_pass_reaches_teammate() -> void:
	var successes := 0
	for trial in 5:
		var ctx := _make_ctx(100 + trial)
		var a := _make_player(ctx, 0, Vector3(0, 0, 0))
		var b := _make_player(ctx, 0, Vector3(18, 0, 8))
		a.controller = ScriptedCtl.new()
		b.controller = SupportAI.new()
		ctx.ball.state.set_state(Vector3(0.5, 0.11, 0))
		_run(ctx, 0.3)
		a.request_kick(KickRequest.make(KickRequest.Kind.GROUND_PASS, 0.5, Vector3(18, 0, 8).normalized()))
		for i in int(4.0 / DT):
			ctx.tick(DT)
			if ctx.possession.holder == b:
				successes += 1
				break
		_cleanup(ctx)
	check(successes >= 4, "18 m ground pass received %d/5" % successes)
	done()


func test_shots_vs_keeper_realistic_outcomes() -> void:
	var goals := 0
	var saves := 0
	var misses := 0
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	for trial in 24:
		var ctx := _make_ctx(500 + trial)
		var striker := _make_player(ctx, 0, Vector3.ZERO)
		var keeper := _make_player(ctx, 1, Vector3(FieldDims.HALF_LENGTH - 1.0, 0, 0), FootballPlayer.Role.GOALKEEPER)
		keeper.facing = Vector3(-1, 0, 0)
		striker.controller = ScriptedCtl.new()
		keeper.controller = KeeperAI.new()
		var dist := rng.randf_range(14.0, 24.0)
		var ang := rng.randf_range(-0.6, 0.6)
		var pos := Vector3(FieldDims.HALF_LENGTH - cos(ang) * dist, 0, sin(ang) * dist)
		striker.position = pos
		ctx.ball.state.set_state(pos + Vector3(0.5, 0.11, 0))
		_run(ctx, 0.6)
		striker.request_kick(KickRequest.make(KickRequest.Kind.SHOT, rng.randf_range(0.55, 0.85), Vector3.ZERO))
		var outcome := "miss"
		var saved_flag := [false]  # lambdas capture locals by value; use a container
		ctx.events.keeper_save.connect(func(_k: Node3D, _c: bool) -> void: saved_flag[0] = true)
		for i in int(3.0 / DT):
			ctx.tick(DT)
			if FieldDims.is_goal(ctx.ball.state.position, BallPhysics.RADIUS, 1):
				outcome = "goal"
				break
		if outcome != "goal" and saved_flag[0]:
			outcome = "save"
		match outcome:
			"goal": goals += 1
			"save": saves += 1
			_: misses += 1
		_cleanup(ctx)
	print("        shots: %d goals, %d saves, %d misses" % [goals, saves, misses])
	check(goals >= 3, "some shots are scored")
	check(saves >= 3, "the keeper saves some shots")
	check(goals <= 20, "the keeper is not useless")
	done()


func test_defender_wins_ball_from_static_dribbler() -> void:
	var won := 0
	for trial in 6:
		var ctx := _make_ctx(800 + trial)
		var att := _make_player(ctx, 0, Vector3(0, 0, 0))
		var def := _make_player(ctx, 1, Vector3(8, 0, 1))
		att.controller = ScriptedCtl.new()
		var dai := DefenderAI.new()
		dai.aggression = 0.9
		def.controller = dai
		ctx.ball.state.set_state(Vector3(0.5, 0.11, 0))
		for i in int(8.0 / DT):
			ctx.tick(DT)
			if ctx.possession.holder == def or (ctx.ball.last_kicker == def):
				won += 1
				break
		_cleanup(ctx)
	check(won >= 3, "defender dispossesses a static dribbler (%d/6)" % won)
	done()
