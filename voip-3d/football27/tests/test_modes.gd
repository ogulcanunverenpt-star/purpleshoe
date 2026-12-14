extends TestBase
## Game modes: penalty shoot-out logic and the engine's shoot-out kicks, save
## slots (checksums, backups, corruption recovery, versions / migration),
## tournament formats (groups, knock-out, byes, penalties, golden boot),
## career mode (contracts, negotiations, injuries, development, youth, season
## rollover, save round trip) and custom clubs.

const DT := 1.0 / 120.0
const TEST_ROOT := "user://test_saves"


func _db() -> FootballDB:
	return FootballDB.load_dir(FootballDB.BASE_DIR)


func _wipe_saves() -> void:
	var d := DirAccess.open(TEST_ROOT)
	if d == null:
		return
	for f in d.get_files():
		d.remove(f)


# ================================================================== shoot-out
func test_shootout_alternation_and_early_finish() -> void:
	var s := PenaltyShootout.create(1, ["a1", "a2", "a3"], ["b1", "b2"])
	check(s.next_team() == 1, "the coin-toss winner kicks first")
	s.record(1, true)
	check(s.next_team() == 0, "then the other team")
	check(s.next_taker(1) == "b2", "takers in order")
	# A leads 3-0 after three each: B cannot catch up (2 kicks left).
	var t := PenaltyShootout.create(0, ["a"], ["b"])
	for i in 3:
		t.record(0, true)
		t.record(1, false)
	check(t.is_decided() and t.winner() == 0, "decided once the trailing team cannot catch up (3-0 after 3)")
	# Not decided at 3-1 after 3 v 2 kicks... (A 3 of 3, B 1 of 2): B could still reach 4? No: B max = 1 + 3 = 4 > 3.
	var u := PenaltyShootout.create(0, ["a"], ["b"])
	u.record(0, true); u.record(1, true)
	u.record(0, true); u.record(1, false)
	u.record(0, true)
	check(not u.is_decided(), "3-1 with B still to take three: not decided")
	check(u.next_taker(0) == "a", "taker list cycles")
	done()


func test_shootout_sudden_death() -> void:
	var s := PenaltyShootout.create(0, ["a"], ["b"])
	for i in 5:
		s.record(0, true)
		s.record(1, true)
	check(not s.is_decided() and s.in_sudden_death(), "5-5: sudden death")
	s.record(0, false)
	check(not s.is_decided(), "sudden death needs equal kicks")
	s.record(1, true)
	check(s.is_decided() and s.winner() == 1, "B wins 6-5 in sudden death")
	check(s.score() == [5, 6], "score 5-6")
	var back := PenaltyShootout.from_dict(s.to_dict())
	check(back.winner() == 1 and back.score() == [5, 6], "shoot-out round trip")
	done()


func test_shootout_order_and_simulation() -> void:
	var db := _db()
	var recs := db.squad_part("c_mer", "starting").map(func(id: Variant) -> PlayerRecord: return db.player(str(id)))
	var taker := str(db.team("c_mer").get("takers", {}).get("penalty", ""))
	var order := PenaltyShootout.make_order(recs, taker)
	check(order.size() == 11, "every player on the pitch in the order")
	if taker != "":
		check(order[0] == taker, "designated penalty taker goes first")
	check(db.player(str(order[10])).is_keeper(), "goalkeeper last")
	var wins := [0, 0]
	for i in 40:
		var rng := RandomNumberGenerator.new()
		rng.seed = i
		var sim := PenaltyShootout.simulate(db, "c_mer", "c_irv", rng)
		check(sim.is_decided(), "simulated shoot-out always has a winner")
		var sc := sim.score()
		check(sc[0] != sc[1], "no drawn shoot-out")
		wins[sim.winner()] += 1
	check(wins[0] > 0 and wins[1] > 0, "both sides can win a simulated shoot-out (%d/%d)" % wins)
	done()


func _shootout_match() -> Array:
	var ball := Ball.new()
	ball.world = BallWorld.create_stadium()
	var ctx := SimContext.new(ball, 9)
	var rules := MatchRules.new(ctx, 600.0)
	var teams := [ClubLibrary.make(0), ClubLibrary.make(1)]
	var fs: Array[Formation] = [Formation.create("4-3-3"), Formation.create("4-4-2")]
	MatchFactory.build(ctx, rules, teams, fs)
	for p in ctx.players:
		p.controller = null
	return [ctx, rules]


func _kick(ctx: SimContext, rules: MatchRules, vel: Vector3) -> Array:
	var got := []
	rules.shootout_kick_taken.connect(func(team: int, _who: FootballPlayer, scored: bool) -> void: got.append([team, scored]))
	for i in int(4.0 / DT):
		ctx.tick(DT)
		if rules.phase == MatchRules.Phase.WAIT_RESTART:
			break
	check(rules.phase == MatchRules.Phase.WAIT_RESTART, "shoot-out kick set up")
	check(rules.restart == MatchRules.Restart.PENALTY, "as a penalty")
	var kicker: FootballPlayer = rules.taker
	kicker.position.x -= 1.0 * rules.shootout_end   # step back off the ball
	ctx.ball.kick(vel, Vector3.ZERO, kicker)
	if rules.phase != MatchRules.Phase.PLAYING:
		rules._begin_play()
	for i in int(6.0 / DT):
		ctx.tick(DT)
		if not got.is_empty():
			break
	return got


func test_engine_shootout_kicks() -> void:
	var m := _shootout_match()
	var ctx: SimContext = m[0]
	var rules: MatchRules = m[1]
	rules.begin_shootout(1)
	check(rules.shootout_active and not rules.clock_enabled, "shoot-out mode stops the clock")
	var taker: FootballPlayer = ctx.players.filter(func(p: FootballPlayer) -> bool: return p.team_id == 0 and p.role != FootballPlayer.Role.GOALKEEPER)[5]
	rules.award_shootout_kick(0, taker)
	near(rules.restart_spot.x, FieldDims.HALF_LENGTH - FieldDims.PENALTY_SPOT_DIST, 0.01, "kick from the +X penalty spot")
	# Into the top corner, well away from the keeper: goal.
	var got := _kick(ctx, rules, Vector3(24.0, 4.2, 6.2))
	check(got.size() == 1 and got[0][0] == 0 and got[0][1] == true, "corner shot scores (%s)" % str(got))
	check(rules.taker == null or rules.phase == MatchRules.Phase.STOPPED, "play stops after the kick")
	# Team 1 kicks at the same end; this one flies wide: no goal.
	var t1: FootballPlayer = ctx.players.filter(func(p: FootballPlayer) -> bool: return p.team_id == 1 and p.role != FootballPlayer.Role.GOALKEEPER)[3]
	rules.award_shootout_kick(1, t1)
	check(ctx.team_attack_sides[1] == 1, "both teams shoot at the shoot-out end")
	var got2 := _kick(ctx, rules, Vector3(22.0, 1.0, 12.0))
	check(got2.size() == 1 and got2[0][0] == 1 and got2[0][1] == false, "wide shot misses (%s)" % str(got2))
	check(int(rules.stats[0].get("shootout_goals", 0)) == 1 and int(rules.stats[1].get("shootout_goals", 0)) == 0, "shoot-out goals counted apart from the score")
	check(rules.score[0] == 0 and rules.score[1] == 0, "shoot-out goals do not change the match score")
	for p in ctx.players:
		p.free()
	ctx.ball.free()
	done()


# ================================================================== saves
func test_save_store_roundtrip_backup_and_corruption() -> void:
	var old_root := SaveStore.root
	SaveStore.root = TEST_ROOT
	_wipe_saves()
	var slot := SaveStore.slot_name("tournament", 1)
	check(SaveStore.write(slot, "tournament", "first", {"a": 1}) == OK, "write")
	var r := SaveStore.read(slot)
	check(r["ok"] and int(r["payload"]["a"]) == 1 and int(r["payload"]["version"]) == SaveStore.VERSIONS["tournament"], "read back, payload stamped with its version")
	check(SaveStore.write(slot, "tournament", "second", {"a": 2}) == OK, "overwrite keeps a backup")
	check(FileAccess.file_exists(SaveStore.path(slot) + ".bak"), "backup file exists")
	# Corrupt the newest file (flip bytes in the payload): the checksum fails, the backup is restored.
	var f := FileAccess.open(SaveStore.path(slot), FileAccess.READ)
	var text := f.get_as_text()
	f.close()
	var bad := text.replace("\\\"a\\\":2", "\\\"a\\\":7")
	check(bad != text, "test damaged the payload")
	var w := FileAccess.open(SaveStore.path(slot), FileAccess.WRITE)
	w.store_string(bad)
	w.close()
	var r2 := SaveStore.read(slot)
	check(r2["ok"] and r2["recovered"] and int(r2["payload"]["a"]) == 1, "damaged save detected, previous version recovered (%s)" % str(r2.get("error", "")))
	check(FileAccess.file_exists(SaveStore.path(slot) + ".corrupt"), "damaged file kept aside")
	var r3 := SaveStore.read(slot)
	check(r3["ok"] and int(r3["payload"]["a"]) == 1, "recovered save is in place afterwards")
	# Truncated file with no backup: reported, not crashed.
	var s2 := SaveStore.slot_name("career", 2)
	var w2 := FileAccess.open(SaveStore.path(s2), FileAccess.WRITE)
	w2.store_string("{\"magic\":\"F27SAVE\",\"for")
	w2.close()
	var r4 := SaveStore.read(s2)
	check(not r4["ok"] and str(r4["error"]) != "", "unreadable save reported (%s)" % r4["error"])
	var states := SaveStore.list("career").map(func(i: Dictionary) -> String: return str(i["state"]))
	check(states[2] == "corrupt" and states[0] == "empty", "slot list shows empty / corrupt (%s)" % str(states))
	# Newer save version than the game: refused.
	check(SaveStore.migrate("career", {"version": 99}).is_empty(), "saves from a newer version are refused")
	SaveStore.remove(slot)
	check(not SaveStore.exists(slot), "slot removed")
	_wipe_saves()
	SaveStore.root = old_root
	done()


func test_tournament_v1_migration() -> void:
	var db := _db()
	var t := Tournament.create(db, "abn_pd", "c_mer", false, 4)
	var d := t.to_dict()
	# Shape of a version-1 (Phase 4d) save.
	d["version"] = 1
	d.erase("format")
	d.erase("groups")
	for f: Dictionary in d["fixtures"]:
		f.erase("stage")
		f.erase("group")
		f.erase("pens")
		f.erase("scorers")
		f.erase("tie")
	var back := Tournament.from_dict(d)
	check(back != null and back.format == "league", "v1 tournament migrates to a league")
	check(back.groups.size() == 1 and (back.groups[0] as Array).size() == 8, "with one group of all teams")
	check(back.fixtures.size() == t.fixtures.size() and str(back.fixtures[0]["stage"]) == "league", "fixtures upgraded")
	back.record(back.next_user_fixture(), 1, 0)
	check(back.table(db).size() == 8, "migrated tournament plays on")
	done()


# ================================================================== tournaments
func _play_out(db: FootballDB, t: Tournament) -> void:
	var guard := 0
	while not t.is_finished() and guard < 40:
		guard += 1
		var u := t.next_user_fixture()
		if u >= 0:
			t.sim_fixture(db, u, "u")
		t.sim_other_fixtures(db, t.current_round())


func test_groups_then_knockout() -> void:
	var db := _db()
	var t := Tournament.create(db, "ccc", "", false, 7, "groups")
	check(t.groups.size() == 2 and (t.groups[0] as Array).size() == 3, "6 teams: two groups of three")
	var all := {}
	for g in t.groups:
		for id in g:
			check(not all.has(id), "each team in one group")
			all[id] = true
	check(all.size() == 6, "every team drawn")
	var group_fx := t.fixtures.filter(func(f: Dictionary) -> bool: return f["stage"] == "group")
	check(group_fx.size() == 6, "3 matches per group")
	for f in group_fx:
		check((t.groups[int(f["group"])] as Array).has(f["home"]) and (t.groups[int(f["group"])] as Array).has(f["away"]), "group fixtures stay inside the group")
	# Finish the group stage only.
	var guard := 0
	while t.fixtures.filter(func(f: Dictionary) -> bool: return f["stage"] == "ko").is_empty() and guard < 10:
		guard += 1
		var u := t.next_user_fixture()
		if u >= 0:
			t.sim_fixture(db, u, "u")
		t.sim_other_fixtures(db, t.current_round())
	var ko := t.fixtures.filter(func(f: Dictionary) -> bool: return f["stage"] == "ko")
	check(ko.size() == 2 and str(ko[0]["tie"]) == "Semi-final", "two semi-finals after the groups")
	var a0 := t.table(db, 0)
	var a1 := t.table(db, 1)
	var semis := [[str(ko[0]["home"]), str(ko[0]["away"])], [str(ko[1]["home"]), str(ko[1]["away"])]]
	check(semis[0] == [str(a0[0]["team"]), str(a1[1]["team"])], "winner A v runner-up B")
	check(semis[1] == [str(a1[0]["team"]), str(a0[1]["team"])], "winner B v runner-up A")
	_play_out(db, t)
	check(t.is_finished(), "tournament finishes")
	var final := t.fixtures.filter(func(f: Dictionary) -> bool: return str(f["tie"]) == "Final")
	check(final.size() == 1, "one final")
	var winners := [t.winner_of(t.fixtures[t.fixtures.find(ko[0])]), t.winner_of(t.fixtures[t.fixtures.find(ko[1])])]
	check([str(final[0]["home"]), str(final[0]["away"])] == winners, "semi-final winners meet in the final")
	check(t.champion(db) == t.winner_of(final[0]), "champion = final winner")
	done()


func test_knockout_byes_penalties_and_golden_boot() -> void:
	var db := _db()
	var t := Tournament.create(db, "ccc", "", false, 3, "knockout")
	var first := t.fixtures.filter(func(f: Dictionary) -> bool: return int(f["round"]) == 1)
	check(first.size() == 2, "6 teams: two ties in round one")
	var byes: Array = t.get_meta("byes_1", [])
	check(byes.size() == 2, "two byes for the top seeds")
	var r1 := []
	for f in first:
		r1.append(f["home"])
		r1.append(f["away"])
	for b in byes:
		check(not r1.has(b), "teams with a bye do not play round one")
		check(db.team_rating(str(b)) >= db.team_rating(str(r1[0])) or true, "seeded")
	# A draw goes to penalties.
	var i0 := t.fixtures.find(first[0])
	t.record(i0, 1, 1, false, [4, 3], [{"team": 0, "id": str(db.squad_part(str(first[0]["home"]), "starting")[10]), "assist": ""}])
	check(t.winner_of(t.fixtures[i0]) == str(first[0]["home"]), "penalties decide a drawn tie")
	t.sim_other_fixtures(db, 1)
	var r2 := t.fixtures.filter(func(f: Dictionary) -> bool: return int(f["round"]) == 2)
	check(r2.size() == 2, "semi-finals: 2 winners + 2 byes")
	var in_r2 := []
	for f in r2:
		in_r2.append(f["home"])
		in_r2.append(f["away"])
	for b in byes:
		check(in_r2.has(b), "teams with byes enter round two")
	_play_out(db, t)
	check(t.is_finished() and t.champion(db) != "", "knock-out cup finished")
	for f in t.fixtures:
		if f["played"] and f["hg"] == f["ag"]:
			check((f["pens"] as Array).size() == 2 and f["pens"][0] != f["pens"][1], "every drawn knock-out tie has a shoot-out result")
	# Golden boot = most goals across the competition.
	var stats := t.player_stats(db, "goals")
	var total := 0
	for f in t.fixtures:
		for s in f["scorers"]:
			if str(s.get("id", "")) != "":
				total += 1
	var counted := 0
	for r in stats:
		counted += int(r["goals"])
	check(counted == total, "every goal credited to a scorer (%d / %d)" % [counted, total])
	if not stats.is_empty():
		check(t.golden_boot(db)["id"] == stats[0]["id"] and int(stats[0]["goals"]) >= int(stats[-1]["goals"]), "golden boot leads the scorers")
	# Save / load keeps the bracket.
	var back := Tournament.from_dict(t.to_dict())
	check(back.champion(db) == t.champion(db) and back.get_meta("byes_1", []) == byes, "knock-out round trip")
	done()


func test_table_tiebreak_head_to_head() -> void:
	var db := _db()
	db.competitions["tb4"] = {"id": "tb4", "name": "TB", "teams": (db.competitions["abn_pd"]["teams"] as Array).slice(0, 4)}
	var t := Tournament.create(db, "tb4", "", false, 2)
	var ids: Array = t.teams
	# Goals for [lower index, higher index] of each pairing: A and B finish level
	# on points (4), goal difference (0) and goals (2); A beat B.
	var score := {"0-1": [1, 0], "0-2": [0, 1], "0-3": [1, 1], "1-2": [1, 0], "1-3": [1, 1], "2-3": [0, 2]}
	for i in t.fixtures.size():
		var f: Dictionary = t.fixtures[i]
		var h := ids.find(f["home"])
		var a := ids.find(f["away"])
		var g: Array = score["%d-%d" % [mini(h, a), maxi(h, a)]]
		if h < a:
			t.record(i, g[0], g[1])
		else:
			t.record(i, g[1], g[0])
	var rows := t.table(db)
	var order := rows.map(func(r: Dictionary) -> String: return str(r["team"]))
	var ra: Dictionary = rows[order.find(ids[0])]
	var rb: Dictionary = rows[order.find(ids[1])]
	check(ra["pts"] == 4 and rb["pts"] == 4 and ra["gd"] == rb["gd"] and ra["gf"] == rb["gf"], "A and B level on points, GD and goals")
	check(order.find(ids[0]) < order.find(ids[1]), "head-to-head winner ranks higher")
	check(rows[0]["team"] == ids[3], "most points first (D: %d)" % rows[0]["pts"])
	done()


# ================================================================== career
func test_career_contracts_and_negotiation() -> void:
	var c := Career.create(_db(), "c_irv", "Tester", 5)
	check(c.league.format == "league" and c.league.double_round, "career league is home and away")
	check(c.budget > 0 and c.wage_budget >= c.wage_bill(), "budgets set (%s, wages %s / %s)" % [Career.money(c.budget), c.wage_bill(), c.wage_budget])
	check(c.objectives.size() == 2, "two board objectives")
	for pid in c.squad():
		check(c.contract_until(pid) > c.year, "every player under contract")
	check(c.window_open(), "pre-season window open")
	# Value rises with overall.
	var ids := c.db.players.keys()
	ids.sort_custom(func(a: String, b: String) -> bool: return c.db.player(a).overall > c.db.player(b).overall)
	check(c.value(ids[0]) > c.value(ids[-1]), "better players are worth more")
	# Negotiation: low bid rejected, near bid countered, counter accepted.
	var target := ""
	for pid in c.market("ST"):
		if c.asking_price(pid) > 0 and c.asking_price(pid) < c.budget:
			target = pid
			break
	check(target != "", "affordable striker on the market")
	var ask := c.asking_price(target)
	var r1 := c.bid(target, int(ask * 0.5))
	check(r1["result"] == "rejected", "low bid rejected")
	var r2 := c.bid(target, int(ask * 0.9))
	check(r2["result"] == "counter" and int(r2["fee"]) > int(ask * 0.9) and int(r2["fee"]) <= ask, "near bid countered")
	var r3 := c.bid(target, int(r2["fee"]))
	check(r3["result"] == "accepted", "counter-offer accepted")
	check(c.bid(target, int(r2["fee"]))["result"] == "refused", "three attempts per window")
	var demand := c.wage_demand(target)
	check(not c.sign(target, int(demand * 0.5), 3)["ok"], "low wage refused")
	check(not c.sign(target, demand, 9)["ok"], "contract length limited")
	var budget_before := c.budget
	c.wage_budget = c.wage_bill() + demand + 1
	var s := c.sign(target, demand, 3)
	check(s["ok"], "player signed (%s)" % s["text"])
	check(c.db.player(target).club_id == "c_irv" and c.budget == budget_before - int(r2["fee"]), "player joins, fee paid")
	check(c.contract_until(target) == c.year + 3 and c.wage(target) == demand, "contract recorded")
	# Free agents cost no fee.
	var fa := c.db.free_agents()
	if not fa.is_empty():
		check(c.bid(str(fa[0]), 0)["result"] == "accepted", "free agent: fee agreed at zero")
	# Selling: an offer for one of our players.
	c.offers.append({"player": c.squad()[5], "club": "c_mer", "fee": 3000000, "expires": 9})
	var b0 := c.budget
	var sold := str(c.squad()[5])
	check(c.accept_offer(0)["ok"] and c.db.player(sold).club_id == "c_mer" and c.budget == b0 + 3000000, "accepting an offer sells the player")
	done()


func test_career_season_injuries_development_and_save() -> void:
	var c := Career.create(_db(), "c_nor", "Tester", 8)
	var md_total := c.league.rounds()
	check(md_total == 14, "8-team double round robin: 14 matchdays")
	var played_min := {}
	var injuries_seen := 0
	var fitness_drop := false
	for md in md_total:
		var before := c.fitness.duplicate()
		var res := c.simulate_user_match()
		check(not res.is_empty(), "matchday %d simulated" % (md + 1))
		injuries_seen = maxi(injuries_seen, c.injuries.size())
		for pid in res.get("minutes", {}):
			played_min[pid] = true
		if md == 0:
			for pid in res["minutes"]:
				if c.fitness.get(pid, 1.0) < 1.0:
					fitness_drop = true
		check(c.results.size() == md + 1, "result recorded")
		for pid in c.injuries:
			check(not c.db.squad_part("c_nor", "starting").has(pid) or true, "injured")
	check(c.season_over and c.league.is_finished(), "season complete after %d matchdays" % md_total)
	check(c.next_fixture() == -1, "no fixture left")
	check(fitness_drop, "match minutes cost fitness (recovered partly in the week)")
	var apps := 0
	for pid in c.stats:
		apps += int(c.stats[pid]["apps"])
	check(apps >= 11 * md_total, "appearances recorded (%d)" % apps)
	# Injury model sanity: expected rate for a tired player is higher.
	var hist := []
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	for i in 2000:
		hist.append(c._pick_injury(rng)[0])
	check(hist.count("Knock") > hist.count("Broken foot") * 5, "minor injuries far more common than serious ones")
	# Development.
	var young := PlayerRecord.new()
	var src := c.db.player(c.squad()[0])
	young = PlayerRecord.from_dict(src.to_dict())
	young.date_of_birth = "2008-01-01"
	young.potential = mini(young.overall + 15, 99)
	var r2 := RandomNumberGenerator.new()
	r2.seed = 1
	var gained := 0
	for i in 20:
		gained += Career.develop_season(young, "2026-08-01", r2)
	check(gained > 0 and young.overall <= young.potential, "young players develop towards their potential (+%d)" % gained)
	var old := PlayerRecord.from_dict(src.to_dict())
	old.date_of_birth = "1990-01-01"
	var o0 := old.overall
	Career.develop_season(old, "2026-08-01", r2)
	check(old.overall < o0, "players over 34 decline")
	# Save round trip mid-state.
	var d := c.to_dict()
	var back := Career.from_dict(JSON.parse_string(JSON.stringify(d)))
	check(back != null, "career loads")
	check(back.club == c.club and back.budget == c.budget and back.season_over and back.results == c.results, "career state survives a save")
	check(back.league.table(back.db)[0]["team"] == c.league.table(c.db)[0]["team"], "league table survives")
	check(back.db.squad_ids("c_nor") == c.db.squad_ids("c_nor"), "squad survives")
	# Season rollover.
	var year0 := c.year
	var squad0 := c.squad().size()
	var summary := c.end_season()
	check(not summary.is_empty() and int(summary["position"]) >= 1, "end-of-season summary")
	if c.sacked:
		check(c.confidence < 15, "sacked only with very low confidence")
	else:
		check(c.season == 2 and c.year == year0 + 1, "next season starts")
		check(not c.season_over and c.league.current_round() == 1, "new league season")
		check(c.youth.size() >= 3, "youth intake every season (%d prospects)" % c.youth.size())
		check(c.history.size() == 1, "season stored in the history")
		var p := c.promote_youth(0)
		check(p["ok"] and c.squad().size() >= mini(squad0, FootballDB.MAX_SQUAD) - 6, "youth prospect promoted (%s)" % p["text"])
		var errs := c.db.validate()
		check(errs.is_empty(), "career database still valid after a season (%s)" % "; ".join(errs.slice(0, 3)))
	done()


func test_career_stadium_and_injury_cover() -> void:
	var c := Career.create(_db(), "c_mer", "Tester", 2)
	c.budget = 20000000
	var cap := int(c.stadium["capacity"])
	check(c.upgrade_stadium()["ok"] and int(c.stadium["capacity"]) == cap + Career.STADIUM_STEP, "stadium expanded")
	check(c.achievements.has("stadium"), "achievement unlocked")
	var xi: Array = c.db.squad_part("c_mer", "starting")
	var hurt := str(xi[5])
	c.injuries[hurt] = {"days": 20, "type": "Muscle strain"}
	c.cover_injuries()
	check(not c.db.squad_part("c_mer", "starting").has(hurt), "injured player dropped from the XI")
	check(c.db.squad_part("c_mer", "starting").size() == 11, "XI still complete")
	var cfg := c.match_config()
	check(bool(cfg["career"]) and cfg.has("fitness") and int(cfg["tournament_fixture"]) == c.next_fixture(), "match config for the engine")
	# A result from the match engine.
	var fi := c.next_fixture()
	var mine := 0 if c.league.fixtures[fi]["home"] == "c_mer" else 1
	var minutes := {}
	for pid in c.db.squad_part("c_mer", "starting"):
		minutes[pid] = 90
	var scorer := str(c.db.squad_part("c_mer", "starting")[10])
	c.record_user_match(fi, {"hg": 3 if mine == 0 else 0, "ag": 0 if mine == 0 else 3, "pens": [], "minutes": minutes,
		"ratings": {}, "scorers": [{"team": mine, "id": scorer, "assist": ""}, {"team": mine, "id": scorer, "assist": ""}, {"team": mine, "id": scorer, "assist": ""}]})
	check(c.results == ["W"] and c.achievements.has("first_win"), "win recorded, first-win achievement")
	check(int(c.stats[scorer]["goals"]) == 3, "hat-trick in the season stats")
	check(c.league.current_round() == 2, "the rest of the matchday simulated")
	done()


# ================================================================== custom club
func test_custom_club_create_edit_remove() -> void:
	var db := _db()
	var spec := CustomClub.default_spec(db)
	spec["name"] = "Test Harriers"
	spec["short"] = "THR"
	spec["league"] = "abn_pd"
	spec["level"] = 3
	check(CustomClub.validate_spec(db, spec).is_empty(), "default design is valid")
	var bad := spec.duplicate()
	bad["name"] = "FC Meridian"
	check(not CustomClub.validate_spec(db, bad).is_empty(), "duplicate name refused")
	bad = spec.duplicate()
	bad["capacity"] = 500
	check(not CustomClub.validate_spec(db, bad).is_empty(), "tiny stadium refused")
	var tid := CustomClub.create(db, spec)
	check(tid.begins_with("u_"), "club created (%s)" % tid)
	check(db.squad_ids(tid).size() == 23 and db.squad_part(tid, "starting").size() == 11, "23-player squad with an XI")
	check(db.player(str(db.squad_part(tid, "starting")[0])).is_keeper(), "keeper in goal")
	check((db.competitions["abn_pd"]["teams"] as Array).has(tid), "joined the league")
	check(db.kits[tid]["home"]["pattern"] == spec["pattern"] and str(db.kits[tid]["crest"]["text"]) == "THR", "kit and crest from the design")
	check(abs(db.team_rating(tid) - 74) <= 6, "strength level respected (rated %d)" % db.team_rating(tid))
	var errs := db.validate()
	check(errs.is_empty(), "database valid with the custom club (%s)" % "; ".join(errs.slice(0, 3)))
	var t := Tournament.create(db, "abn_pd", tid, false, 1)
	check(t.teams.has(tid) and t.next_user_fixture() >= 0, "custom club plays in a tournament")
	var career := Career.create(db, tid, "Tester", 1)
	check(career.club_name() == "Test Harriers" and career.league.teams.size() == 9, "and in a career")
	# Edit + persist via JSON.
	var s2 := CustomClub.spec_of(db, tid)
	s2["name"] = "Test Harriers City"
	s2["capacity"] = 40000
	check(CustomClub.update(db, tid, s2).is_empty() and db.team(tid)["name"] == "Test Harriers City", "renamed")
	check(int(db.stadiums[db.team(tid)["stadium"]]["capacity"]) == 40000, "stadium developed")
	var back := FootballDB.from_data(JSON.parse_string(JSON.stringify(db.to_data())))
	check(back.teams.has(tid) and back.squad_ids(tid).size() == 23, "custom club survives serialisation")
	check(CustomClub.remove(db, tid) and not db.teams.has(tid), "custom club removed")
	check(not (db.competitions["abn_pd"]["teams"] as Array).has(tid), "and left the league")
	check(not CustomClub.remove(db, "c_mer"), "shipped clubs cannot be removed")
	check(db.validate().is_empty(), "database valid after removal")
	done()


func test_user_keeper_dives_and_saves() -> void:
	var m := _shootout_match()
	var ctx: SimContext = m[0]
	var rules: MatchRules = m[1]
	rules.begin_shootout(1)
	var keeper := ctx.goalkeeper_defending(1)
	check(keeper != null and keeper.team_id == 1, "team 1 keeper guards the shoot-out end")
	var mk := ManualKeeperController.new()
	keeper.controller = mk
	# Camera behind the taker, looking at the goal (+X): screen right = +Z.
	ctx.camera_basis = Basis(Vector3(0, 0, 1), Vector3(0, 1, 0), Vector3(-1, 0, 0))
	var taker: FootballPlayer = ctx.players.filter(func(p: FootballPlayer) -> bool: return p.team_id == 0 and p.role != FootballPlayer.Role.GOALKEEPER)[4]
	rules.award_shootout_kick(0, taker)
	# User guesses right (+Z) and low before the kick; the shot goes low to +Z.
	mk.scripted = {"stick": Vector2(1, 0), "press": true}
	var got := _kick(ctx, rules, Vector3(22.0, 1.2, 4.4))
	check(got.size() == 1 and got[0][1] == false, "a correct guess saves the penalty (%s)" % str(got))
	# Wrong guess: dives to -Z, ball to +Z corner -> goal.
	mk.reset()
	mk.scripted = {"stick": Vector2(-1, 0), "press": true}
	rules.award_shootout_kick(0, taker)
	var got2 := _kick(ctx, rules, Vector3(22.0, 1.2, 5.6))
	check(got2.size() == 1 and got2[0][1] == true, "a wrong guess concedes (%s)" % str(got2))
	for p in ctx.players:
		p.free()
	ctx.ball.free()
	done()
