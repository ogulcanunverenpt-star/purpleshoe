class_name TrainingSession
extends Node3D
## Training ground scene. Builds stadium, ball, players, camera, HUD and runs
## one of seven drills:
##   free      — striker + AI teammate vs AI goalkeeper, open play, stats.
##   shooting  — 60-second shooting challenge from random spots vs keeper.
##   1v1       — 10 rounds: beat an AI defender and the keeper.
##   passing   — 60 s: pass to the highlighted team-mate (three receivers who
##               move after every pass and play the ball back).
##   dribbling — slalom through 7 gates against the clock (missed gate +3 s).
##   freekick  — 10 free kicks from 18–30 m over / round a 4-man wall.
##   penalty   — 5 penalties to take, then 5 to save as the goalkeeper.

const DRILLS := {
	"free": ["Free Training", "Pass, dribble and shoot with your AI teammate."],
	"shooting": ["Shooting Challenge", "Score as many as you can in 60 seconds. Top corners score double."],
	"1v1": ["1v1 Attack", "Beat the defender and the keeper. 10 attempts."],
	"passing": ["Passing Practice", "60 seconds: pass to the highlighted team-mate. Long passes (20 m+) score double."],
	"dribbling": ["Dribbling Challenge", "Take the ball through all 7 gates as fast as you can. A missed gate costs 3 seconds."],
	"freekick": ["Free-Kick Practice", "10 free kicks. Beat the wall and the keeper."],
	"penalty": ["Penalty Practice", "Take 5 penalties, then save 5 as the goalkeeper (stick = side, shoot = dive)."],
}
const PASS_TIME := 60.0
const GATES := 7
const GATE_HALF := 1.6
const SET_PIECES := 10
const PENALTIES := 5
const SHOOT_TIME := 60.0
const ONE_V_ONE_ROUNDS := 10

var drill := "free"
var ctx: SimContext
var ball: Ball
var stadium: StadiumBuilder
var camera: CameraRig
var hud: HUD
var pause_menu: PauseMenu
var human: FootballPlayer
var teammate: FootballPlayer
var keeper: FootballPlayer
var defender: FootballPlayer
var home_team: TeamData
var away_team: TeamData

var _human_ctl: PlayerController
var _rng := RandomNumberGenerator.new()
var _reset_timer := -1.0
var _out_timer := 0.0
var _attempt_open := false
var _goal_locked := false
var _pending_pass := false
var _results_layer: CanvasLayer
var _finished := false

# Stats
var goals := 0
var shots := 0
var on_target := 0
var passes_made := 0
var passes_done := 0
var score := 0
var time_left := SHOOT_TIME
var round_index := 0
var rounds_won := 0
# Newer drills
var receivers: Array = []
var wall: Array = []
var _target := -1
var _marker: MeshInstance3D
var _gates: Array = []          # [Vector3 centre] in order
var _gate_i := 0
var _clock := 0.0
var _penalty_s := 0.0
var _kick_time := -1.0
var _keeping := false
var saves := 0
var _keeper_ctl: PlayerController
var _prev_ball_x := -999.0


func _ready() -> void:
	var router := get_node_or_null("/root/SceneRouter")
	drill = router.drill_id if router != null else "free"
	FootballPlayer.use_avatars = GameSettings.player_models == 1
	if not DRILLS.has(drill):
		drill = "free"
	_rng.randomize()
	home_team = ClubLibrary.make(0)
	away_team = ClubLibrary.make(1)

	stadium = StadiumBuilder.new().configure(DebugCapture.stadium_overrides({"stadium": "training", "time": "day", "weather": "clear",
		"home_color": home_team.primary_color, "away_color": away_team.primary_color, "home_name": home_team.short_name, "away_name": away_team.short_name}))
	stadium.name = "Stadium"
	add_child(stadium)

	ball = Ball.new()
	ball.name = "Ball"
	ball.world = BallWorld.create_stadium()
	add_child(ball)
	ctx = SimContext.new(ball, _rng.randi())

	human = _spawn(home_team, 9, 0, FootballPlayer.Role.OUTFIELD)
	keeper = _spawn(away_team, 0, 1, FootballPlayer.Role.GOALKEEPER)
	var kai := KeeperAI.new()
	kai.skill_scale = GameSettings.keeper_skill_scale()
	kai.return_target = human
	keeper.controller = kai
	if drill == "free":
		teammate = _spawn(home_team, 10, 0, FootballPlayer.Role.OUTFIELD)
		teammate.controller = SupportAI.new()
	if drill == "1v1":
		defender = _spawn(away_team, 2, 1, FootballPlayer.Role.OUTFIELD)
		var dai := DefenderAI.new()
		dai.aggression = GameSettings.defender_aggression()
		defender.controller = dai

	if drill == "passing":
		for i in 3:
			var r := _spawn(home_team, 6 + i, 0, FootballPlayer.Role.OUTFIELD)
			var rb := DrillBot.new()
			rb.mode = DrillBot.Mode.PASS
			rb.chase = false
			rb.hold = 0.5
			rb.power = 0.55
			r.controller = rb
			receivers.append(r)
		_marker = MeshInstance3D.new()
		var tor := TorusMesh.new()
		tor.inner_radius = 0.7
		tor.outer_radius = 0.95
		_marker.mesh = tor
		var mm := StandardMaterial3D.new()
		mm.albedo_color = UITheme.ACCENT
		mm.emission_enabled = true
		mm.emission = UITheme.ACCENT
		mm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_marker.material_override = mm
		_marker.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		add_child(_marker)
	if drill == "freekick":
		for i in 4:
			var w := _spawn(away_team, 2 + i, 1, FootballPlayer.Role.OUTFIELD)
			w.controller = StandController.new()
			wall.append(w)
	if drill == "penalty":
		teammate = _spawn(home_team, 10, 0, FootballPlayer.Role.OUTFIELD)
		teammate.controller = StandController.at(Vector3(25, 0, 18))
	if drill == "dribbling":
		_build_gates()
	_keeper_ctl = keeper.controller
	var bot_ctl: PlayerController = AttackerBot.new() if drill in ["free", "shooting", "1v1"] else DrillBot.new()
	_human_ctl = bot_ctl if DebugCapture.bot else HumanController.new()
	human.controller = _human_ctl
	human.is_human = true

	camera = CameraRig.new()
	camera.name = "Camera"
	camera.ball = ball
	camera.focus_player = human
	camera.attack_side = 1
	camera.allow_free = true   # free orbit camera in training
	add_child(camera)
	camera.make_current()
	DebugCapture.apply_camera_args(camera)

	hud = HUD.new()
	add_child(hud)
	hud.minimap.ctx = ctx
	hud.minimap.team_colors = [home_team.primary_color.lightened(0.2), away_team.primary_color.lightened(0.25)]
	hud.minimap.human = human
	hud.set_title(DRILLS[drill][0], DRILLS[drill][1])

	pause_menu = PauseMenu.new()
	pause_menu.restart_requested.connect(func() -> void: SceneRouter.goto_training(drill))
	add_child(pause_menu)

	ctx.events.kicked.connect(_on_kicked)
	ctx.events.ball_contact.connect(_on_contact)
	ctx.events.keeper_save.connect(_on_save)
	ctx.events.possession_changed.connect(_on_possession)
	ctx.events.tackle.connect(_on_tackle)

	_set_human(human)
	_start_drill()
	AudioBank.set_crowd(true)
	DebugCapture.log_event("training started drill=%s" % drill)


func _exit_tree() -> void:
	AudioBank.set_crowd(false)


func _spawn(team: TeamData, idx: int, team_id: int, role: FootballPlayer.Role) -> FootballPlayer:
	var p := FootballPlayer.new()
	p.setup(role, team_id, team.attributes[idx], team.player_names[idx], team.numbers[idx])
	p.kit_primary = team.keeper_color if role == FootballPlayer.Role.GOALKEEPER else team.primary_color
	p.kit_shorts = team.shorts_color if role != FootballPlayer.Role.GOALKEEPER else team.keeper_color.darkened(0.5)
	p.kit_socks = p.kit_primary
	p.kit_def = team.kit("keeper") if role == FootballPlayer.Role.GOALKEEPER else team.kit("home")
	if idx < team.starter_records.size():
		MatchFactory.apply_record(p, team.starter_records[idx], team)
	var tones := [Color(0.93, 0.76, 0.62), Color(0.78, 0.58, 0.44), Color(0.55, 0.38, 0.26), Color(0.36, 0.24, 0.16)]
	var hairs := [Color(0.08, 0.06, 0.05), Color(0.25, 0.15, 0.08), Color(0.55, 0.4, 0.2), Color(0.04, 0.04, 0.04)]
	var h := hash(p.display_name)
	p.skin_tone = tones[absi(h) % tones.size()]
	p.hair_color = hairs[absi(h / 7) % hairs.size()]
	p.name = p.display_name.replace(" ", "_")
	add_child(p)
	ctx.add_player(p)
	return p


func _set_human(p: FootballPlayer) -> void:
	for q in ctx.players:
		if q.model != null:
			q.model.set_controlled(q == p)
	human = p
	camera.focus_player = p
	hud.minimap.human = p
	if keeper != null:
		(keeper.controller as KeeperAI).return_target = p


# ------------------------------------------------------------------ drills
func _start_drill() -> void:
	_finished = false
	match drill:
		"free":
			_place_player(human, Vector3(22, 0, 6), Vector3(1, 0, 0))
			_place_player(teammate, Vector3(30, 0, -14), Vector3(1, 0, 0))
			_place_player(keeper, Vector3(FieldDims.HALF_LENGTH - 1.0, 0, 0), Vector3(-1, 0, 0))
			ball.place(human.position + Vector3(0.7, 0, 0))
		"passing":
			time_left = PASS_TIME
			score = 0
			_place_player(keeper, Vector3(FieldDims.HALF_LENGTH - 1.0, 0, 0), Vector3(-1, 0, 0))
			_place_player(human, Vector3(0, 0, 0), Vector3(1, 0, 0))
			ball.place(Vector3(0.7, 0, 0))
			_move_receivers()
			_pick_target(-1)
		"dribbling":
			_gate_i = 0
			_clock = 0.0
			_penalty_s = 0.0
			_attempt_open = true
			_place_player(keeper, Vector3(FieldDims.HALF_LENGTH - 1.0, 0, 0), Vector3(-1, 0, 0))
			_place_player(human, Vector3(-36, 0, 0), Vector3(1, 0, 0))
			ball.place(Vector3(-35.3, 0, 0))
			_prev_ball_x = -35.3
		"freekick", "penalty":
			round_index = 0
			score = 0
			saves = 0
			_start_set_piece()
		"shooting":
			time_left = SHOOT_TIME
			score = 0
			_place_player(keeper, Vector3(FieldDims.HALF_LENGTH - 1.0, 0, 0), Vector3(-1, 0, 0))
			_next_shooting_ball()
		"1v1":
			round_index = 0
			rounds_won = 0
			_start_round()
	_update_stats()


func _place_player(p: FootballPlayer, pos: Vector3, face: Vector3) -> void:
	if p == null:
		return
	p.position = pos
	p.velocity = Vector3.ZERO
	p.facing = face.normalized()
	p.rotation.y = atan2(p.facing.x, p.facing.z)
	p.action = FootballPlayer.Action.NONE
	p.buffered_kick = null
	p.kick_ignore_time = 0.0
	p.reset_physics_interpolation()


func _next_shooting_ball() -> void:
	var dist := _rng.randf_range(17.0, 28.0)
	var ang := _rng.randf_range(-0.75, 0.75)
	var spot := Vector3(FieldDims.HALF_LENGTH - cos(ang) * dist, 0, sin(ang) * dist)
	var to_goal := (FieldDims.goal_centre(1) - spot).normalized()
	_place_player(human, spot - to_goal * 1.4, to_goal)
	ball.place(spot - to_goal * 0.6)
	_attempt_open = true
	_goal_locked = false


func _start_round() -> void:
	round_index += 1
	_goal_locked = false
	_attempt_open = true
	var z := _rng.randf_range(-12.0, 12.0)
	_place_player(human, Vector3(12, 0, z), Vector3(1, 0, 0))
	ball.place(Vector3(12.7, 0, z))
	_place_player(defender, Vector3(28, 0, z * 0.5), Vector3(-1, 0, 0))
	_place_player(keeper, Vector3(FieldDims.HALF_LENGTH - 1.0, 0, 0), Vector3(-1, 0, 0))
	hud.toast("ATTEMPT %d / %d" % [round_index, ONE_V_ONE_ROUNDS], UITheme.ACCENT2)


func _end_attempt(success: bool, text: String, color: Color) -> void:
	if not _attempt_open:
		return
	_attempt_open = false
	DebugCapture.log_event("attempt ended: %s %s" % ["success" if success else "fail", text])
	match drill:
		"shooting":
			if not success:
				hud.toast(text, color)
			_reset_timer = 1.3
		"1v1":
			if success:
				rounds_won += 1
			else:
				hud.toast(text, color)
			_reset_timer = 1.8
		"freekick", "penalty":
			if not success:
				hud.toast(text, color)
			_reset_timer = 1.8
		_:
			_reset_timer = 2.4 if success else -1.0
	_update_stats()


func _update_stats() -> void:
	match drill:
		"free":
			var acc := 0 if passes_made == 0 else int(round(100.0 * passes_done / passes_made))
			hud.set_stats("Goals  %d    Shots  %d    On target  %d\nPasses  %d / %d  (%d%%)" % [goals, shots, on_target, passes_done, passes_made, acc])
			hud.set_timer(-1.0)
		"shooting":
			hud.set_stats("Score  %d    Shots  %d\nBest  %d" % [score, shots, GameSettings.best_shooting])
		"1v1":
			hud.set_stats("Won  %d / %d\nBest  %d" % [rounds_won, mini(round_index, ONE_V_ONE_ROUNDS), GameSettings.best_one_v_one])
			hud.set_timer(-1.0)
		"passing":
			hud.set_stats("Score  %d    Passes  %d / %d\nBest  %d" % [score, passes_done, passes_made, int(GameSettings.records["passing"])])
		"dribbling":
			var best := int(GameSettings.records["dribbling"])
			hud.set_stats("Gate  %d / %d    Penalty  +%.0f s\nBest  %s" % [mini(_gate_i, GATES), GATES, _penalty_s, ("%.1f s" % (best / 10.0)) if best > 0 else "—"])
		"freekick":
			hud.set_stats("Goals  %d / %d\nBest  %d" % [score, mini(round_index, SET_PIECES), int(GameSettings.records["freekick"])])
			hud.set_timer(-1.0)
		"penalty":
			hud.set_stats("%s  ·  Scored  %d    Saved  %d\nBest  %d / 10" % ["KEEPING" if _keeping else "SHOOTING", score, saves, int(GameSettings.records["penalty"])])
			hud.set_timer(-1.0)


func _finish_drill() -> void:
	_finished = true
	for q in ctx.players:
		if q.controller is DrillBot:
			(q.controller as DrillBot).enabled = false
	var title := ""
	var lines := ""
	var record := false
	match drill:
		"shooting":
			record = GameSettings.set_record("shooting", score)
			title = "TIME!"
			lines = "Score  %d\nShots  %d    Goals  %d\nBest  %d" % [score, shots, goals, GameSettings.best_shooting]
		"1v1":
			record = GameSettings.set_record("one_v_one", rounds_won)
			title = "DRILL COMPLETE"
			lines = "You won %d of %d attempts\nBest  %d" % [rounds_won, ONE_V_ONE_ROUNDS, GameSettings.best_one_v_one]
		"passing":
			record = GameSettings.set_record("passing", score)
			title = "TIME!"
			var acc := 0 if passes_made == 0 else int(round(100.0 * passes_done / passes_made))
			lines = "Score  %d\nPasses to the target  %d / %d  (%d%%)\nBest  %d" % [score, passes_done, passes_made, acc, int(GameSettings.records["passing"])]
		"dribbling":
			var total := _clock + _penalty_s
			record = GameSettings.set_record("dribbling", int(round(total * 10.0)))
			title = "FINISHED!"
			var bd := int(GameSettings.records["dribbling"])
			lines = "Time  %.1f s  (run %.1f s + penalties %.0f s)\nBest  %s" % [total, _clock, _penalty_s, ("%.1f s" % (bd / 10.0)) if bd > 0 else "—"]
		"freekick":
			record = GameSettings.set_record("freekick", score)
			title = "DRILL COMPLETE"
			lines = "You scored %d of %d free kicks\nBest  %d" % [score, SET_PIECES, int(GameSettings.records["freekick"])]
		"penalty":
			record = GameSettings.set_record("penalty", score + saves)
			title = "DRILL COMPLETE"
			lines = "Scored  %d / %d    Saved  %d / %d\nTotal  %d / 10    Best  %d" % [score, PENALTIES, saves, PENALTIES, score + saves, int(GameSettings.records["penalty"])]
	AudioBank.play("whistle_long", -4.0)
	_show_results(title, lines, record)
	DebugCapture.log_event("drill finished: %s" % lines.replace("\n", " | "))


func _show_results(title: String, lines: String, record: bool) -> void:
	_results_layer = CanvasLayer.new()
	_results_layer.layer = 40
	add_child(_results_layer)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.theme = UITheme.get_theme()
	_results_layer.add_child(root)
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.03, 0.08, 0.6)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(dim)
	var cc := CenterContainer.new()
	cc.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(cc)
	var panel := PanelContainer.new()
	cc.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	panel.add_child(v)
	var t := UITheme.label(title, 64, UITheme.ACCENT, 900)
	t.add_theme_font_override("font", UITheme.display_font())
	v.add_child(t)
	if record:
		v.add_child(UITheme.label("NEW PERSONAL BEST!", 26, UITheme.ACCENT2, 800))
	v.add_child(UITheme.label(lines, 28, UITheme.TEXT, 600))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	v.add_child(h)
	var retry := Button.new()
	retry.text = "TRY AGAIN"
	retry.custom_minimum_size = Vector2(240, 58)
	retry.pressed.connect(func() -> void: SceneRouter.goto_training(drill))
	h.add_child(retry)
	var menu := Button.new()
	menu.text = "MAIN MENU"
	menu.custom_minimum_size = Vector2(240, 58)
	menu.pressed.connect(func() -> void: SceneRouter.goto_menu())
	h.add_child(menu)
	retry.grab_focus()


# ------------------------------------------------------------------ loop
func _physics_process(dt: float) -> void:
	ctx.camera_basis = camera.global_transform.basis
	if _finished:
		for p in ctx.players:
			p.move_intent = Vector3.ZERO
	ctx.tick(dt)
	if _finished:
		return
	_check_goal()
	_check_out_of_play(dt)
	_update_new_drills(dt)
	if _finished:
		return
	if drill == "1v1" and _attempt_open:
		var holder := ctx.possession.holder
		if holder == defender or (ball.last_kicker == defender and ball.state.velocity.length() > 6.0):
			_end_attempt(false, "DEFENDER WINS IT", UITheme.DANGER)
	if drill == "shooting":
		time_left -= dt
		hud.set_timer(maxf(time_left, 0.0))
		if time_left <= 0.0 and not _attempt_open:
			_finish_drill()
			return
		if time_left <= 0.0 and _attempt_open and ball.state.velocity.length() < 0.5:
			_finish_drill()
			return
	if _reset_timer > 0.0:
		_reset_timer -= dt
		if _reset_timer <= 0.0:
			_after_reset_delay()


func _after_reset_delay() -> void:
	_reset_timer = -1.0
	match drill:
		"shooting":
			if time_left > 0.0:
				_next_shooting_ball()
			else:
				_finish_drill()
		"1v1":
			if round_index >= ONE_V_ONE_ROUNDS:
				_finish_drill()
			else:
				_start_round()
		"passing":
			_ball_to_human()
		"dribbling":
			_restart_dribble()
		"freekick", "penalty":
			if round_index >= (SET_PIECES if drill == "freekick" else PENALTIES * 2):
				_finish_drill()
			else:
				_start_set_piece()
		_:
			_restart_free_play()


## Free play restart: bring the striker back onto the pitch with the ball.
func _restart_free_play() -> void:
	_goal_locked = false
	_attempt_open = false
	var spot := FieldDims.clamp_to_pitch(human.position, 3.0)
	spot.x = minf(spot.x, FieldDims.HALF_LENGTH - 20.0)
	var face := (FieldDims.goal_centre(1) - spot).normalized()
	_place_player(human, spot, face)
	_place_player(keeper, Vector3(FieldDims.HALF_LENGTH - 1.0, 0, 0), Vector3(-1, 0, 0))
	ball.place(spot + face * 0.7)


func _check_goal() -> void:
	if _goal_locked:
		return
	var bp := ball.state.position
	for side in [1, -1]:
		if FieldDims.is_goal(bp, BallPhysics.RADIUS, side):
			_goal_locked = true
			_on_goal(side)
			return


func _on_goal(side: int) -> void:
	var scorer := ctx.possession.last_touch
	var by_us := scorer != null and scorer.team_id == 0
	if drill == "penalty" and _keeping:
		var lk := ball.last_kicker as FootballPlayer
		hud.announce("GOAL", ("%s scores" % lk.display_name) if lk != null else "", UITheme.DANGER, 1.4)
		AudioBank.play("net", -4.0)
		_end_attempt(false, "", UITheme.DANGER)
		return
	if drill in ["passing", "dribbling"]:
		_reset_timer = 0.8
		return
	if side != 1 or not by_us:
		hud.announce("OWN GOAL", "", UITheme.DANGER, 1.5)
		_end_attempt(false, "", UITheme.DANGER)
		return
	goals += 1
	var top_corner := absf(ball.state.position.z) > FieldDims.GOAL_WIDTH * 0.5 - 0.9 and ball.state.position.y > 1.55
	var pts := 2 if top_corner and drill == "shooting" else 1
	score += pts
	var sub := scorer.display_name if scorer != null else ""
	if top_corner:
		sub += "   ·   TOP CORNER" + ("  +2" if drill == "shooting" else "")
	hud.announce("GOAL!", sub, UITheme.ACCENT, 1.6)
	AudioBank.play("net", -2.0)
	AudioBank.play("cheer", -3.0)
	stadium.excite(1.0)
	camera.add_shake(1.0)
	DebugCapture.log_event("GOAL by %s (top_corner=%s)" % [sub, top_corner])
	on_target += 1
	_end_attempt(true, "", UITheme.ACCENT)


func _check_out_of_play(dt: float) -> void:
	if _goal_locked or ball.held_by != null:
		_out_timer = 0.0
		return
	if FieldDims.is_out_of_play(ball.state.position, BallPhysics.RADIUS):
		_out_timer += dt
		if _out_timer > 0.05 and _out_timer - dt <= 0.05:
			var past_goal_line := absf(ball.state.position.x) > FieldDims.HALF_LENGTH
			var text := "WIDE" if past_goal_line and ball.state.position.y < FieldDims.GOAL_HEIGHT else ("OVER THE BAR" if past_goal_line else "OUT OF PLAY")
			if _attempt_open:
				_end_attempt(false, text, UITheme.DANGER)
				if drill == "free":
					hud.toast(text, UITheme.DANGER)
			DebugCapture.log_event("ball out: %s" % text)
		if _out_timer > 1.6 and drill == "free":
			_out_timer = 0.0
			_restart_free_play()
		elif _out_timer > 1.0 and drill in ["passing", "dribbling"] and _reset_timer < 0.0:
			_reset_timer = 0.3
	else:
		_out_timer = 0.0


# ------------------------------------------------------------------ events
func _on_kicked(p: Node3D, kind: int, power: float) -> void:
	AudioBank.play("kick_hard" if power > 0.7 else "kick", -2.0 - (1.0 - power) * 6.0, _rng.randf_range(0.92, 1.08))
	var fp := p as FootballPlayer
	_kick_time = ctx.time
	if fp == null or fp.team_id != 0 or (drill == "penalty" and _keeping):
		return
	if drill == "passing" and fp != human:
		return
	if kind == KickRequest.Kind.SHOT or kind == KickRequest.Kind.FINESSE_SHOT:
		shots += 1
		if drill == "free":
			_attempt_open = true  # drills open attempts themselves at each restart
		DebugCapture.log_event("shot by %s kind=%s power=%.2f" % [fp.display_name, KickRequest.kind_name(kind), power])
	elif kind in [KickRequest.Kind.GROUND_PASS, KickRequest.Kind.THROUGH_PASS, KickRequest.Kind.LOB_PASS]:
		if fp == human:
			passes_made += 1
			_pending_pass = true
	_update_stats()


func _on_possession(new_holder: Node3D, _old: Node3D) -> void:
	var p := new_holder as FootballPlayer
	if drill == "passing":
		_passing_reception(p)
		return
	if _pending_pass and p != null:
		_pending_pass = false
		if p.team_id == 0 and p != ball.last_kicker:
			passes_done += 1
			hud.toast("PASS COMPLETE", UITheme.ACCENT2)
		elif p.team_id != 0:
			hud.toast("PASS INTERCEPTED", UITheme.DANGER)
		_update_stats()


func _on_save(_k: Node3D, caught: bool) -> void:
	if _goal_locked:
		return
	if drill == "penalty" and _keeping:
		if _attempt_open:
			saves += 1
			hud.announce("SAVED!", "", UITheme.ACCENT, 1.4)
			AudioBank.play("cheer", -6.0)
			_end_attempt(true, "", UITheme.ACCENT)
		return
	on_target += 1
	AudioBank.play("groan", -6.0)
	stadium.excite(0.4)
	DebugCapture.log_event("keeper %s" % ("catch" if caught else "parry"))
	if caught:
		_end_attempt(false, "SAVED!", UITheme.ACCENT2)
		if drill == "free":
			hud.toast("SAVED!", UITheme.ACCENT2)
	else:
		hud.toast("PARRIED!", UITheme.ACCENT2)
	_update_stats()


func _on_contact(flags: int, speed: float) -> void:
	if flags & BallPhysics.HIT_POST:
		AudioBank.play("post", -2.0)
		AudioBank.play("groan", -4.0)
		hud.toast("OFF THE WOODWORK!", UITheme.ACCENT2)
		camera.add_shake(0.4)
		DebugCapture.log_event("woodwork")
	elif flags & BallPhysics.HIT_NET and not _goal_locked:
		AudioBank.play("net", -10.0)
	elif flags & BallPhysics.HIT_GROUND and speed > 2.5:
		AudioBank.play("bounce", linear_to_db(clampf(speed / 18.0, 0.05, 1.0)) - 4.0)
	elif flags & BallPhysics.HIT_BOARD:
		AudioBank.play("bounce", -6.0, 0.7)


func _on_tackle(tackler: Node3D, _victim: Node3D, success: bool) -> void:
	DebugCapture.log_event("tackle %s" % ("won" if success else "missed"))
	if success:
		AudioBank.play("kick", -8.0, 0.8)
	if tackler == human:
		hud.toast("TACKLE WON" if success else "MISSED TACKLE", UITheme.ACCENT if success else UITheme.DANGER)


# ------------------------------------------------------------------ input / HUD
func _process(_dt: float) -> void:
	hud.set_player(human)
	var hc := _human_ctl as HumanController
	if hc != null:
		hud.set_charge(hc.charging_kind(), hc.charge, hc.is_charging())


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause") and not _finished:
		pause_menu.open()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("camera_toggle"):
		camera.toggle_mode()
		hud.toast("CAMERA: " + GameSettings.CAMERA_NAMES[camera.mode].to_upper())
	elif event.is_action_pressed("toggle_help"):
		hud.toggle_help()
	elif event.is_action_pressed("reset_ball") and drill == "free":
		_restart_free_play()
		hud.toast("BALL RESET")
	elif event.is_action_pressed("switch_player") and teammate != null:
		_switch_player()


func _switch_player() -> void:
	var other := teammate
	var old := human
	old.controller = SupportAI.new()
	old.is_human = false
	other.controller = _human_ctl
	other.is_human = true
	teammate = old
	_set_human(other)
	hud.toast("SWITCHED TO %s" % other.display_name.to_upper(), UITheme.ACCENT)


# ------------------------------------------------------------------ newer drills
func _update_new_drills(dt: float) -> void:
	match drill:
		"passing":
			time_left -= dt
			hud.set_timer(maxf(time_left, 0.0))
			if time_left <= 0.0:
				_finish_drill()
				return
			if _target >= 0 and _marker != null:
				var t: FootballPlayer = receivers[_target]
				_marker.position = Vector3(t.position.x, 0.04, t.position.z)
				_marker.rotation.y += dt * 2.0
			for r: FootballPlayer in receivers:
				(r.controller as DrillBot).aim_point = human.position
			var bc := _human_ctl as DrillBot
			if bc != null and _target >= 0:
				bc.mode = DrillBot.Mode.PASS
				bc.aim_point = (receivers[_target] as FootballPlayer).position
				bc.power = 0.6
		"dribbling":
			if not _attempt_open:
				return
			if _gate_i > 0 or ball.state.velocity.length() > 0.5:
				_clock += dt
			hud.set_timer(_clock + _penalty_s)
			_check_gate()
			var bc2 := _human_ctl as DrillBot
			if bc2 != null and _gate_i < GATES:
				bc2.mode = DrillBot.Mode.DRIBBLE
				var wp := []
				for i in range(_gate_i, GATES):
					wp.append((_gates[i] as Vector3) + Vector3(2.5, 0, 0))   # carry the ball through
				wp.append(Vector3((_gates[-1] as Vector3).x + 8.0, 0, 0))
				bc2.waypoints = wp
		"freekick", "penalty":
			if _attempt_open and _kick_time > 0.0 and not _goal_locked:
				var since := ctx.time - _kick_time
				if (since > 1.2 and ball.state.velocity.length() < 0.6) or since > 5.0:
					var lk := ctx.possession.last_touch as FootballPlayer
					var by_wall := lk != null and wall.has(lk)
					if drill == "penalty" and _keeping:
						saves += 1
						hud.announce("NO GOAL", "", UITheme.ACCENT, 1.2)
						_end_attempt(true, "", UITheme.ACCENT)
					else:
						_end_attempt(false, "BLOCKED BY THE WALL" if by_wall else "NO GOAL", UITheme.DANGER)


# --- passing
func _move_receivers() -> void:
	var base := human.position
	var used := []
	for i in receivers.size():
		var ang := _rng.randf_range(-PI, PI)
		for tries in 12:
			ang = _rng.randf_range(-PI, PI)
			var ok := true
			for a: float in used:
				if absf(angle_difference(a, ang)) < 0.9:
					ok = false
			if ok:
				break
		used.append(ang)
		var dist := _rng.randf_range(11.0, 26.0)
		var spot := FieldDims.clamp_to_pitch(base + Vector3(cos(ang), 0, sin(ang)) * dist, 4.0)
		spot.x = clampf(spot.x, -40.0, 30.0)
		((receivers[i] as FootballPlayer).controller as DrillBot).spot = spot


func _pick_target(exclude: int) -> void:
	var choices := []
	for i in receivers.size():
		if i != exclude:
			choices.append(i)
	_target = choices[_rng.randi() % choices.size()]
	for i in receivers.size():
		var r: FootballPlayer = receivers[i]
		if r.model != null:
			r.model.set_controlled(i == _target, UITheme.ACCENT2)


func _passing_reception(p: FootballPlayer) -> void:
	if p == null or not _pending_pass or _finished:
		return
	_pending_pass = false
	var i := receivers.find(p)
	if i < 0:
		if p != human:
			hud.toast("INTERCEPTED", UITheme.DANGER)
			_reset_timer = 0.8
		return
	if i == _target:
		var dist := Vector2(p.position.x - human.position.x, p.position.z - human.position.z).length()
		var pts := 2 if dist >= 20.0 else 1
		score += pts
		passes_done += 1
		hud.toast("PASS COMPLETE  +%d%s" % [pts, "  (LONG)" if pts == 2 else ""], UITheme.ACCENT)
		DebugCapture.log_event("passing: complete to %s (%.0f m) score %d" % [p.display_name, dist, score])
		_pick_target(i)
		_move_receivers()
	else:
		hud.toast("WRONG TEAM-MATE", UITheme.WARN)
	_update_stats()


func _ball_to_human() -> void:
	_reset_timer = -1.0
	_out_timer = 0.0
	_goal_locked = false
	var spot := FieldDims.clamp_to_pitch(human.position, 4.0)
	spot.x = minf(spot.x, 30.0)
	_place_player(human, spot, human.facing)
	ball.place(spot + human.facing * 0.7)
	_pending_pass = false


# --- dribbling
func _build_gates() -> void:
	_gates.clear()
	var pole_mat := StandardMaterial3D.new()
	pole_mat.albedo_color = Color(1.0, 0.45, 0.1)
	var cone_mat := StandardMaterial3D.new()
	cone_mat.albedo_color = Color(1.0, 0.55, 0.12)
	for i in GATES:
		var c := Vector3(-26.0 + i * 10.0, 0, 4.0 if i % 2 == 0 else -4.0)
		if i == GATES - 1:
			c.z = 0.0
		_gates.append(c)
		for s in [-1, 1]:
			var pole := MeshInstance3D.new()
			var cy := CylinderMesh.new()
			cy.top_radius = 0.035
			cy.bottom_radius = 0.035
			cy.height = 1.6
			pole.mesh = cy
			pole.material_override = pole_mat
			pole.position = c + Vector3(0, 0.8, s * GATE_HALF)
			add_child(pole)
			var cone := MeshInstance3D.new()
			var cm := CylinderMesh.new()
			cm.top_radius = 0.02
			cm.bottom_radius = 0.16
			cm.height = 0.32
			cone.mesh = cm
			cone.material_override = cone_mat
			cone.position = c + Vector3(0, 0.16, s * GATE_HALF)
			add_child(cone)


func _check_gate() -> void:
	if _gate_i >= GATES:
		return
	var g: Vector3 = _gates[_gate_i]
	var bx := ball.state.position.x
	if _prev_ball_x < g.x and bx >= g.x:
		var through := absf(ball.state.position.z - g.z) <= GATE_HALF
		var close := human.position.distance_to(ball.state.position) < 3.5
		if through and close:
			hud.toast("GATE %d" % (_gate_i + 1), UITheme.ACCENT)
		else:
			_penalty_s += 3.0
			hud.toast("MISSED GATE  +3 s", UITheme.DANGER)
		DebugCapture.log_event("dribbling: gate %d %s at %.1f s (off-centre %.1f m, ball %.1f m from player)" % [_gate_i + 1, "ok" if through and close else "missed", _clock,
			absf(ball.state.position.z - g.z), human.position.distance_to(ball.state.position)])
		_gate_i += 1
		_update_stats()
	_prev_ball_x = bx
	if _gate_i >= GATES:
		_attempt_open = false
		_finish_drill()


func _restart_dribble() -> void:
	_reset_timer = -1.0
	_out_timer = 0.0
	_goal_locked = false
	var back: Vector3 = _gates[_gate_i - 1] if _gate_i > 0 else Vector3(-36, 0, 0)
	_place_player(human, back + Vector3(1.0, 0, 0), Vector3(1, 0, 0))
	ball.place(back + Vector3(1.7, 0, 0))
	_prev_ball_x = ball.state.position.x
	hud.toast("BALL BACK AT THE LAST GATE", UITheme.WARN)


# --- free kicks / penalties
func _start_set_piece() -> void:
	round_index += 1
	_goal_locked = false
	_attempt_open = true
	_kick_time = -1.0
	var goal := FieldDims.goal_centre(1)
	if drill == "freekick":
		var dist := _rng.randf_range(18.0, 30.0)
		var ang := _rng.randf_range(-0.6, 0.6)
		var spot := Vector3(FieldDims.HALF_LENGTH - cos(ang) * dist, 0, sin(ang) * dist)
		var to_goal := (goal - spot).normalized()
		ball.place(spot)
		_place_player(human, spot - to_goal * 1.5, to_goal)
		# Wall 9.15 m away, covering the near-post side of the goal.
		var side := Vector3(-to_goal.z, 0, to_goal.x)
		var sgn := signf(spot.z) if absf(spot.z) > 0.5 else 1.0
		var near_post := Vector3(FieldDims.HALF_LENGTH, 0, sgn * FieldDims.GOAL_WIDTH * 0.5)
		var to_near := (near_post - spot).normalized()
		var centre := spot + (to_goal + to_near).normalized() * 9.15
		for i in wall.size():
			var w: FootballPlayer = wall[i]
			var pos := centre + side * (i - 1.5) * 0.62
			_place_player(w, pos, -to_goal)
			(w.controller as StandController).spot = pos
			(w.controller as StandController).has_spot = true
		_place_player(keeper, Vector3(FieldDims.HALF_LENGTH - 0.6, 0, -sgn * 0.8), Vector3(-1, 0, 0))
		var bc := _human_ctl as DrillBot
		if bc != null:
			bc.mode = DrillBot.Mode.SHOOT
			var far := Vector3(FieldDims.HALF_LENGTH, 0, -sgn * 2.8)
			bc.aim_dir = (far - spot).normalized()
			bc.power = _rng.randf_range(0.65, 0.9)
			bc.hold = 0.6
		hud.toast("FREE KICK %d / %d  ·  %.0f m" % [round_index, SET_PIECES, dist], UITheme.ACCENT2)
		_update_stats()
		return
	# Penalties: rounds 1–5 shooting, 6–10 keeping.
	var spot2 := Vector3(FieldDims.HALF_LENGTH - FieldDims.PENALTY_SPOT_DIST, 0, 0)
	ball.place(spot2)
	_place_player(keeper, Vector3(FieldDims.HALF_LENGTH - 0.3, 0, 0), Vector3(-1, 0, 0))
	var keeping := round_index > PENALTIES
	if keeping and not _keeping:
		_switch_to_keeping()
	if not keeping:
		_place_player(human, spot2 - Vector3(1.6, 0, 0), Vector3(1, 0, 0))
		var bc2 := _human_ctl as DrillBot
		if bc2 != null:
			bc2.mode = DrillBot.Mode.SHOOT
			bc2.aim_dir = Vector3(1, 0, _rng.randf_range(-0.28, 0.28)).normalized()
			bc2.power = _rng.randf_range(0.6, 0.85)
			bc2.hold = 0.5
		hud.toast("PENALTY %d / %d  ·  SHOOT" % [round_index, PENALTIES], UITheme.ACCENT2)
	else:
		_place_player(teammate, spot2 - Vector3(2.2, 0, 0.6), Vector3(1, 0, 0))
		var tb := teammate.controller as DrillBot
		tb.aim_dir = Vector3(1, 0, _rng.randf_range(-0.3, 0.3)).normalized()
		tb.power = _rng.randf_range(0.55, 0.9)
		tb.hold = 0.2
		if keeper.controller is ManualKeeperController:
			(keeper.controller as ManualKeeperController).reset()
		hud.toast("PENALTY %d / %d  ·  SAVE IT" % [round_index - PENALTIES, PENALTIES], UITheme.ACCENT2)
	_update_stats()


## Second half of the penalty drill: the user becomes the goalkeeper and an
## AI team-mate takes the kicks.
func _switch_to_keeping() -> void:
	_keeping = true
	var striker := human
	striker.controller = StandController.at(Vector3(FieldDims.HALF_LENGTH - 20.0, 0, 16.0))
	striker.is_human = false
	var tb := DrillBot.new()
	tb.mode = DrillBot.Mode.SHOOT
	teammate.controller = tb
	if DebugCapture.bot:
		keeper.controller = _keeper_ctl          # automated runs: AI keeper
	else:
		var mk := ManualKeeperController.new()
		mk.skill_scale = 1.0
		keeper.controller = mk
		keeper.is_human = true
	_set_human(keeper)
	hud.announce("YOUR TURN IN GOAL", "Stick = side (up = high) · shoot / pass = dive", UITheme.ACCENT, 2.4)
