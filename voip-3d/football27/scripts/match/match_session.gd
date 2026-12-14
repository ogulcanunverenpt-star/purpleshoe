class_name MatchSession
extends Node3D
## Exhibition match scene (11v11 or 5-a-side): builds stadium, ball, two
## squads in their formations, team brains, match rules, camera, HUD and the
## half-time / full-time screens. The user controls one player of their team
## (switching manual + automatic); everyone else is AI. With --bot both teams
## are AI-controlled (soak tests).

var ctx: SimContext
var rules: MatchRules
var ball: Ball
var stadium: StadiumBuilder
var camera: CameraRig
var hud: HUD
var pause_menu: PauseMenu
var teams: Array[TeamData] = []
var brains: Array[TeamBrain] = []
var human: FootballPlayer = null
var human_team := 0
var config := {}
var subs: Substitutions
var stats: MatchStats
## Tournament fixture index this match decides (-1 = exhibition).
var fixture := -1
## "match" (90 minutes) or "shootout" (straight to kicks from the mark).
var mode := "match"
## Knock-out tie: a draw at full time goes to penalties.
var knockout := false
var shootout_dir: ShootoutDirector = null
var _pens_text := ""
var _pens: Array = []

var _human_ctl: HumanController = null
var _overlay: CanvasLayer = null
var _rng := RandomNumberGenerator.new()
var _switch_cd := 0.0
var _log_timer := 0.0
var _bot_continue := -1.0
var _last_shooter: FootballPlayer = null
var _last_shot_time := -99.0
var _intro: StadiumIntro = null
## Replays: recorder of the visible state, director for instant replays,
## highlight reels and the Replay Theatre (config "replay_file").
var recorder := ReplayRecorder.new()
var director: ReplayDirector
var _replay_wait := -1.0
var _replay_goal := {}
var _theatre := {}
var _highlights_saved := ""
var cinematics: MatchCinematics
var voice: MatchVoice
var _danger := 0.0
var _step_dist := {}
var _step_budget := 0.0
var _quiet_time := 0.0
var _late_said := false
var _board_half := 0


func _ready() -> void:
	var router := get_node_or_null("/root/SceneRouter")
	config = router.match_config.duplicate() if router != null else {}
	if config.has("replay_file"):
		_theatre = HighlightsStore.load_file(str(config["replay_file"]))
		router.match_config.erase("replay_file")
		config.erase("replay_file")
	FootballPlayer.use_avatars = GameSettings.player_models == 1
	_rng.randomize()
	if DebugCapture.args.has("seed"):   # reproducible runs (benchmark, diagnostics)
		_rng.seed = int(str(DebugCapture.args["seed"]))
	var home_i: int = config.get("home", 0)
	var away_i: int = config.get("away", 1)
	if away_i == home_i:
		away_i = (home_i + 1) % ClubLibrary.count()
	# Pre-match line-up edits arrive as a working copy of the database.
	var mdb: FootballDB = router.match_db if router != null and router.match_db != null else FootballDB.shared()
	# Team ids (tournament / career fixtures) win over list indices.
	var home := mdb.team_data(str(config["home_id"])) if config.has("home_id") else ClubLibrary.make(home_i, mdb)
	var away := mdb.team_data(str(config["away_id"])) if config.has("away_id") else ClubLibrary.make(away_i, mdb)
	ClubLibrary.wear(home, str(config.get("home_kit", "home")))
	ClubLibrary.wear(away, str(config.get("away_kit", "home")))
	ClubLibrary.resolve_clash(home, away)
	fixture = int(config.get("tournament_fixture", -1))
	if router == null or (router.tournament == null and router.career == null):
		fixture = -1
	mode = str(config.get("mode", "match"))
	knockout = bool(config.get("knockout", false)) or mode == "shootout"
	teams = [home, away]
	human_team = -1 if (DebugCapture.bot or not _theatre.is_empty()) else int(config.get("human_team", 0))
	var five := str(config.get("format", "11v11")) == "5v5"
	# "club" = the formation / tactics saved in the squad screen (database).
	var fh := str(DebugCapture.args.get("home-formation", config.get("formation", "club")))
	var fa := str(DebugCapture.args.get("away-formation", config.get("away_formation", "club")))
	var f_home := Formation.create("5v5" if five else (home.formation_id if fh == "club" else fh))
	var f_away := Formation.create("5v5" if five else (away.formation_id if fa == "club" else fa))
	if five:
		# 5-a-side uses the first five of the XI in the 5v5 slots; no bench changes.
		home.bench_records.clear()
		away.bench_records.clear()

	var st_id := str(config.get("stadium", StadiumStyle.IDS[clampi(GameSettings.stadium, 0, StadiumStyle.IDS.size() - 1)]))
	if st_id == "home":
		st_id = home.stadium_style if home.stadium_style != "" else "english"
	var st_cfg := {
		"stadium": st_id,
		"time": config.get("time", Atmosphere.TIMES[clampi(GameSettings.time_of_day, 0, 2)]),
		"weather": config.get("weather", Atmosphere.WEATHERS[clampi(GameSettings.weather, 0, 3)]),
		"home_color": home.primary_color, "away_color": away.primary_color,
		"home_name": home.short_name, "away_name": away.short_name,
	}
	stadium = StadiumBuilder.new().configure(DebugCapture.stadium_overrides(st_cfg))
	stadium.name = "Stadium"
	add_child(stadium)
	ball = Ball.new()
	ball.name = "Ball"
	ball.world = BallWorld.create_stadium()
	add_child(ball)
	ctx = SimContext.new(ball, _rng.randi())
	rules = MatchRules.new(ctx, float(config.get("half_seconds", GameSettings.half_real_seconds())))
	rules.extra_time = knockout and mode != "shootout"
	# Difficulty = the computer team's decision quality; the user's AI
	# teammates play at Professional level. Watching: both sides use it.
	var level := GameSettings.difficulty
	if DebugCapture.args.has("difficulty"):
		var dv := str(DebugCapture.args["difficulty"])
		level = AIProfile.NAMES.find(dv.capitalize()) if not dv.is_valid_int() else int(dv)
		level = clampi(level, 0, 4)
	var profiles: Array = [AIProfile.for_level(level), AIProfile.for_level(level)]
	if human_team >= 0:
		profiles[human_team] = AIProfile.for_level(2)
	var th := str(DebugCapture.args.get("home-tactics", config.get("tactics", "club")))
	var ta := str(DebugCapture.args.get("away-tactics", config.get("away_tactics", "club")))
	var tactics: Array = [
		TeamTactics.preset(home.tactics_preset if th == "club" else th),
		TeamTactics.preset(away.tactics_preset if ta == "club" else ta),
	]
	brains = MatchFactory.build(ctx, rules, teams, [f_home, f_away] as Array[Formation], -1, 1.0, profiles, tactics)
	for p in ctx.players:
		add_child(p)
	# Career: players start at their current match fitness.
	var fit: Dictionary = config.get("fitness", {})
	for p: FootballPlayer in ctx.players:
		if fit.has(p.player_id):
			p.stamina = clampf(float(fit[p.player_id]), 0.3, 1.0)
	subs = Substitutions.new(rules, ctx, teams)
	if human_team >= 0:
		subs.ai_teams[human_team] = false
	subs.substituted.connect(_on_substitution)
	stats = MatchStats.new(ctx, rules, teams)

	camera = CameraRig.new()
	camera.name = "Camera"
	camera.ball = ball
	camera.gantry_tele = stadium.style.gantry(FieldDims.HALF_WIDTH + 95.0, 34.0)
	camera.gantry_wide = stadium.style.gantry(FieldDims.HALF_WIDTH + 40.0, 42.0)
	add_child(camera)
	camera.make_current()

	hud = HUD.new()
	add_child(hud)
	var dbg := AIDebugOverlay.new()
	dbg.name = "AIDebug"
	dbg.ctx = ctx
	dbg.difficulty_text = "%s (computer)" % AIProfile.NAMES[level]
	add_child(dbg)
	if DebugCapture.args.has("ai-debug"):
		dbg.set_mode(clampi(int(str(DebugCapture.args["ai-debug"])), 0, 2) if str(DebugCapture.args["ai-debug"]).is_valid_int() else 1)
	hud.minimap.ctx = ctx
	hud.minimap.team_colors = [UITheme.team_tint(home.primary_color), UITheme.team_tint(away.primary_color)]
	hud.setup_match(home.short_name, away.short_name, home.primary_color, away.primary_color)
	hud.auto_hide_help(12.0)

	pause_menu = PauseMenu.new()
	pause_menu.restart_label = "RESTART MATCH"
	pause_menu.context = func() -> String:
		return "%s  %d - %d  %s   ·   %s" % [home.short_name, rules.score[0], rules.score[1], away.short_name, rules.clock_text()]
	pause_menu.restart_requested.connect(func() -> void: SceneRouter.goto_match(config))
	if human_team >= 0 and not five:
		pause_menu.subs = subs
		pause_menu.subs_team = human_team
	add_child(pause_menu)
	if DebugCapture.args.has("open-subs") and pause_menu.subs != null:
		get_tree().create_timer(float(str(DebugCapture.args["open-subs"]))).timeout.connect(func() -> void:
			pause_menu.open()
			pause_menu.open_subs())

	if human_team >= 0:
		_human_ctl = HumanController.new()
		_human_ctl.fallback = OutfieldAI.new(brains[human_team])
		var start := _best_player_near(human_team, Vector3.ZERO)
		_set_human(start)
	else:
		camera.focus_player = null
	camera.attack_side = ctx.attack_side(maxi(human_team, 0))

	director = ReplayDirector.new()
	director.name = "ReplayDirector"
	director.camera = camera
	director.players = ctx.players
	director.ball = ball
	add_child(director)
	director.finished.connect(_on_replay_finished)
	cinematics = MatchCinematics.new()
	cinematics.name = "Cinematics"
	cinematics.camera = camera
	cinematics.players = ctx.players
	cinematics.ball = ball
	cinematics.teams = teams
	cinematics.stadium = stadium
	add_child(cinematics)
	voice = MatchVoice.new()
	voice.name = "Voice"
	voice.hud = hud
	add_child(voice)
	_connect_events()
	rules.begin(0)
	_debug_force_restart(str(DebugCapture.args.get("force-restart", "")))
	AudioBank.set_crowd(true)
	DebugCapture.apply_camera_args(camera)
	if not _theatre.is_empty():
		_start_theatre()
		return
	var want_intro := GameSettings.show_intro and not DebugCapture.bot and not DebugCapture.args.has("capture") \
		and not DebugCapture.args.has("force-restart") and not DebugCapture.args.has("cam-pos")
	if mode == "shootout":
		hud.set_title("Penalty Shoot-out", "%s  v  %s" % [home.team_name, away.team_name])
	if want_intro or DebugCapture.args.has("intro"):
		_intro = StadiumIntro.new()
		add_child(_intro)
		camera.cinematic = true
		hud.visible = false
		_intro.finished.connect(_on_intro_done)
		_intro.start(camera, stadium, "%s  v  %s" % [home.team_name, away.team_name])
	else:
		_on_intro_done()
	DebugCapture.log_event("match started %s vs %s format=%s half_seconds=%.0f" % [home.team_name, away.team_name, "5v5" if five else "11v11", float(config.get("half_seconds", 0.0))])


## Cut-scenes play for people; automated runs only with --cutscenes.
func _cutscenes_on() -> bool:
	if DebugCapture.args.has("cutscenes"):
		return true
	return GameSettings.cutscenes and not DebugCapture.bot and not DebugCapture.args.has("capture") and not DebugCapture.args.has("force-restart")


func _on_intro_done() -> void:
	if mode == "shootout":
		camera.resume(false)
		hud.visible = not DebugCapture.args.has("no-hud")
		AudioBank.play("applause", -6.0)
		_start_shootout()
		return
	if _cutscenes_on():
		hud.visible = false
		var stars := []
		var mdb: FootballDB = SceneRouter.match_db if SceneRouter.match_db != null else FootballDB.shared()
		for t in 2:
			var rec := mdb.star_player(teams[t].team_id) if teams[t].team_id != "" else null
			for p: FootballPlayer in ctx.players:
				if rec != null and p.team_id == t and p.player_id == rec.id:
					stars.append({"player": p, "caption": "%s  ·  Key player  ·  %d overall (internal)" % [teams[t].team_name, rec.overall]})
		DebugCapture.log_event("cutscene walk-out")
		voice.pa("Welcome to %s. Today's match: %s against %s." % [teams[0].stadium_name if teams[0].stadium_name != "" else "the stadium", teams[0].team_name, teams[1].team_name])
		_snap_later("walkout_", [3.0, 8.5, 13.5, 17.0])
		cinematics.walk_out(stars, _kick_off_now)
	else:
		_kick_off_now()


func _kick_off_now() -> void:
	camera.resume(false)
	hud.visible = not DebugCapture.args.has("no-hud")
	AudioBank.play("applause", -6.0)
	voice.event("kick_off", _vctx(null, rules.restart_team))
	AudioBank.play("whistle", -3.0)
	stadium.crowd_event("kickoff", -1)


func _exit_tree() -> void:
	AudioBank.set_crowd(false)


## Debug / visual-inspection hook (--force-restart=corner|freekick|penalty|throwin).
func _debug_force_restart(kind: String) -> void:
	match kind:
		"corner":
			rules.award(MatchRules.Restart.CORNER, 0, Vector3(FieldDims.HALF_LENGTH - 0.4, 0, FieldDims.HALF_WIDTH - 0.4))
		"freekick":
			rules.award(MatchRules.Restart.FREE_KICK, 0, Vector3(30.0, 0, 6.0))
		"penalty":
			rules.award(MatchRules.Restart.PENALTY, 0, Vector3(FieldDims.HALF_LENGTH - FieldDims.PENALTY_SPOT_DIST, 0, 0))
		"throwin":
			rules.award(MatchRules.Restart.THROW_IN, 0, Vector3(15.0, 0, FieldDims.HALF_WIDTH))


# ------------------------------------------------------------------ control
func _set_human(p: FootballPlayer) -> void:
	if p == null or _human_ctl == null:
		return
	if human != null and human != p:
		human.controller = OutfieldAI.new(brains[human_team])
		human.is_human = false
		if human.model != null:
			human.model.set_controlled(false)
		_human_ctl.charging_action = ""
	human = p
	p.controller = _human_ctl
	p.is_human = true
	if p.model != null:
		p.model.set_controlled(true)
	camera.focus_player = p
	hud.minimap.human = p


func _best_player_near(team: int, point: Vector3, exclude: FootballPlayer = null) -> FootballPlayer:
	var best: FootballPlayer = null
	var bd := INF
	for p in ctx.players:
		if p.team_id != team or p == exclude or p.role == FootballPlayer.Role.GOALKEEPER:
			continue
		var d := (p.position - point).length()
		if d < bd:
			bd = d
			best = p
	return best


func _switch_to_best() -> void:
	if human_team < 0:
		return
	var target: FootballPlayer = null
	var brain := brains[human_team]
	if ctx.possession.holder == null and brain.chaser != null and brain.chaser != human:
		target = brain.chaser
	else:
		target = _best_player_near(human_team, ball.ground_position(), human)
	if target != null:
		_set_human(target)
		_switch_cd = 0.4


# ------------------------------------------------------------------ loop
var _prof_t := 0.0


func _physics_process(dt: float) -> void:
	if DebugCapture.args.has("profile"):
		SimContext.profile = true
		_prof_t += dt
		if _prof_t >= 10.0:
			_prof_t = 0.0
			var n := maxi(1, int(SimContext.prof.get("ticks", 1)))
			var parts := []
			for k in SimContext.prof:
				if k != "ticks":
					parts.append("%s %.2f" % [k, float(SimContext.prof[k]) / n / 1000.0])
			print("[profile] ms per tick: ", ", ".join(parts), " | engine physics step %.2f ms, process frame %.2f ms, fps %d" % [
				Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0, Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, Engine.get_frames_per_second()])
			SimContext.prof.clear()
	ctx.camera_basis = camera.global_transform.basis
	if cinematics.posing:
		return
	if _intro != null and _intro.active:
		# Teams wait in their kick-off positions; only their animation runs.
		for p in ctx.players:
			if p.model != null:
				p.model.animate(dt, p)
		return
	if director.active or not _theatre.is_empty():
		return
	if shootout_dir != null and not shootout_dir.running and rules.shootout_active:
		return   # shoot-out over: the scene waits on the result screen
	_switch_cd = maxf(0.0, _switch_cd - dt)
	ctx.tick(dt)
	var _t0 := Time.get_ticks_usec() if SimContext.profile else 0
	recorder.record(ctx.time, dt, ctx.players, ball)
	if SimContext.profile: SimContext._pt("recorder", _t0)
	if DebugCapture.args.has("test-goal") and not has_meta("test_goal_done") and rules.phase == MatchRules.Phase.PLAYING \
			and ctx.time >= float(str(DebugCapture.args["test-goal"])):
		set_meta("test_goal_done", true)
		_debug_force_goal()
	if _replay_wait > 0.0:
		_replay_wait -= dt
		if _replay_wait <= 0.0:
			_start_goal_replay()
	if not rules.shootout_active:
		subs.update(dt)
	if _bot_continue > 0.0:
		_bot_continue -= dt
		if _bot_continue <= 0.0:
			_continue_second_half()
	if DebugCapture.log_events:
		_log_timer += dt
		if _log_timer >= 20.0:
			_log_timer = 0.0
			DebugCapture.log_event("status %s score %d-%d phase=%s %s" % [rules.clock_text(), rules.score[0], rules.score[1],
				MatchRules.Phase.keys()[rules.phase], _stats_line()])


func _process(dt: float) -> void:
	_audio_update(dt)
	var phase_text := ""
	match rules.phase:
		MatchRules.Phase.STOPPED, MatchRules.Phase.SETUP, MatchRules.Phase.WAIT_RESTART:
			phase_text = MatchRules.RESTART_NAMES[rules.restart] + " · " + teams[rules.restart_team].short_name
		MatchRules.Phase.HALF_TIME:
			phase_text = "HALF-TIME"
		MatchRules.Phase.FULL_TIME:
			phase_text = "FULL-TIME"
		MatchRules.Phase.GOAL:
			phase_text = "GOAL"
	var base := rules.period_base(rules.half)
	var board := int(rules.stoppage[rules.half - 1] / 60.0) if rules.game_time >= base - 60.0 and rules.game_time <= base else 0
	if rules.shootout_active and shootout_dir != null:
		var so := shootout_dir.shootout
		var lead := "" if mode == "shootout" else "(%d-%d) " % [rules.score[0], rules.score[1]]
		hud.set_score(so.goals(0), so.goals(1), lead + "PENS", "PENALTIES", 0)
		stadium.set_scoreboard(so.goals(0), so.goals(1), "PENS", "PENALTIES")
	else:
		hud.set_score(rules.score[0], rules.score[1], rules.clock_text(), phase_text, board)
		stadium.set_scoreboard(rules.score[0], rules.score[1], rules.clock_text(), phase_text)
	hud.set_player(human)
	if human != null:
		hud.set_charge(_human_ctl.charging_kind(), _human_ctl.charge, _human_ctl.is_charging())


func _unhandled_input(event: InputEvent) -> void:
	if director.active:
		return
	if event.is_action_pressed("pause") and _overlay == null:
		pause_menu.open()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("camera_toggle"):
		camera.toggle_mode()
		hud.toast("CAMERA: " + GameSettings.CAMERA_NAMES[camera.mode].to_upper())
	elif event.is_action_pressed("toggle_help"):
		hud.toggle_help()
	elif event.is_action_pressed("switch_player") and human != null and rules.is_live() and not rules.shootout_active:
		_switch_to_best()


# ------------------------------------------------------------------ events
func _connect_events() -> void:
	var ev := ctx.events
	ev.kicked.connect(_on_kicked)
	ev.ball_contact.connect(_on_contact)
	ev.keeper_save.connect(_on_save)
	ev.possession_changed.connect(_on_possession)
	ev.tackle.connect(func(t: Node3D, _v: Node3D, ok: bool) -> void:
		if ok:
			AudioBank.play("tackle", -8.0, _rng.randf_range(0.9, 1.1))
			voice.event("tackle", _vctx(t as FootballPlayer))
		if ok:
			AudioBank.play("kick", -8.0, 0.8)
		if t == human:
			hud.toast("TACKLE WON" if ok else "MISSED", UITheme.ACCENT if ok else UITheme.DANGER)
			GameSettings.rumble(0.3, 0.5, 0.18)
		elif _v == human and ok:
			GameSettings.rumble(0.5, 0.2, 0.2))
	ev.header.connect(func(_p: Node3D) -> void: AudioBank.play("bounce", -4.0, 1.2))
	rules.goal_scored.connect(_on_goal)
	ctx.events.kicked.connect(func(pl: Node3D, kind: int, _power: float) -> void:
		if kind in [KickRequest.Kind.SHOT, KickRequest.Kind.FINESSE_SHOT, KickRequest.Kind.CHIP_SHOT]:
			_last_shooter = pl as FootballPlayer
			_last_shot_time = ctx.time)
	rules.restart_awarded.connect(_on_restart)
	rules.phase_changed.connect(func(ph: int) -> void:
		if ph == MatchRules.Phase.HALF_TIME:
			stadium.screen_message("HALF-TIME", 12.0)
			stadium.crowd_event("applause", -1)
		elif ph == MatchRules.Phase.FULL_TIME:
			stadium.screen_message("FULL-TIME", 30.0)
			stadium.crowd_event("applause", -1))
	rules.foul_called.connect(_on_foul)
	rules.offside_called.connect(_on_offside)
	rules.player_sent_off.connect(_on_sent_off)
	rules.advantage_played.connect(func(t: int) -> void: hud.event("ADVANTAGE", teams[t].short_name, UITheme.ACCENT2))
	rules.restart_ready.connect(func(cut: bool) -> void:
		if cut:
			hud.cut_flash())
	rules.half_time.connect(_on_half_time)
	rules.extra_time_started.connect(func(period: int) -> void:
		AudioBank.play("whistle_long", -3.0)
		hud.announce("EXTRA TIME" if period == 3 else "EXTRA TIME · 2ND HALF", "Level at %d-%d" % [rules.score[0], rules.score[1]] if period == 3 else "Change of ends", UITheme.ACCENT, 2.6)
		stadium.screen_message("EXTRA TIME", 8.0)
		DebugCapture.log_event("EXTRA TIME period %d at %d-%d" % [period, rules.score[0], rules.score[1]]))
	rules.full_time.connect(_on_full_time)
	rules.ball_in_play.connect(func(kind: int) -> void:
		DebugCapture.log_event("ball in play from %s" % MatchRules.RESTART_NAMES[kind]))


func _on_kicked(p: Node3D, kind: int, power: float) -> void:
	AudioBank.play("kick_hard" if power > 0.7 else "kick", -2.0 - (1.0 - power) * 6.0, _rng.randf_range(0.92, 1.08))
	var fp := p as FootballPlayer
	if fp != null and KickRequest.is_shot_kind(kind):
		_danger = 1.0
		voice.event("shot", _vctx(fp))
	elif fp != null and kind in [KickRequest.Kind.LOB_PASS, KickRequest.Kind.CROSS] and power > 0.6:
		voice.event("long_pass", _vctx(fp))
	if fp != null and KickRequest.is_shot_kind(kind):
		DebugCapture.log_event("shot %s by %s (team %d)" % [KickRequest.kind_name(kind), fp.display_name, fp.team_id])


func _on_possession(new_holder: Node3D, _old: Node3D) -> void:
	var p := new_holder as FootballPlayer
	if p == null or human_team < 0 or not GameSettings.auto_switch:
		return
	if p.team_id == human_team and p != human and p.role == FootballPlayer.Role.OUTFIELD and _switch_cd <= 0.0:
		_set_human(p)


func _on_save(keeper: Node3D, caught: bool) -> void:
	AudioBank.play("groan", -6.0)
	stadium.crowd_event("save", -1)
	hud.toast("SAVED!" if caught else "PARRIED!", UITheme.ACCENT2)
	AudioBank.play("ooh", -4.0)
	if _last_shooter != null and ctx.time - _last_shot_time < 3.0:
		voice.event("save", _vctx(_last_shooter, -1, {"keeper": (keeper as FootballPlayer).display_name}))
		recorder.mark("save", "Save" + (" from " + _last_shooter.display_name), rules.minute(), ctx.time, (keeper as FootballPlayer).team_id, ctx.players.find(keeper))
	DebugCapture.log_event("keeper %s" % ("catch" if caught else "parry"))


func _on_contact(flags: int, speed: float) -> void:
	if flags & BallPhysics.HIT_POST:
		AudioBank.play("post", -2.0)
		AudioBank.play("groan", -4.0)
		hud.event("WOODWORK", "Off the post!", UITheme.WARN)
		AudioBank.play("ooh", -2.0)
		if _last_shooter != null:
			voice.event("woodwork", _vctx(_last_shooter))
		recorder.mark("woodwork", "Woodwork" + ((" — " + _last_shooter.display_name) if _last_shooter != null else ""), rules.minute(), ctx.time,
			_last_shooter.team_id if _last_shooter != null else -1, ctx.players.find(_last_shooter))
		camera.add_shake(0.4)
		GameSettings.rumble(0.4, 0.4, 0.25)
		DebugCapture.log_event("woodwork")
	elif flags & BallPhysics.HIT_NET and rules.phase != MatchRules.Phase.GOAL:
		AudioBank.play("net", -10.0)
	elif flags & BallPhysics.HIT_GROUND and speed > 2.5:
		AudioBank.play("bounce", linear_to_db(clampf(speed / 18.0, 0.05, 1.0)) - 4.0)
	elif flags & BallPhysics.HIT_BOARD:
		AudioBank.play("bounce", -6.0, 0.7)


func _on_goal(team: int, scorer: Node3D, own_goal: bool) -> void:
	var fp := scorer as FootballPlayer
	var who := fp.display_name if fp != null else ""
	var sub := "%s  %s'" % [who + (" (OG)" if own_goal else ""), rules.minute()]
	hud.announce("GOAL!", "%s  ·  %s" % [teams[team].team_name.to_upper(), sub], teams[team].primary_color.lightened(0.3), 2.2)
	AudioBank.play("net", -2.0)
	AudioBank.play("cheer", -2.0)
	stadium.crowd_event("goal", team)
	camera.add_shake(1.0)
	if _cutscenes_on() and fp != null:
		cinematics.celebrate(fp, 3.4 if not GameSettings.instant_replays else 2.6)
		_snap_later("celebrate_", [1.2])
	if human_team >= 0:
		GameSettings.rumble(0.6, 0.9 if team == human_team else 0.2, 0.6 if team == human_team else 0.3)
	var before_lead := (rules.score[team] - 1) - rules.score[1 - team]
	var ev := "own_goal" if own_goal else ("equaliser" if before_lead == -1 else ("lead_change" if before_lead == 0 and rules.score[team] + rules.score[1 - team] > 2 and _was_behind(team) else "goal"))
	voice.event(ev, _vctx(fp, team))
	AudioBank.chant(9.0)
	if fp != null:
		voice.pa("Goal for %s, scored by number %d, %s. Time: %d minutes." % [teams[team].team_name, fp.shirt_number, fp.display_name, rules.minute()])
	var title := "%s  %d – %d  %s   ·   %s" % [teams[0].short_name, rules.score[0], rules.score[1], teams[1].short_name, sub]
	recorder.mark("goal", "Goal — " + who + (" (OG)" if own_goal else ""), rules.minute(), ctx.time, team, ctx.players.find(fp))
	if GameSettings.instant_replays:
		_replay_goal = {"time": ctx.time, "scorer": ctx.players.find(fp), "side": 1.0 if ball.state.position.x >= 0.0 else -1.0, "title": title}
		_replay_wait = 2.6
	DebugCapture.log_event("GOAL team %d by %s own_goal=%s at %s -> %d-%d" % [team, who, own_goal, rules.clock_text(), rules.score[0], rules.score[1]])
	# body language: scorers celebrate, the other side drops heads
	for q: FootballPlayer in ctx.players:
		var am := q.model as AvatarModel
		if am == null:
			continue
		if q.team_id == team:
			am.emote("fb_celebrate_point" if q == fp and not own_goal else ("ual1_Dance" if _rng.randf() < 0.25 else "fb_celebrate"), 5.0)
		else:
			am.emote("fb_react_concede", 5.0)


func _on_restart(kind: int, team: int, spot: Vector3) -> void:
	if kind != MatchRules.Restart.KICK_OFF:
		AudioBank.play("whistle", -6.0)
	var label: String = MatchRules.RESTART_NAMES[kind]
	if kind in [MatchRules.Restart.THROW_IN, MatchRules.Restart.CORNER, MatchRules.Restart.GOAL_KICK]:
		hud.event(label.to_upper(), teams[team].short_name, UITheme.TEXT)
	if kind == MatchRules.Restart.CORNER:
		voice.event("corner", _vctx(null, team))
	DebugCapture.log_event("restart %s team %d at (%.1f, %.1f)" % [label, team, spot.x, spot.z])
	# a shot that went out for a goal kick: the shooter reacts to the miss
	if kind == MatchRules.Restart.GOAL_KICK and _last_shooter != null and ctx.time - _last_shot_time < 5.0 \
			and _last_shooter.team_id != team and _last_shooter.model is AvatarModel:
		(_last_shooter.model as AvatarModel).emote("fb_react_miss", 2.4)
	if kind == MatchRules.Restart.GOAL_KICK and _last_shooter != null and ctx.time - _last_shot_time < 5.0 and _last_shooter.team_id != team:
		stadium.crowd_event("chance", _last_shooter.team_id)
		AudioBank.play("ooh", -3.0)
		voice.event("miss", _vctx(_last_shooter))
		recorder.mark("chance", "Chance — " + _last_shooter.display_name, rules.minute(), _last_shot_time + 1.0, _last_shooter.team_id, ctx.players.find(_last_shooter))
		_last_shooter = null
	# The user takes his team's set pieces (except goal kicks); the shoot-out
	# director assigns its own takers.
	if team == human_team and not rules.shootout_active and rules.taker != null and rules.taker.role == FootballPlayer.Role.OUTFIELD:
		_set_human(rules.taker)


func _on_foul(offender: Node3D, victim: Node3D, card: int, restart_kind: int) -> void:
	var o := offender as FootballPlayer
	AudioBank.play("tackle", -6.0)
	if restart_kind == MatchRules.Restart.PENALTY:
		voice.event("penalty", _vctx(o, (victim as FootballPlayer).team_id))
	elif card == 2:
		voice.event("red", _vctx(o))
	elif card == 1:
		voice.event("yellow", _vctx(o))
	else:
		voice.event("foul", _vctx(o))
	stadium.crowd_event("foul", -1)
	AudioBank.play("whistle", -3.0)
	if restart_kind == MatchRules.Restart.PENALTY:
		hud.announce("PENALTY!", teams[(victim as FootballPlayer).team_id].team_name.to_upper(), UITheme.DANGER, 1.6)
	hud.event("FOUL", "%s (%s)" % [o.display_name, teams[o.team_id].short_name], UITheme.TEXT)
	if card == 1:
		hud.event("YELLOW CARD", o.display_name, Color(1.0, 0.85, 0.1))
	elif card == 2:
		hud.event("RED CARD", o.display_name, UITheme.DANGER)
	DebugCapture.log_event("foul by %s (team %d) card=%d restart=%s" % [o.display_name, o.team_id, card, MatchRules.RESTART_NAMES[restart_kind]])


func _on_offside(p: Node3D) -> void:
	AudioBank.play("whistle", -4.0)
	hud.event("OFFSIDE", (p as FootballPlayer).display_name, UITheme.ACCENT2)
	voice.event("offside", _vctx(p as FootballPlayer))
	DebugCapture.log_event("offside %s (team %d)" % [(p as FootballPlayer).display_name, (p as FootballPlayer).team_id])


func _on_sent_off(p: Node3D) -> void:
	var fp := p as FootballPlayer
	fp.visible = false
	fp.process_mode = Node.PROCESS_MODE_DISABLED
	DebugCapture.log_event("sent off %s (team %d)" % [fp.display_name, fp.team_id])
	# A dismissed goalkeeper is replaced in goal by an outfield player.
	if fp.role == FootballPlayer.Role.GOALKEEPER:
		var sub := _best_player_near(fp.team_id, FieldDims.goal_centre(rules.own_goal_side(fp.team_id)))
		if sub != null:
			if sub == human:
				_switch_to_best()
			sub.role = FootballPlayer.Role.GOALKEEPER
			var kai := KeeperAI.new()
			kai.brain = brains[fp.team_id]
			kai.profile = brains[fp.team_id].profile
			sub.controller = kai
	if fp == human:
		human = null
		var next := _best_player_near(human_team, ball.ground_position())
		_set_human(next)


func _on_substitution(p: FootballPlayer, off_name: String, on_name: String, team: int) -> void:
	p.rebuild_model()
	if p.model != null:
		p.model.set_controlled(p == human)
	AudioBank.play("whistle", -10.0)
	hud.substitution(teams[team].short_name, UITheme.team_tint(teams[team].primary_color), off_name, on_name)
	stats.on_substitution(p)
	voice.event("substitution", _vctx(null, team, {"player": off_name, "other": on_name}))
	voice.pa("Substitution for %s: number %d, %s, replaces %s." % [teams[team].team_name, p.shirt_number, on_name, off_name])
	DebugCapture.log_event("substitution team %d: %s off (stamina %.2f), %s on (minute %d)" % [team, off_name, float(subs.history[-1][4]), on_name, rules.minute()])


func _on_half_time() -> void:
	AudioBank.play("whistle_long", -3.0)
	AudioBank.play("applause", -4.0)
	voice.event("half_time", _vctx())
	DebugCapture.log_event("HALF-TIME %d-%d %s" % [rules.score[0], rules.score[1], _stats_line()])
	var after := func() -> void:
		_show_overlay("HALF-TIME", false)
		if DebugCapture.bot:
			_bot_continue = 2.0
	if _cutscenes_on():
		hud.visible = false
		_snap_later("halftime_", [2.0])
		cinematics.break_shot("HALF-TIME", _score_line(), after)
	else:
		after.call()


func _on_full_time() -> void:
	AudioBank.play("whistle_long", -2.0)
	AudioBank.play("applause", -2.0)
	if knockout and rules.score[0] == rules.score[1] and shootout_dir == null:
		DebugCapture.log_event("FULL-TIME %d-%d (draw in a knock-out tie) %s" % [rules.score[0], rules.score[1], _stats_line()])
		hud.announce("PENALTIES", "Level after extra time" if rules.went_to_extra_time else "Level after 90 minutes", UITheme.ACCENT, 2.4)
		get_tree().create_timer(2.6).timeout.connect(_start_shootout)
		return
	var winner := 0 if rules.score[0] > rules.score[1] else (1 if rules.score[1] > rules.score[0] else -1)
	voice.event("full_time_win" if winner >= 0 else "full_time_draw", _vctx(null, maxi(winner, 0)))
	recorder.flush(ctx.time)
	if not DebugCapture.bot and GameSettings.save_highlights:
		_highlights_saved = HighlightsStore.save(config, teams[0].team_name, teams[1].team_name, rules.score, recorder.clips)
	DebugCapture.log_event("highlights: %d clips%s" % [recorder.clips.size(), (" saved to " + _highlights_saved) if _highlights_saved != "" else ""])
	DebugCapture.log_event("FULL-TIME %d-%d %s" % [rules.score[0], rules.score[1], _stats_line()])
	var after := func() -> void:
		_show_overlay("FULL-TIME", true)
		if DebugCapture.bot and DebugCapture.args.has("watch-highlights") and not recorder.clips.is_empty():
			get_tree().create_timer(1.0).timeout.connect(func() -> void: _play_reel(recorder.clips.duplicate()))
	if _cutscenes_on():
		hud.visible = false
		# Player of the match (if substituted off, the best-rated player still on the pitch).
		var motm := stats.man_of_the_match()
		var node: FootballPlayer = _node_for(motm)
		if node == null:
			var best := {}
			for t in 2:
				for row: Dictionary in stats.ratings(t):
					if _node_for(row) != null and (best.is_empty() or float(row["rating"]) > float(best["rating"])):
						best = row
			motm = best
			node = _node_for(best)
		_snap_later("fulltime_", [2.0, 6.5])
		cinematics.break_shot("FULL-TIME", _score_line(), func() -> void:
			if node != null:
				DebugCapture.log_event("cutscene player of the match: %s" % node.display_name)
				cinematics.potm(node, motm, after)
			else:
				after.call())
	else:
		after.call()


## Kicks from the penalty mark (standalone mode or a drawn knock-out tie).
func _start_shootout() -> void:
	shootout_dir = ShootoutDirector.new()
	shootout_dir.name = "Shootout"
	shootout_dir.session = self
	add_child(shootout_dir)
	shootout_dir.finished.connect(_on_shootout_finished)
	var first := 0 if _rng.randf() < 0.5 else 1   # the coin toss
	if DebugCapture.args.has("shootout-first"):
		first = clampi(int(str(DebugCapture.args["shootout-first"])), 0, 1)
	_snap_later("shootout_", [6.0, 12.0])
	shootout_dir.start(first)


func _on_shootout_finished(_winner: int, so: PenaltyShootout) -> void:
	_pens = so.score()
	_pens_text = shootout_dir.result_text()
	var w := so.winner()
	hud.announce("%s WIN" % teams[w].team_name.to_upper(), "%d–%d on penalties" % [so.goals(w), so.goals(1 - w)], teams[w].primary_color.lightened(0.3), 3.0)
	stadium.crowd_event("goal", w)
	AudioBank.play("cheer", -2.0)
	for q: FootballPlayer in ctx.players:
		var am := q.model as AvatarModel
		if am != null:
			am.emote("fb_celebrate" if q.team_id == w else "fb_react_concede", 6.0)
	recorder.flush(ctx.time)
	DebugCapture.log_event("FULL-TIME %d-%d, pens %d-%d" % [rules.score[0], rules.score[1], _pens[0], _pens[1]])
	get_tree().create_timer(3.2).timeout.connect(func() -> void: _show_overlay("FULL-TIME" if mode != "shootout" else "SHOOT-OUT", true))


func _continue_second_half() -> void:
	_bot_continue = -1.0
	if _overlay != null:
		_overlay.queue_free()
		_overlay = null
	hud.visible = not DebugCapture.args.has("no-hud")
	rules.start_second_half()
	camera.attack_side = ctx.attack_side(maxi(human_team, 0))
	AudioBank.play("whistle", -3.0)
	voice.event("second_half", _vctx(null, rules.restart_team))
	DebugCapture.log_event("second half started")


## Commentary context for a player / team.
func _vctx(p: FootballPlayer = null, team := -1, extra := {}) -> Dictionary:
	var t := team if team >= 0 else (p.team_id if p != null else 0)
	var d := {"player": p.display_name if p != null else "", "team": teams[t].team_name, "opp": teams[1 - t].team_name,
		"score": "%s %d, %s %d" % [teams[0].short_name, rules.score[0], teams[1].short_name, rules.score[1]], "minute": rules.minute()}
	d.merge(extra, true)
	return d


## True when `team` trailed at some point before the latest goal.
func _was_behind(team: int) -> bool:
	var sc := [0, 0]
	for i in stats.goals.size() - 1:
		var g: Dictionary = stats.goals[i]
		sc[int(g["team"])] += 1
		if sc[1 - team] > sc[team]:
			return true
	return false


## Crowd intensity from danger near goal, footsteps near the camera,
## occasional commentary filler, late-game and added-time lines.
func _audio_update(dt: float) -> void:
	if ball == null or ctx == null:
		return
	var bx := absf(ball.state.position.x)
	var near_goal := clampf(1.0 - (FieldDims.HALF_LENGTH - bx) / 32.0, 0.0, 1.0)
	_danger = maxf(0.0, _danger - dt * 0.35)
	var live := rules.phase == MatchRules.Phase.PLAYING or director.active
	AudioBank.set_intensity(maxf(near_goal * near_goal * (1.0 if live else 0.3), _danger))
	# footsteps (players near the camera only, rate limited)
	_step_budget = minf(_step_budget + dt * 40.0, 4.0)
	var cam_pos := camera.global_position
	for p: FootballPlayer in ctx.players:
		if not p.visible:
			continue
		var last: Vector3 = _step_dist.get(p, p.position)
		var moved := Vector2(p.position.x - last.x, p.position.z - last.z).length()
		_step_dist[p] = p.position
		if moved > 3.0:
			p.set_meta("stride", 0.0)
			continue
		var acc := float(p.get_meta("stride", 0.0)) + moved
		var spd := moved / maxf(dt, 1e-4)
		var stride := 0.75 + 0.09 * spd
		if acc >= stride:
			acc = 0.0
			var dcam := cam_pos.distance_to(p.position)
			if dcam < 24.0 and _step_budget >= 1.0:
				_step_budget -= 1.0
				AudioBank.play("step" if _rng.randf() < 0.5 else "step2", -14.0 - dcam * 0.7 + minf(spd, 8.0), _rng.randf_range(0.85, 1.15))
		p.set_meta("stride", acc)
	if not rules.is_live():
		return
	_quiet_time += dt
	if voice.commentary.last_time > voice.clock - 0.1:
		_quiet_time = 0.0
	if _quiet_time > 18.0 and ctx.possession.holder != null:
		_quiet_time = 0.0
		voice.event("possession", _vctx(null, ctx.possession.holder.team_id))
	if rules.half == 2 and rules.minute() >= 85 and not _late_said:
		_late_said = true
		voice.event("late", _vctx(null, 0 if rules.score[0] < rules.score[1] else 1))
	var base := rules.period_base(rules.half)
	if rules.game_time >= base - 60.0 and rules.game_time <= base and _board_half != rules.half:
		var mins := int(rules.stoppage[rules.half - 1] / 60.0)
		_board_half = rules.half
		if mins > 0:
			var mins_txt := "%d minute%s" % [mins, "" if mins == 1 else "s"]
			voice.event("added_time", {"other": mins_txt})
			voice.pa("There will be a minimum of %s of added time." % mins_txt)


func _node_for(row: Dictionary) -> FootballPlayer:
	if row.is_empty():
		return null
	for p: FootballPlayer in ctx.players:
		if p.visible and p.player_id == str(row.get("id", "")) and p.team_id == int(row.get("team", -1)):
			return p
	return null


func _score_line() -> String:
	return "%s  %d – %d  %s" % [teams[0].team_name.to_upper(), rules.score[0], rules.score[1], teams[1].team_name.to_upper()]


func _stats_line() -> String:
	var parts := []
	for t in 2:
		var s: Dictionary = rules.stats[t]
		parts.append("[T%d shots %d/%d passes %d/%d poss %d%% fouls %d yc %d rc %d corners %d offsides %d]" % [t, s["on_target"], s["shots"],
			s["passes_completed"], s["passes"], rules.possession_percent(t), s["fouls"], s["yellow"], s["red"], s["corners"], s["offsides"]])
	return " ".join(parts)


# ------------------------------------------------------------------ screens
func _show_overlay(title: String, final: bool) -> void:
	_overlay = CanvasLayer.new()
	_overlay.layer = 40
	add_child(_overlay)
	hud.visible = false
	var scr := PostMatchScreen.new()
	scr.title = title
	scr.final = final
	scr.teams = teams
	scr.rules = rules
	scr.stats = stats
	scr.pens_text = _pens_text
	if rules.went_to_extra_time and _pens_text == "":
		scr.pens_text = "After extra time"
	var router := get_node_or_null("/root/SceneRouter")
	if fixture >= 0:
		scr.caption_text = str(config.get("caption", "Competition match"))
	elif mode == "shootout":
		scr.caption_text = "Penalty shoot-out"
	else:
		scr.caption_text = "Exhibition match"
	if not final:
		scr.actions = [["SECOND HALF", _continue_second_half, true], ["MAIN MENU", func() -> void: SceneRouter.goto_menu()]]
	elif fixture >= 0:
		scr.actions = [["CONTINUE", _finish_fixture, true]]
		# Flow test of a competition match: press CONTINUE after a moment.
		if DebugCapture.bot and DebugCapture.args.has("flow-test"):
			get_tree().create_timer(1.0).timeout.connect(func() -> void: DebugCapture.snap("postmatch_fixture"))
			get_tree().create_timer(2.5).timeout.connect(_finish_fixture)
	else:
		scr.actions = [["REMATCH", func() -> void: SceneRouter.goto_match(config), true],
			["SWAP HOME / AWAY", func() -> void: SceneRouter.goto_match(rematch_config(config)), false],
			["MAIN MENU", func() -> void: SceneRouter.goto_menu()]]
	var reel := recorder.clips.duplicate()
	if not reel.is_empty():
		scr.actions.insert(1, ["HIGHLIGHTS (%d)" % reel.size(), func() -> void: _play_reel(reel)])
	_overlay.add_child(scr)


## Test hook (--test-goal=S): the home team's most advanced player strikes
## the ball from 13 m into the top corner (fast enough to beat the keeper).
func _debug_force_goal() -> void:
	var side := ctx.attack_side(0)
	var shooter: FootballPlayer = null
	for p: FootballPlayer in ctx.players:
		if p.team_id == 0 and p.role == FootballPlayer.Role.OUTFIELD and (shooter == null or p.position.x * side > shooter.position.x * side):
			shooter = p
	var gx := FieldDims.HALF_LENGTH * side
	var spot := Vector3(gx - 13.0 * side, 0.0, 4.0)
	shooter.position = spot - Vector3(0.9 * side, 0, 0.3)
	shooter.reset_physics_interpolation()
	ball.place(spot)
	var target := Vector3(gx + 0.5 * side, 1.4, -2.3)
	var dir := (target - spot)
	var v := Vector3(dir.x, 0.0, dir.z).normalized() * 31.0
	v.y = 31.0 * dir.y / Vector3(dir.x, 0, dir.z).length() + 1.2
	for k: FootballPlayer in ctx.players:
		if k.team_id == 1 and k.role == FootballPlayer.Role.GOALKEEPER:
			k.position = Vector3(gx - 1.0 * side, 0.0, 3.2)   # beaten at the far post
			k.reset_physics_interpolation()
	ctx.possession.force_holder(null)
	ball.kick(v, Vector3.ZERO, shooter)
	ctx.possession.last_touch = shooter
	_last_shooter = shooter
	_last_shot_time = ctx.time
	DebugCapture.log_event("test goal: shot by %s" % shooter.display_name)


# ------------------------------------------------------------------ replays
func _start_goal_replay() -> void:
	_replay_wait = -1.0
	if _replay_goal.is_empty() or _overlay != null:
		return
	var tg := float(_replay_goal["time"])
	var clip := recorder.slice(tg - 6.0, ctx.time)
	if clip.size() < 30:
		return
	hud.visible = false
	cinematics.end_celebration()
	director.skip_all = true
	voice.event("replay")
	DebugCapture.log_event("replay started (goal at %.1f, %d frames)" % [tg, clip.size()])
	_snap_later("replay_", [0.8, 7.5, 12.0])
	director.play(ReplayDirector.goal_segments(clip, tg, int(_replay_goal["scorer"]), float(_replay_goal["side"]), str(_replay_goal["title"])), "REPLAY")


func _play_reel(clips: Array) -> void:
	if _overlay != null:
		_overlay.visible = false
	hud.visible = false
	director.skip_all = false
	DebugCapture.log_event("highlights reel started (%d clips)" % clips.size())
	director.play(ReplayDirector.reel_segments(clips), "HIGHLIGHTS")
	_snap_later("reel_", [1.0])


## Event screenshots (--capture-dir) at real-time offsets.
func _snap_later(prefix: String, at: Array) -> void:
	if not DebugCapture.args.has("capture-dir"):
		return
	for i in at.size():
		var tm := get_tree().create_timer(float(at[i]), true, false, true)
		var nm := "%s%d" % [prefix, i]
		tm.timeout.connect(func() -> void: DebugCapture.snap(nm))


func _on_replay_finished() -> void:
	DebugCapture.log_event("replay finished")
	if not _theatre.is_empty():
		SceneRouter.goto_menu("highlights")
		return
	if _overlay != null:
		_overlay.visible = true
	else:
		hud.visible = not DebugCapture.args.has("no-hud")


func _start_theatre() -> void:
	hud.visible = false
	var clips: Array = _theatre["clips"]
	DebugCapture.log_event("replay theatre: %d clips from %s" % [clips.size(), str(_theatre.get("path", ""))])
	_play_reel(clips)


## Quick rematch with the teams (and their kit choices) swapped.
static func rematch_config(c: Dictionary) -> Dictionary:
	var r := c.duplicate(true)
	for pair in [["home", "away"], ["home_id", "away_id"], ["home_kit", "away_kit"], ["formation", "away_formation"], ["tactics", "away_tactics"]]:
		var a: Variant = r.get(pair[0])
		var b: Variant = r.get(pair[1])
		if a != null or b != null:
			if b == null:
				r.erase(pair[0])
			else:
				r[pair[0]] = b
			if a == null:
				r.erase(pair[1])
			else:
				r[pair[1]] = a
	if int(r.get("human_team", 0)) >= 0:
		r["human_team"] = 1 - int(r.get("human_team", 0))
	return r


## Result summary handed to tournaments and careers.
func result_summary() -> Dictionary:
	var sc := []
	for g: Dictionary in stats.goals:
		if not bool(g.get("own_goal", false)):
			sc.append({"team": int(g["team"]), "id": str(g.get("id", "")), "assist": str(g.get("assist_id", ""))})
	var minutes := {}
	var rated := {}
	for t in 2:
		for row: Dictionary in stats.ratings(t):
			minutes[str(row.get("id", ""))] = stats.minutes(row)
			rated[str(row.get("id", ""))] = float(row.get("rating", 6.0))
	var stamina := {}
	for p: FootballPlayer in ctx.players:
		stamina[p.player_id] = p.stamina
	var cards := {}
	for key in stats.players:
		var st: Dictionary = stats.players[key]
		if int(st.get("yellow", 0)) > 0 or int(st.get("red", 0)) > 0:
			cards[str(st["id"])] = [int(st.get("yellow", 0)), int(st.get("red", 0))]
	return {"hg": rules.score[0], "ag": rules.score[1], "pens": _pens.duplicate(), "scorers": sc,
		"minutes": minutes, "ratings": rated, "stamina": stamina, "cards": cards}


## Competition match over: record the result (tournament or career), play
## the round's other fixtures, autosave (never in automated runs) and return.
func _finish_fixture() -> void:
	var res := result_summary()
	if SceneRouter.career != null and bool(config.get("career", false)):
		SceneRouter.career.record_user_match(fixture, res)
		DebugCapture.log_event("career: matchday result %d-%d recorded, next fixture %d, money %s" % [int(res["hg"]), int(res["ag"]), SceneRouter.career.next_fixture(), Career.money(SceneRouter.career.budget)])
		if not DebugCapture.bot:
			SceneRouter.career.save_slot(0)
		SceneRouter.goto_menu("career")
		return
	var t: Tournament = SceneRouter.tournament
	t.record(fixture, int(res["hg"]), int(res["ag"]), false, res["pens"], res["scorers"])
	t.sim_other_fixtures(FootballDB.shared(), int(t.fixtures[fixture]["round"]))
	DebugCapture.log_event("tournament: fixture %d recorded %d-%d, round %d, played %d/%d" % [fixture, int(res["hg"]), int(res["ag"]),
		int(t.fixtures[fixture]["round"]), t.fixtures.filter(func(f: Dictionary) -> bool: return bool(f.get("played", false))).size(), t.fixtures.size()])
	if not DebugCapture.bot:
		t.save_slot(0)
	SceneRouter.goto_menu("tournament")
