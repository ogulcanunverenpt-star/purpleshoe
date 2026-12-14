class_name AISim
extends RefCounted
## Headless AI-vs-AI match runner + metrics (shared by tests/ai_sim.gd and
## tests/test_ai.gd). Deterministic for a given seed and options.


static func build(seed_value: int, args: Dictionary, half_seconds: float = 300.0) -> Dictionary:
	var ball := Ball.new()
	ball.world = BallWorld.create_stadium()
	var ctx := SimContext.new(ball, seed_value)
	var rules := MatchRules.new(ctx, half_seconds)
	var teams := [ClubLibrary.make(int(args.get("home", "0"))), ClubLibrary.make(int(args.get("away", "1")))]
	var five := str(args.get("format", "11v11")) == "5v5"
	var fs: Array[Formation] = [
		Formation.create("5v5" if five else str(args.get("home-formation", "4-3-3"))),
		Formation.create("5v5" if five else str(args.get("away-formation", "4-4-2")))]
	var dl := int(args.get("difficulty", "2"))
	var profiles: Array = [AIProfile.for_level(int(args.get("home-difficulty", str(dl)))), AIProfile.for_level(int(args.get("away-difficulty", str(dl))))]
	var tactics: Array = [TeamTactics.preset(str(args.get("home-tactics", "Balanced"))), TeamTactics.preset(str(args.get("away-tactics", "Balanced")))]
	MatchFactory.build(ctx, rules, teams, fs, -1, 1.0, profiles, tactics)
	return {"ctx": ctx, "rules": rules, "ball": ball}


static func run(seed_value: int, seconds: float, args: Dictionary) -> Dictionary:
	var half := float(args.get("half", str(seconds * 0.5)))
	var m := build(seed_value, args, half)
	var ctx: SimContext = m["ctx"]
	var rules: MatchRules = m["rules"]
	var acc := {
		"seed": seed_value, "seconds": seconds, "pass_len": [0.0, 0.0], "pass_fwd": [0, 0], "pass_n": [0, 0],
		"shot_dist": [0.0, 0.0], "line": [0.0, 0.0], "line_n": [0, 0], "length_def": [0.0, 0.0], "width_def": [0.0, 0.0],
		"length_att": [0.0, 0.0], "att_n": [0, 0], "pressure": [0.0, 0.0], "pressure_n": [0, 0], "crowd": [0.0, 0.0], "crowd_n": 0,
		"max_dead": 0.0, "max_dead_at": "", "in_play": 0.0, "stuck": 0, "outcomes": {}, "stuck_names": [], "calib": {},
	}
	var pend := {}
	var outcomes: Dictionary = acc["outcomes"]
	ctx.events.kicked.connect(func(pl: Node3D, k: int, _pw: float) -> void:
		if k in [KickRequest.Kind.GROUND_PASS, KickRequest.Kind.THROUGH_PASS, KickRequest.Kind.LOB_PASS, KickRequest.Kind.CROSS]:
			pend["k"] = pl
			pend["r"] = ctx.pass_receiver
			pend["kind"] = KickRequest.kind_name(k)
			pend["p"] = float(pl.get_meta("pass_p", -1.0))
			pl.set_meta("pass_p", -1.0)
		else:
			pend.clear())
	ctx.events.possession_changed.connect(func(nh: Node3D, _o: Node3D) -> void:
		if nh == null or not pend.has("k"):
			return
		var kp := pend["k"] as FootballPlayer
		var key := ""
		if nh == kp:
			key = "back-to-passer"
		elif nh == pend["r"]:
			key = "ok"
		elif (nh as FootballPlayer).team_id == kp.team_id:
			key = "ok-other"
		else:
			key = "LOST"
		var pp := float(pend.get("p", -1.0))
		if pp >= 0.0:
			var bin := "cal%d" % mini(int(pp * 5.0), 4)
			var ok := 1 if key in ["ok", "ok-other"] else 0
			var c: Array = acc["calib"].get(bin, [0, 0])
			c[0] += 1
			c[1] += ok
			acc["calib"][bin] = c
		key = "%s %s" % [pend["kind"], key]
		outcomes[key] = int(outcomes.get(key, 0)) + 1
		pend.clear())
	rules.restart_awarded.connect(func(_k: int, _t: int, _sp: Vector3) -> void:
		if pend.has("k"):
			var key := "%s OUT" % pend["kind"]
			outcomes[key] = int(outcomes.get(key, 0)) + 1
			pend.clear())
	ctx.events.kicked.connect(func(pl: Node3D, k: int, _pw: float) -> void:
		var p := pl as FootballPlayer
		if p == null:
			return
		var s := ctx.attack_side(p.team_id)
		if k in [KickRequest.Kind.GROUND_PASS, KickRequest.Kind.THROUGH_PASS, KickRequest.Kind.LOB_PASS, KickRequest.Kind.CROSS]:
			var r := ctx.pass_receiver as FootballPlayer
			if r != null:
				acc["pass_len"][p.team_id] += (r.position - p.position).length()
				acc["pass_n"][p.team_id] += 1
				if (r.position.x - p.position.x) * s > 3.0:
					acc["pass_fwd"][p.team_id] += 1
		elif k in [KickRequest.Kind.SHOT, KickRequest.Kind.FINESSE_SHOT, KickRequest.Kind.CHIP_SHOT]:
			acc["shot_dist"][p.team_id] += (FieldDims.goal_centre(s) - p.position).length())
	var last_kick := {}
	ctx.events.kicked.connect(func(pl: Node3D, k: int, _pw: float) -> void:
		last_kick["p"] = pl
		last_kick["k"] = KickRequest.kind_name(k)
		last_kick["pos"] = (pl as Node3D).position
		last_kick["t"] = ctx.time)
	if args.has("verbose"):
		rules.goal_scored.connect(func(team: int, scorer: Node3D, og: bool) -> void:
			var keeper := ctx.goalkeeper_defending(ctx.attack_side(team))
			print("   GOAL t=%.0f team %d og=%s last kick %s by %s from %s (%.1fs before); keeper %s at %s" % [ctx.time, team, og,
				last_kick.get("k", "?"), (last_kick["p"] as Node3D).name if last_kick.has("p") else "?",
				(last_kick.get("pos", Vector3.ZERO) as Vector3).snapped(Vector3.ONE), ctx.time - float(last_kick.get("t", 0.0)),
				keeper.ai_state if keeper else "-", keeper.position.snapped(Vector3(0.1, 0.1, 0.1)) if keeper else Vector3.ZERO]))
	rules.begin(0)
	var dt := 1.0 / 120.0
	var steps := int(seconds / dt)
	var t0 := Time.get_ticks_usec()
	var dead := 0.0
	var sample := 0
	var last_pos := {}
	var still := {}
	var live_ticks := 0
	for i in steps:
		ctx.tick(dt)
		if rules.phase == MatchRules.Phase.HALF_TIME and rules.half == 1:
			rules.start_second_half()
		if rules.phase == MatchRules.Phase.FULL_TIME:
			break
		var live := rules.phase == MatchRules.Phase.PLAYING
		if args.has("trace") and i % 15 == 0:
			var tr := str(args["trace"]).split(":")
			if ctx.time >= float(tr[0]) and ctx.time <= float(tr[1]):
				var h := ctx.possession.holder
				var kp := ctx.goalkeeper_defending(-ctx.attack_side(1))
				print("   t=%.2f %s ball %s v %s holder %s held_by %s K1 %s %s %s" % [ctx.time, MatchRules.Phase.keys()[rules.phase], ctx.ball.state.position.snapped(Vector3(0.1, 0.1, 0.1)),
					ctx.ball.state.velocity.snapped(Vector3(0.1, 0.1, 0.1)), h.name if h else "-", (ctx.ball.held_by as Node3D).name if ctx.ball.held_by else "-",
					kp.ai_state if kp else "", kp.position.snapped(Vector3(0.1, 0.1, 0.1)) if kp else "", FootballPlayer.Action.keys()[kp.action] if kp else ""])
		if rules.phase in [MatchRules.Phase.STOPPED, MatchRules.Phase.SETUP, MatchRules.Phase.WAIT_RESTART]:
			dead += dt
			if dead > float(acc["max_dead"]):
				acc["max_dead"] = dead
				acc["max_dead_at"] = "%s %s t=%.0f" % [MatchRules.Phase.keys()[rules.phase], MatchRules.RESTART_NAMES[rules.restart], ctx.time]
		else:
			dead = 0.0
		if live:
			acc["in_play"] += dt
			live_ticks += 1
		sample += 1
		if sample % 12 != 0 or not live:
			continue
		# 10 Hz samples of shape / pressure / crowding.
		var holder := ctx.possession.holder
		var poss_team := ctx.possession.team_in_possession()
		var bpos := ctx.ball.ground_position()
		for t in 2:
			var s := ctx.attack_side(t)
			var xs: Array[float] = []
			var zs: Array[float] = []
			var near := 0
			for p in ctx.players:
				if p.team_id != t or p.role != FootballPlayer.Role.OUTFIELD or not p.visible:
					continue
				xs.append(p.position.x * s)
				zs.append(p.position.z)
				if (p.position - bpos).length() < 10.0:
					near += 1
			if xs.is_empty():
				continue
			xs.sort()
			zs.sort()
			acc["crowd"][t] += near
			if poss_team >= 0 and poss_team != t:
				acc["line"][t] += xs[0] + FieldDims.HALF_LENGTH
				acc["line_n"][t] += 1
				acc["length_def"][t] += xs[xs.size() - 1] - xs[0]
				acc["width_def"][t] += zs[zs.size() - 1] - zs[0]
			elif poss_team == t:
				acc["length_att"][t] += xs[xs.size() - 1] - xs[0]
				acc["att_n"][t] += 1
			if holder != null and holder.team_id != t and holder.role == FootballPlayer.Role.OUTFIELD:
				var nd := INF
				for p in ctx.players:
					if p.team_id == t:
						nd = minf(nd, (p.position - holder.position).length())
				acc["pressure"][t] += nd
				acc["pressure_n"][t] += 1
		acc["crowd_n"] += 1
		# Stuck players: an outfield player who has not moved 0.5 m in 20 s of play.
		if sample % 2400 == 0:
			var mostly_live := live_ticks > 2200
			live_ticks = 0
			for p in ctx.players:
				if not mostly_live:
					last_pos[p] = p.position
					continue
				if p.role == FootballPlayer.Role.OUTFIELD and not p.sent_off and last_pos.has(p) and (p.position - last_pos[p]).length() < 0.5:
					still[p] = int(still.get(p, 0)) + 1
					acc["stuck_names"].append("%s %s %s" % [p.name, p.ai_state, p.position.snapped(Vector3.ONE)])
				last_pos[p] = p.position
	var us := Time.get_ticks_usec() - t0
	acc["ms_per_tick"] = float(us) / 1000.0 / float(maxi(steps, 1))
	acc["score"] = [rules.score[0], rules.score[1]]
	acc["stats"] = [rules.stats[0].duplicate(), rules.stats[1].duplicate()]
	acc["possession"] = [rules.possession_percent(0), rules.possession_percent(1)]
	acc["stuck"] = still.size()
	acc["sim_seconds"] = ctx.time
	return acc


## Per-team summary values (rates per 90 simulated minutes).
static func summary(m: Dictionary) -> Array:
	var out: Array = []
	var per90 := 5400.0 / maxf(float(m["sim_seconds"]), 1.0)
	for t in 2:
		var st: Dictionary = m["stats"][t]
		var passes := int(st["passes"])
		var comp := int(st["passes_completed"])
		var shots := int(st["shots"])
		out.append({
			"possession": int(m["possession"][t]),
			"passes_90": passes * per90,
			"pass_pct": 100.0 * comp / maxf(passes, 1.0),
			"fwd_pass_pct": 100.0 * int(m["pass_fwd"][t]) / maxf(int(m["pass_n"][t]), 1.0),
			"pass_len": float(m["pass_len"][t]) / maxf(int(m["pass_n"][t]), 1.0),
			"shots_90": shots * per90,
			"on_target_90": int(st["on_target"]) * per90,
			"shot_dist": float(m["shot_dist"][t]) / maxf(shots, 1.0),
			"goals_90": int(st["goals"]) * per90,
			"fouls_90": int(st["fouls"]) * per90,
			"cards_90": (int(st["yellow"]) + int(st["red"])) * per90,
			"offsides_90": int(st["offsides"]) * per90,
			"line": float(m["line"][t]) / maxf(int(m["line_n"][t]), 1.0),
			"length_def": float(m["length_def"][t]) / maxf(int(m["line_n"][t]), 1.0),
			"width_def": float(m["width_def"][t]) / maxf(int(m["line_n"][t]), 1.0),
			"length_att": float(m["length_att"][t]) / maxf(int(m["att_n"][t]), 1.0),
			"pressure": float(m["pressure"][t]) / maxf(int(m["pressure_n"][t]), 1.0),
			"crowd": float(m["crowd"][t]) / maxf(int(m["crowd_n"]), 1.0),
		})
	return out


static func format(m: Dictionary) -> String:
	var s := summary(m)
	var lines := PackedStringArray()
	lines.append("== seed %s  score %s  in-play %.0f%%  max dead-ball %.1f s (%s)  stuck players %d  %.2f ms/tick" % [m["seed"], m["score"],
		100.0 * float(m["in_play"]) / maxf(float(m["sim_seconds"]), 1.0), m["max_dead"], m["max_dead_at"], m["stuck"], m["ms_per_tick"]])
	var oc: Dictionary = m.get("outcomes", {})
	var keys := oc.keys()
	keys.sort()
	var ol := PackedStringArray()
	for k in keys:
		ol.append("%s=%d" % [k, oc[k]])
	lines.append("   passes: " + ", ".join(ol))
	var cal: Dictionary = m.get("calib", {})
	var cl := PackedStringArray()
	for b in 5:
		var c: Array = cal.get("cal%d" % b, [0, 0])
		if int(c[0]) > 0:
			cl.append("P%.1f-%.1f: %d%% of %d" % [b * 0.2, b * 0.2 + 0.2, int(100.0 * c[1] / c[0]), c[0]])
	lines.append("   pass P calibration: " + ", ".join(cl))
	if not (m.get("stuck_names", []) as Array).is_empty():
		lines.append("   stuck: " + ", ".join(PackedStringArray(m["stuck_names"])))
	lines.append("   %-26s %10s %10s" % ["(per 90 sim minutes)", "T0", "T1"])
	for key in ["possession", "passes_90", "pass_pct", "fwd_pass_pct", "pass_len", "shots_90", "on_target_90", "shot_dist", "goals_90",
			"fouls_90", "cards_90", "offsides_90", "line", "length_def", "width_def", "length_att", "pressure", "crowd"]:
		lines.append("   %-26s %10.1f %10.1f" % [key, float(s[0][key]), float(s[1][key])])
	return "\n".join(lines)


## Mean of several runs (same shape as one run, for format()).
static func mean(runs: Array) -> Dictionary:
	var out: Dictionary = runs[0].duplicate(true)
	out["seed"] = "MEAN(%d)" % runs.size()
	for key in ["pass_len", "pass_fwd", "pass_n", "shot_dist", "line", "line_n", "length_def", "width_def", "length_att", "att_n", "pressure", "pressure_n", "crowd"]:
		for t in 2:
			var v := 0.0
			for r in runs:
				v += float(r[key][t])
			out[key][t] = v
	for key in ["crowd_n", "in_play", "sim_seconds"]:
		var v2 := 0.0
		for r in runs:
			v2 += float(r[key])
		out[key] = v2
	for t in 2:
		for k in out["stats"][t].keys():
			var v3 := 0.0
			for r in runs:
				v3 += float(r["stats"][t][k])
			out["stats"][t][k] = v3
		var pv := 0.0
		for r in runs:
			pv += float(r["possession"][t])
		out["possession"][t] = pv / runs.size()
	var mx := 0.0
	var tick := 0.0
	var stuck := 0
	for r in runs:
		mx = maxf(mx, float(r["max_dead"]))
		tick += float(r["ms_per_tick"]) / runs.size()
		stuck += int(r["stuck"])
	out["max_dead"] = mx
	out["ms_per_tick"] = tick
	out["stuck"] = stuck
	out["score"] = "-"
	out["max_dead_at"] = "max over runs"
	return out
