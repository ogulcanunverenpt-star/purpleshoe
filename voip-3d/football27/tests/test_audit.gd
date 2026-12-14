extends TestBase
## Fixes from the QA audit (2026-12-11): long-term fatigue, fatigue-aware
## pressing, physical keeper dive timing, back-pass rule, extra time.

func _match() -> Array:
	var ball := Ball.new()
	ball.world = BallWorld.create_stadium()
	var ctx := SimContext.new(ball, 5)
	var rules := MatchRules.new(ctx, 600.0)
	var teams := [ClubLibrary.make(0), ClubLibrary.make(1)]
	var fs: Array[Formation] = [Formation.create("4-3-3"), Formation.create("4-4-2")]
	MatchFactory.build(ctx, rules, teams, fs)
	for p in ctx.players:
		p.controller = null
	return [ctx, rules]


func _free(ctx: SimContext) -> void:
	for p in ctx.players:
		p.free()
	ctx.ball.free()


func test_long_term_fatigue_and_fresh_substitutes() -> void:
	var m := _match()
	var ctx: SimContext = m[0]
	var rules: MatchRules = m[1]
	var p: FootballPlayer = ctx.players[5]
	var sub: FootballPlayer = ctx.players[6]
	rules.game_time = 0.0
	rules._update_fatigue_caps()
	near(p.max_stamina, 1.0, 0.001, "full ceiling at kick-off")
	rules.game_time = MatchRules.HALF_GAME_SECONDS * 2.0 * (80.0 / 90.0)
	sub.on_since = MatchRules.HALF_GAME_SECONDS * 2.0 * (65.0 / 90.0)
	rules._update_fatigue_caps()
	check(p.max_stamina < 0.86 and p.max_stamina > 0.6, "80 minutes in, the ceiling has dropped (%.2f)" % p.max_stamina)
	check(sub.max_stamina > p.max_stamina + 0.08, "a substitute on at 65' is fresher (%.2f vs %.2f)" % [sub.max_stamina, p.max_stamina])
	p.stamina = 1.0
	p.integrate(1.0 / 120.0)
	check(p.stamina <= p.max_stamina + 1e-4, "stamina never exceeds the ceiling")
	_free(ctx)
	done()


func test_tired_presser_hands_over() -> void:
	var m := _match()
	var ctx: SimContext = m[0]
	var rules: MatchRules = m[1]
	rules._begin_play()
	var brain: TeamBrain = ctx.brains[1]
	var carrier: FootballPlayer = ctx.players.filter(func(q: FootballPlayer) -> bool: return q.team_id == 0 and q.role == FootballPlayer.Role.OUTFIELD)[0]
	ctx.possession.force_holder(carrier)
	ctx.ball.place(carrier.position + Vector3(0.6, 0, 0))
	brain._pick_pressers()
	var first := brain.presser
	check(first != null, "a presser is chosen")
	first.stamina = 0.05
	brain.presser = null   # no assignment inertia
	brain._pick_pressers()
	check(brain.presser != first, "an exhausted presser hands over to a team-mate")
	_free(ctx)
	done()


func test_back_pass_cannot_be_handled() -> void:
	var m := _match()
	var ctx: SimContext = m[0]
	var rules: MatchRules = m[1]
	rules._begin_play()
	var keeper := ctx.goalkeeper_defending(-1)   # team 0 keeper (defends -X)
	check(keeper != null and keeper.team_id == 0, "team 0 keeper found")
	var defender: FootballPlayer = ctx.players.filter(func(q: FootballPlayer) -> bool: return q.team_id == 0 and q.role == FootballPlayer.Role.OUTFIELD)[0]
	keeper.position = Vector3(-50.0, 0, 0)
	defender.position = Vector3(-38.0, 0, 0)
	for q in ctx.players:
		if q != keeper and q != defender:
			q.position.z = 30.0
	ctx.ball.place(defender.position + Vector3(-0.6, 0, 0))
	ctx.possession.force_holder(defender)
	defender.facing = Vector3(-1, 0, 0)
	defender.request_kick(KickRequest.make(KickRequest.Kind.GROUND_PASS, 0.5, Vector3(-1, 0, 0)))
	var handled := false
	var feet := false
	for i in 360:
		ctx.tick(1.0 / 120.0)
		if ctx.ball.held_by == keeper:
			handled = true
		if ctx.possession.holder == keeper and ctx.ball.held_by == null:
			feet = true
	check(ctx.ball.foot_pass or feet, "the pass was a deliberate foot pass")
	check(not handled, "the keeper does not pick up a back-pass")
	check(feet, "he controls it with his feet")
	# A header back to him may be handled.
	ctx.ball.foot_pass = false
	check(not keeper.back_pass_restricted(), "no restriction without a foot pass")
	_free(ctx)
	done()


func test_extra_time_in_knockout_ties() -> void:
	var m := _match()
	var ctx: SimContext = m[0]
	var rules: MatchRules = m[1]
	rules.extra_time = true
	var periods := []
	var ended := [false]
	rules.extra_time_started.connect(func(h: int) -> void: periods.append(h))
	rules.full_time.connect(func() -> void: ended[0] = true)
	rules.begin(0)
	rules._begin_play()
	rules.half = 2
	rules.game_time = 5400.0 + rules.stoppage[1] + 1.0
	var side0 := ctx.attack_side(0)
	rules._check_clock()
	check(periods == [3] and not ended[0], "level after 90: extra time starts (%s)" % str(periods))
	check(ctx.attack_side(0) == -side0, "ends change for extra time")
	check(rules.clock_text().begins_with("90"), "clock continues from 90 (%s)" % rules.clock_text())
	rules._begin_play()
	rules.game_time = 6300.0 + rules.stoppage[2] + 1.0
	rules._check_clock()
	check(periods == [3, 4], "second half of extra time")
	rules._begin_play()
	rules.game_time = 7200.0 + rules.stoppage[3] + 1.0
	rules._check_clock()
	check(ended[0], "full time after 120 minutes")
	check(rules.went_to_extra_time, "flagged as after extra time")
	# Without the knock-out flag a draw ends at 90.
	var m2 := _match()
	var r2: MatchRules = m2[1]
	var e2 := [false]
	r2.full_time.connect(func() -> void: e2[0] = true)
	r2.begin(0)
	r2._begin_play()
	r2.half = 2
	r2.game_time = 5400.0 + r2.stoppage[1] + 1.0
	r2._check_clock()
	check(e2[0] and not r2.went_to_extra_time, "league match: full time at 90")
	_free(ctx)
	_free(m2[0])
	done()


func test_user_with_a_bye_is_still_in_the_cup() -> void:
	var db := FootballDB.shared()
	var probe := Tournament.create(db, "ccc", "", false, 27, "knockout")
	var seeded := str((probe.get_meta("byes_1", []) as Array)[0])
	var t := Tournament.create(db, "ccc", seeded, false, 27, "knockout")
	check(t.user_has_bye(), "the top seed gets a first-round bye")
	check(t.next_user_fixture() < 0, "no round-one fixture for him")
	check(t.user_alive(), "a bye is not elimination")
	t.sim_other_fixtures(db, 1)
	check(t.next_user_fixture() >= 0, "he plays in round two")
	check(not t.user_has_bye(), "no bye in round two")
	done()
