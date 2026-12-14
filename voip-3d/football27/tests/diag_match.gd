extends SceneTree
## Diagnostic: headless AI-vs-AI match without rendering; prints a timeline.
##   run_godot.ps1 -- --headless -s res://football27/tests/diag_match.gd -- --seconds=120 --format=11v11

func _initialize() -> void:
	FootballDB.use_user_override = false   # always the shipped database
	var args := {}
	for a in OS.get_cmdline_user_args():
		var kv: PackedStringArray = a.trim_prefix("--").split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "true"
	var seconds := float(args.get("seconds", "60"))
	var five: bool = args.get("format", "11v11") == "5v5"
	var ball := Ball.new()
	ball.world = BallWorld.create_stadium()
	var ctx := SimContext.new(ball, int(args.get("seed", "7")))
	var rules := MatchRules.new(ctx, float(args.get("half", "600")))
	var teams := [ClubLibrary.make(0), ClubLibrary.make(1)]
	var fs: Array[Formation] = [Formation.create("5v5" if five else "4-3-3"), Formation.create("5v5" if five else "4-4-2")]
	MatchFactory.build(ctx, rules, teams, fs)
	var log := []
	rules.goal_scored.connect(func(t: int, s: Node3D, og: bool) -> void: log.append("GOAL t%d %s og=%s" % [t, (s as FootballPlayer).name if s else "?", og]))
	rules.restart_awarded.connect(func(k: int, t: int, sp: Vector3) -> void: log.append("restart %s t%d (%.0f,%.0f)" % [MatchRules.RESTART_NAMES[k], t, sp.x, sp.z]))
	rules.foul_called.connect(func(o: Node3D, _v: Node3D, c: int, _r: int) -> void: log.append("foul %s card %d" % [o.name, c]))
	rules.offside_called.connect(func(p: Node3D) -> void: log.append("offside %s" % p.name))
	var kicks := {}
	ctx.events.kicked.connect(func(_p: Node3D, k: int, _pw: float) -> void: kicks[KickRequest.kind_name(k)] = kicks.get(KickRequest.kind_name(k), 0) + 1)
	var pend := {}
	var outcomes := {}
	ctx.events.kicked.connect(func(pl: Node3D, k: int, _pw: float) -> void:
		if k in [KickRequest.Kind.GROUND_PASS, KickRequest.Kind.THROUGH_PASS, KickRequest.Kind.LOB_PASS, KickRequest.Kind.CROSS]:
			pend["k"] = pl
			pend["r"] = ctx.pass_receiver
			pend["kind"] = KickRequest.kind_name(k)
			pend["t"] = ctx.time
			pend["d"] = (ctx.pass_receiver.position - pl.position).length() if ctx.pass_receiver else -1.0
		else:
			pend.clear())
	ctx.events.possession_changed.connect(func(nh: Node3D, _o: Node3D) -> void:
		if nh == null or not pend.has("k"):
			return
		var k: FootballPlayer = pend["k"]
		var key := ""
		if nh == k:
			key = "%s back-to-kicker" % pend["kind"]
		elif nh == pend["r"]:
			key = "%s ok-intended" % pend["kind"]
		elif (nh as FootballPlayer).team_id == k.team_id:
			key = "%s ok-other" % pend["kind"]
		else:
			key = "%s LOST" % pend["kind"]
		outcomes[key] = outcomes.get(key, 0) + 1
		if args.has("verbose") and key.ends_with("LOST"):
			print("   lost %s d=%.0f after %.1fs by %s" % [key, pend["d"], ctx.time - pend["t"], nh.name])
		pend.clear())
	rules.restart_awarded.connect(func(_k: int, _t: int, _sp: Vector3) -> void:
		if pend.has("k"):
			outcomes["%s OUT/STOP" % pend["kind"]] = outcomes.get("%s OUT/STOP" % pend["kind"], 0) + 1
			pend.clear())
	rules.begin(0)
	var dt := 1.0 / 120.0
	var t0 := Time.get_ticks_msec()
	var steps := int(seconds / dt)
	var dead := 0.0
	var max_dead := 0.0
	var zones := {}
	var shots := [0, 0]
	var on_t := [0, 0]
	ctx.events.kicked.connect(func(pl: Node3D, k: int, _pw: float) -> void:
		if KickRequest.is_shot_kind(k):
			shots[(pl as FootballPlayer).team_id] += 1)
	ctx.events.keeper_save.connect(func(kp: Node3D, _c: bool) -> void: on_t[1 - (kp as FootballPlayer).team_id] += 1)
	rules.goal_scored.connect(func(t: int, _s: Node3D, og: bool) -> void:
		if not og:
			on_t[t] += 1)
	for i in steps:
		if rules.phase == MatchRules.Phase.HALF_TIME:
			rules.start_second_half()
		if rules.phase == MatchRules.Phase.FULL_TIME:
			break
		ctx.tick(dt)
		var hh := ctx.possession.holder
		if hh != null and rules.phase == MatchRules.Phase.PLAYING:
			var zx := hh.position.x * ctx.attack_side(hh.team_id)
			var zone := "own3rd" if zx < -17.5 else ("mid3rd" if zx < 17.5 else "final3rd")
			zones[zone] = zones.get(zone, 0.0) + dt
		if rules.phase in [MatchRules.Phase.STOPPED, MatchRules.Phase.SETUP, MatchRules.Phase.WAIT_RESTART]:
			dead += dt
			max_dead = maxf(max_dead, dead)
		else:
			dead = 0.0
		if args.has("stamina") and i % 3600 == 0:
			var line := "t=%4.0f (%s)" % [i * dt, rules.clock_text()]
			for tm in 2:
				var mn := 1.0
				var tot := 0.0
				var n := 0
				for q in ctx.players:
					if q.team_id == tm and q.role == FootballPlayer.Role.OUTFIELD:
						mn = minf(mn, q.stamina)
						tot += q.stamina
						n += 1
				line += "  T%d mean %.2f min %.2f" % [tm, tot / maxf(1, n), mn]
			print(line)
		if i % 240 == 0 and args.has("timeline"):
			var h := ctx.possession.holder
			var bp := ctx.ball.state.position
			print("t=%5.1f %-12s ball(%6.1f,%5.1f,%6.1f) v=%4.1f holder=%s ht=%.1f chaser0=%s chaser1=%s" % [i * dt, MatchRules.Phase.keys()[rules.phase], bp.x, bp.y, bp.z,
				ctx.ball.state.velocity.length(), h.name if h else "-", ctx.possession.holder_time,
				ctx.brains[0].chaser.name if ctx.brains[0].chaser else "-", ctx.brains[1].chaser.name if ctx.brains[1].chaser else "-"])
			for l in log:
				print("      ", l)
			log.clear()
	var ms := Time.get_ticks_msec() - t0
	print("score %d-%d  shots %s  on target %s  kicks %s" % [rules.score[0], rules.score[1], shots, on_t, kicks])
	print("pass outcomes %s" % outcomes)
	print("longest dead-ball spell %.1f s" % max_dead)
	print("possession by zone %s" % zones)
	for t in 2:
		print("T%d %s" % [t, rules.stats[t]])
	print("sim %.0f s in %d ms (%.2f ms/tick)" % [seconds, ms, float(ms) / steps])
	quit()
