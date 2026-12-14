extends TestBase
## Data behind the front end: the expected-goals model, per-player match
## statistics, player ratings and man of the match, tournament fixtures,
## table, quick results and save / load, and the team summaries shown in the
## pre-match screens.

const DT := 1.0 / 120.0


func _db() -> FootballDB:
	return FootballDB.load_dir(FootballDB.BASE_DIR)


func test_xg_model_reference_values() -> void:
	var goal := FieldDims.goal_centre(1)
	var gx := goal.x
	var k := KickRequest.Kind.SHOT
	var six := MatchStats.shot_xg(Vector3(gx - 6.0, 0, 0), goal, false, k)
	var spot := MatchStats.shot_xg(Vector3(gx - 11.0, 0, 0), goal, false, k)
	var twenty := MatchStats.shot_xg(Vector3(gx - 20.0, 0, 0), goal, false, k)
	var thirty := MatchStats.shot_xg(Vector3(gx - 30.0, 0, 0), goal, false, k)
	near(six, 0.47, 0.03, "6 m central")
	near(spot, 0.20, 0.03, "penalty spot (open play)")
	near(twenty, 0.056, 0.015, "20 m central")
	between(thirty, 0.005, 0.03, "30 m central")
	check(six > spot and spot > twenty and twenty > thirty, "xG falls with distance")
	var wide := MatchStats.shot_xg(Vector3(gx - 6.0, 0, 15.0), goal, false, k)
	check(wide < six * 0.5, "tight angle is worth much less than central (%.3f vs %.3f)" % [wide, six])
	near(MatchStats.shot_xg(Vector3(gx - 11.0, 0, 0), goal, true, k), spot * 0.75, 0.002, "defender pressure x0.75")
	check(MatchStats.shot_xg(Vector3(gx - 11.0, 0, 0), goal, false, KickRequest.Kind.CHIP_SHOT) < spot, "chips are discounted")
	# Mirrored for the other goal.
	near(MatchStats.shot_xg(Vector3(-gx + 6.0, 0, 0), FieldDims.goal_centre(-1), false, k), six, 0.001, "symmetric for the left goal")
	done()


func _match() -> Array:
	var db := _db()
	var home := db.team_data("c_mer")
	var away := db.team_data("c_har")
	var ball := Ball.new()
	ball.world = BallWorld.create_stadium()
	var ctx := SimContext.new(ball, 9)
	var rules := MatchRules.new(ctx, 300.0)
	MatchFactory.build(ctx, rules, [home, away], [Formation.create(home.formation_id), Formation.create(away.formation_id)] as Array[Formation])
	for p in ctx.players:
		p.controller = null
	var stats := MatchStats.new(ctx, rules, [home, away])
	rules.begin(0)
	rules._begin_play()
	return [ctx, rules, stats]


func _player(ctx: SimContext, team: int, slot: int) -> FootballPlayer:
	for p in ctx.players:
		if p.team_id == team and p.formation_slot == slot:
			return p
	return null


func test_match_stats_pass_shot_goal_assist() -> void:
	var m := _match()
	var ctx: SimContext = m[0]
	var rules: MatchRules = m[1]
	var stats: MatchStats = m[2]
	var passer := _player(ctx, 0, 8)
	var scorer := _player(ctx, 0, 10)
	var keeper := _player(ctx, 1, 0)
	var defender := _player(ctx, 1, 2)
	# Completed pass, then an intercepted one.
	ctx.events.kicked.emit(passer, KickRequest.Kind.GROUND_PASS, 0.5)
	ctx.events.possession_changed.emit(scorer, passer)
	ctx.events.kicked.emit(scorer, KickRequest.Kind.GROUND_PASS, 0.5)
	ctx.events.possession_changed.emit(defender, scorer)
	check(stats.stat(passer)["passes"] == 1 and stats.stat(passer)["passes_completed"] == 1, "completed pass counted")
	check(stats.stat(scorer)["passes"] == 1 and stats.stat(scorer)["passes_completed"] == 0, "intercepted pass not completed")
	check(stats.stat(defender)["interceptions"] == 1, "interception credited")
	# Saved shot from 11 m.
	ctx.events.possession_changed.emit(scorer, defender)
	ctx.ball.state.position = (Vector3(FieldDims.goal_centre(ctx.attack_side(0)).x - 11.0 * ctx.attack_side(0), 0.11, 0))
	ctx.events.kicked.emit(scorer, KickRequest.Kind.SHOT, 0.9)
	ctx.events.keeper_save.emit(keeper, true)
	check(stats.stat(scorer)["shots"] == 1 and stats.stat(scorer)["on_target"] == 1, "saved shot is on target")
	check(stats.stat(keeper)["saves"] == 1, "keeper save counted")
	between(stats.xg[0], 0.1, 0.3, "xG of an 11 m shot added to the team")
	# Pass, then a goal: assist to the passer.
	ctx.events.possession_changed.emit(passer, keeper)
	ctx.events.kicked.emit(passer, KickRequest.Kind.THROUGH_PASS, 0.6)
	ctx.events.possession_changed.emit(scorer, passer)
	ctx.ball.state.position = (Vector3(FieldDims.goal_centre(ctx.attack_side(0)).x - 8.0 * ctx.attack_side(0), 0.11, 2.0))
	ctx.events.kicked.emit(scorer, KickRequest.Kind.FINESSE_SHOT, 0.8)
	rules.score[0] = 1
	rules.goal_scored.emit(0, scorer, false)
	check(stats.stat(scorer)["goals"] == 1 and stats.stat(scorer)["shots"] == 2 and stats.stat(scorer)["on_target"] == 2, "goal counted as shot on target")
	check(stats.stat(passer)["assists"] == 1, "assist credited to the last passer")
	check(stats.goals.size() == 1 and stats.goals[0]["name"] == scorer.display_name, "goal listed for the scorer line")
	check(stats.moments.any(func(mo: Dictionary) -> bool: return mo["kind"] == "goal"), "goal is a key moment")
	# Foul with a yellow card.
	rules.foul_called.emit(defender, scorer, 1, MatchRules.Restart.FREE_KICK)
	check(stats.stat(defender)["fouls"] == 1 and stats.stat(defender)["yellow"] == 1, "foul and card counted")
	# Ratings need minutes: move the clock to the 60th minute.
	rules.game_time = 60.0 * 60.0
	var r_scorer := stats.rating(stats.stat(scorer))
	var r_def := stats.rating(stats.stat(defender))
	check(r_scorer >= 7.0, "scorer rated well (%.1f)" % r_scorer)
	check(r_def < 6.0, "carded defender on the losing side rated below 6 (%.1f)" % r_def)
	between(stats.rating(stats.stat(keeper)), 3.0, 10.0, "ratings clamped to 3..10")
	var motm := stats.man_of_the_match()
	check(motm.get("id", "") == scorer.player_id, "man of the match is the scorer")
	var team0 := stats.ratings(0)
	check(team0.size() == 11 and team0[0]["rating"] >= team0[10]["rating"], "team ratings sorted best first")
	done()


func test_rating_needs_minutes() -> void:
	var m := _match()
	var ctx: SimContext = m[0]
	var rules: MatchRules = m[1]
	var stats: MatchStats = m[2]
	var p := _player(ctx, 0, 9)
	rules.game_time = 5.0 * 60.0
	near(stats.rating(stats.stat(p)), 6.0, 0.001, "under 10 minutes: unrated 6.0")
	check(stats.man_of_the_match().is_empty(), "no man of the match after 5 minutes")
	done()


func test_tournament_fixtures_even_and_odd() -> void:
	var db := _db()
	var t := Tournament.create(db, "abn_pd", "c_mer", false, 5)
	var n := t.teams.size()
	check(n == 8, "8-team league")
	check(t.fixtures.size() == n * (n - 1) / 2, "single round-robin: n(n-1)/2 fixtures")
	check(t.rounds() == n - 1, "n-1 rounds")
	var pairs := {}
	for rnd in range(1, t.rounds() + 1):
		var seen := {}
		for f in t.fixtures:
			if int(f["round"]) == rnd:
				check(not seen.has(f["home"]) and not seen.has(f["away"]), "a team plays once per round")
				seen[f["home"]] = true
				seen[f["away"]] = true
	for f in t.fixtures:
		var key := [str(f["home"]), str(f["away"])]
		key.sort()
		pairs["|".join(key)] = true
		check(f["user"] == (f["home"] == "c_mer" or f["away"] == "c_mer"), "user fixtures flagged")
	check(pairs.size() == t.fixtures.size(), "every pair meets exactly once")
	var d := Tournament.create(db, "abn_pd", "c_mer", true, 5)
	check(d.fixtures.size() == n * (n - 1) and d.rounds() == 2 * (n - 1), "home-and-away doubles the fixtures")
	# Odd number of teams: one bye per round.
	db.competitions["odd5"] = {"id": "odd5", "name": "Five", "teams": (db.competitions["abn_pd"]["teams"] as Array).slice(0, 5)}
	var o := Tournament.create(db, "odd5", "", false, 3)
	check(o.fixtures.size() == 10 and o.rounds() == 5, "5 teams: 10 fixtures over 5 rounds")
	for rnd in range(1, 6):
		check(o.fixtures.filter(func(f: Dictionary) -> bool: return int(f["round"]) == rnd).size() == 2, "two matches and a bye per round")
	check(o.user_team == o.teams[0], "unknown user team falls back to the first team")
	done()


func test_tournament_table_sim_and_save() -> void:
	var db := _db()
	var t := Tournament.create(db, "abn_pd", "c_mer", false, 11)
	var fi := t.next_user_fixture()
	check(fi >= 0 and int(t.fixtures[fi]["round"]) == 1, "user's first fixture is in round 1")
	t.record(fi, 2, 1)
	t.sim_other_fixtures(db, 1)
	check(t.current_round() == 2, "round 1 complete after the user's match and the sims")
	# Same seed, same results.
	var t2 := Tournament.create(db, "abn_pd", "c_mer", false, 11)
	t2.record(fi, 2, 1)
	t2.sim_other_fixtures(db, 1)
	check(JSON.stringify(t.fixtures) == JSON.stringify(t2.fixtures), "simulated results are reproducible")
	while not t.is_finished():
		var u := t.next_user_fixture()
		if u >= 0:
			t.record(u, 1, 1)
		t.sim_other_fixtures(db, t.current_round())
	var rows := t.table(db)
	var pts := 0
	var gd := 0
	for r in rows:
		check(r["p"] == 7 and r["w"] + r["d"] + r["l"] == 7, "every team played 7")
		pts += r["pts"]
		gd += r["gd"]
	check(gd == 0, "goal differences sum to zero")
	var draws := t.fixtures.filter(func(f: Dictionary) -> bool: return f["hg"] == f["ag"]).size()
	check(pts == 3 * (28 - draws) + 2 * draws, "points add up (3 per win, 1 each per draw)")
	for i in rows.size() - 1:
		check(rows[i]["pts"] >= rows[i + 1]["pts"], "table sorted by points")
	check(t.champion(db) == str(rows[0]["team"]), "champion tops the table")
	var path := "user://test_tournament.json"
	check(t.save(path) == OK, "tournament saves")
	var back := Tournament.load_saved(path)
	check(back != null and JSON.stringify(back.to_dict()) == JSON.stringify(t.to_dict()), "save / load round trip")
	Tournament.delete_saved(path)
	check(not FileAccess.file_exists(path), "save deleted")
	done()


func test_quick_sim_favours_stronger_team() -> void:
	var db := _db()
	var ids: Array = db.competitions["abn_pd"]["teams"]
	var strong := str(ids[0])
	var weak := str(ids[0])
	for id in ids:
		if db.team_rating(str(id)) > db.team_rating(strong):
			strong = str(id)
		if db.team_rating(str(id)) < db.team_rating(weak):
			weak = str(id)
	check(db.team_rating(strong) > db.team_rating(weak), "league has a rating spread")
	var rng := RandomNumberGenerator.new()
	rng.seed = 4
	var sg := 0
	var wg := 0
	var wins := 0
	for i in 400:
		var r := Tournament.quick_sim(db, weak, strong, rng)
		wg += r[0]
		sg += r[1]
		if r[1] > r[0]:
			wins += 1
		check(r[0] <= 7 and r[1] <= 7 and r[0] >= 0 and r[1] >= 0, "scores in 0..7")
	check(sg > wg, "stronger side scores more on average (%d vs %d)" % [sg, wg])
	between(float(sg + wg) / 400.0, 1.8, 4.0, "goals per match in a football range")
	check(wins > 100, "stronger side wins often (%d / 400)" % wins)
	done()


func test_team_summaries() -> void:
	var db := _db()
	var tl := db.team_lines("c_mer")
	for k in ["att", "mid", "def", "gk", "ovr"]:
		between(float(tl[k]), 40.0, 99.0, "line rating %s" % k)
	check(int(tl["ovr"]) == db.team_rating("c_mer"), "overall line equals the XI rating")
	var star := db.star_player("c_mer")
	check(star != null and not star.is_keeper(), "star player is an outfield player")
	for id in db.squad_part("c_mer", "starting"):
		var r := db.player(str(id))
		if not r.is_keeper():
			check(r.overall <= star.overall, "star is the best outfield starter")
	done()
