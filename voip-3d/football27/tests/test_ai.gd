extends TestBase
## Football AI: formations and shapes, tactics and live adjustments, difficulty
## profiles, utility pass choice, keeper reading, and seeded AI-vs-AI matches
## (determinism, tactical identity, sanity of the match metrics).


func test_formations() -> void:
	for id in Formation.IDS:
		var f := Formation.create(id)
		check(f.slots.size() == 11 and f.attack_slots.size() == 11 and f.roles.size() == 11, "%s has 11 slots + roles" % id)
		check(f.role(0) == "GK", "%s slot 0 is the keeper" % id)
		# Wing-backs count as defenders in a back five, as midfielders in 3-5-2.
		var defs := 0
		for i in 11:
			if f.is_defender(i) and not (id == "3-5-2" and f.is_wide_back(i)):
				defs += 1
		check(defs == int(id.left(1)), "%s has %s defenders (got %d)" % [id, id.left(1), defs])
		check(f.back_line_depth(0.0) < f.back_line_depth(1.0), "%s pushes its back line up when attacking" % id)
		# Attacking shape is longer (more depth front to back) than the defending one.
		var span := [0.0, 0.0]
		for k in 2:
			var lo := INF
			var hi := -INF
			for i in range(1, 11):
				var s := f.shape_slot(i, float(k))
				lo = minf(lo, s.x)
				hi = maxf(hi, s.x)
			span[k] = hi - lo
		check(span[0] <= span[1] + 0.01, "%s defends more compactly than it attacks (%.2f vs %.2f)" % [id, span[0], span[1]])
	done()


func test_tactics_presets_and_live_adjustment() -> void:
	for n in TeamTactics.PRESETS:
		check(TeamTactics.preset(n).preset_name == n, "preset %s exists" % n)
	var low := TeamTactics.preset("Low block")
	var high := TeamTactics.preset("High press")
	check(low.defending_line_max() < high.defending_line_max(), "low block defends deeper than a high press")
	check(low.press_zone() < high.press_zone(), "low block engages the carrier later")
	var bal := TeamTactics.preset("Balanced")
	var chasing := bal.live(-1, 0.1)
	check(chasing.mentality > bal.mentality and chasing.pressing > bal.pressing, "losing late: more attacking, higher press")
	check(chasing.adjusted_reason != "", "adjustment is explained")
	var leading := bal.live(1, 0.1)
	check(leading.mentality < bal.mentality, "winning late: more cautious")
	var early := bal.live(-1, 0.9)
	check(early.mentality == bal.mentality and early.adjusted_reason == "", "no panic early in the game")
	check(bal.mentality == 1 and bal.pressing == 1, "live() does not change the base plan")
	done()


func test_difficulty_profiles_are_monotonic() -> void:
	var prev := AIProfile.for_level(0)
	check(AIProfile.NAMES.size() == 5, "five difficulty levels")
	for lv in range(1, 5):
		var cur := AIProfile.for_level(lv)
		check(cur.noise < prev.noise, "%s decides less randomly" % cur.name)
		check(cur.vision > prev.vision and cur.perception_error < prev.perception_error, "%s sees more and misjudges less" % cur.name)
		check(cur.decide_interval.x < prev.decide_interval.x, "%s thinks faster" % cur.name)
		check(cur.tackle_judgement > prev.tackle_judgement and cur.anticipation > prev.anticipation, "%s reads the game better" % cur.name)
		check(cur.keeper_reaction < prev.keeper_reaction, "%s keepers react sooner" % cur.name)
		prev = cur
	# Low temperature picks the best option; high temperature sometimes does not.
	var rng := RandomNumberGenerator.new()
	rng.seed = 4
	var u := PackedFloat32Array([0.2, 1.0, 0.5])
	var best := AIProfile.for_level(4)
	var worst := AIProfile.for_level(0)
	var hits := [0, 0]
	for i in 400:
		if best.choose(rng, u) == 1:
			hits[0] += 1
		if worst.choose(rng, u) == 1:
			hits[1] += 1
	check(hits[0] > 390, "legendary almost always takes the best option (%d/400)" % hits[0])
	check(hits[1] < hits[0] and hits[1] > 150, "beginner usually but not always takes it (%d/400)" % hits[1])
	done()


## Carrier with two teammates at equal distance, one marked: the open one scores higher.
func test_pass_choice_prefers_open_teammate() -> void:
	var m := AISim.build(9, {"difficulty": "4"})
	var ctx: SimContext = m["ctx"]
	var rules: MatchRules = m["rules"]
	rules.begin(0)
	rules._begin_play()
	var t0: Array[FootballPlayer] = []
	var t1: Array[FootballPlayer] = []
	for p in ctx.players:
		if p.role == FootballPlayer.Role.OUTFIELD:
			(t0 if p.team_id == 0 else t1).append(p)
	# Park everyone else out of the way along the far touchline.
	var k := 0
	for p in ctx.players:
		p.position = Vector3(-40.0 + k * 3.5, 0, 33.0)
		p.velocity = Vector3.ZERO
		k += 1
	var carrier := t0[5]
	var open_mate := t0[6]
	var marked_mate := t0[7]
	carrier.position = Vector3(0, 0, 0)
	carrier.facing = Vector3(1, 0, 0)
	open_mate.position = Vector3(12, 0, -10)
	marked_mate.position = Vector3(12, 0, 10)
	t1[3].position = Vector3(12.8, 0, 10.6)
	t1[4].position = Vector3(6.5, 0, 5.2)
	ctx.ball.state.position = Vector3(0.5, 0.11, 0)
	ctx.ball.state.velocity = Vector3.ZERO
	var brain := ctx.brains[0] as TeamBrain
	brain._update_control()
	var ai := carrier.controller as OutfieldAI
	var a := ai._pass_option(carrier, ctx, open_mate)
	var b := ai._pass_option(carrier, ctx, marked_mate)
	check(not a.is_empty(), "open teammate is considered")
	if not a.is_empty() and not b.is_empty():
		check(float(a["p"]) > float(b["p"]), "open pass is safer (%.2f vs %.2f)" % [a["p"], b["p"]])
		check(float(a["u"]) > float(b["u"]), "open pass has the higher utility (%.3f vs %.3f)" % [a["u"], b["u"]])
	# Value model: the ball is worth more near the opponents' goal.
	check(brain.threat(Vector3(40, 0, 0)) > brain.threat(Vector3(0, 0, 0)), "threat rises toward the opponents' goal")
	check(brain.loss_cost(Vector3(-40, 0, 0)) > brain.loss_cost(Vector3(30, 0, 0)), "losing it near our goal costs more")
	done()


func test_keeper_reads_ball_toward_goal() -> void:
	var m := AISim.build(2, {})
	var ctx: SimContext = m["ctx"]
	var rules: MatchRules = m["rules"]
	rules.begin(0)
	rules._begin_play()
	var keeper := ctx.goalkeeper_defending(-1)   # team 0 keeper, goal at -X
	var kai := keeper.controller as KeeperAI
	ctx.ball.state.position = Vector3(-40, 0.11, 2)
	ctx.ball.state.velocity = Vector3(-9, 0, -0.5)
	ctx.ball.state.spin = Vector3.ZERO
	ctx._pred_time = -1.0e9
	check(kai._ball_going_in(ctx, -1), "ball rolling at goal is read as going in")
	ctx.ball.state.velocity = Vector3(-9, 0, 4.5)
	ctx._pred_time = -1.0e9
	check(not kai._ball_going_in(ctx, -1), "ball rolling well wide is not")
	ctx.ball.state.velocity = Vector3(9, 0, 0)
	ctx._pred_time = -1.0e9
	check(not kai._ball_going_in(ctx, -1), "ball moving away is not")
	done()


func test_seeded_match_is_deterministic() -> void:
	var a := AISim.run(7, 40.0, {})
	var b := AISim.run(7, 40.0, {})
	check(str(a["stats"]) == str(b["stats"]) and str(a["score"]) == str(b["score"]) and str(a["possession"]) == str(b["possession"]),
		"same seed, same match (%s / %s)" % [a["stats"][0], b["stats"][0]])
	done()


## A seeded 11v11 match: low block vs high press. Checks tactical identity and
## that the numbers stay in a plausible football range.
func test_ai_match_metrics() -> void:
	var m := AISim.run(11, 240.0, {"home-tactics": "Low block", "away-tactics": "High press"})
	var s := AISim.summary(m)
	print(AISim.format(m))
	for t in 2:
		between(float(s[t]["possession"]), 20.0, 80.0, "T%d possession" % t)
		check(int(m["stats"][t]["passes"]) >= 8, "T%d passes the ball (%d)" % [t, m["stats"][t]["passes"]])
		between(float(s[t]["pass_pct"]), 40.0, 98.0, "T%d pass completion" % t)
		between(float(s[t]["pass_len"]), 8.0, 35.0, "T%d average pass length" % t)
		between(float(s[t]["width_def"]), 20.0, 55.0, "T%d defensive width" % t)
		between(float(s[t]["crowd"]), 0.5, 4.5, "T%d players within 10 m of the ball (no swarming)" % t)
	# Tactical identity is judged over two seeds: one short match can be
	# dominated by one side (a pinned-back high press), which says nothing
	# about the plan.
	var s2 := AISim.summary(AISim.run(12, 150.0, {"home-tactics": "Low block", "away-tactics": "High press"}))
	var line0 := (float(s[0]["line"]) + float(s2[0]["line"])) * 0.5
	var line1 := (float(s[1]["line"]) + float(s2[1]["line"])) * 0.5
	var pr0 := (float(s[0]["pressure"]) + float(s2[0]["pressure"])) * 0.5
	var pr1 := (float(s[1]["pressure"]) + float(s2[1]["pressure"])) * 0.5
	check(line0 + 3.0 < line1, "low block defends deeper than the high press (%.1f vs %.1f m, 2 seeds)" % [line0, line1])
	check(pr1 < pr0 + 0.5, "high press gets closer to the carrier (%.1f vs %.1f m, 2 seeds)" % [pr1, pr0])
	check(int(m["stuck"]) == 0, "no outfield player stands still for 20 s of live play")
	check(float(m["max_dead"]) < 30.0, "restarts are taken (longest stoppage %.1f s)" % m["max_dead"])
	check(float(m["ms_per_tick"]) < 4.0, "AI cost per 120 Hz tick %.2f ms" % m["ms_per_tick"])
	done()
