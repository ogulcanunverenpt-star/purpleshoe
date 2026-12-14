class_name ShootoutDirector
extends Node
## Runs kicks from the penalty mark inside a match scene: the standalone
## PENALTY SHOOTOUT mode and drawn knock-out ties.
##  * order and winner from PenaltyShootout (alternating, best of five, early
##    finish, sudden death);
##  * MatchRules places each kick at the shoot-out goal and decides it;
##  * the user takes his team's kicks (aim + charged shot, as in the match)
##    and keeps goal for the opponents' (ManualKeeperController); the other
##    side is the AI (penalty taker / keeper AI) with the chosen difficulty;
##  * everybody else waits in the centre circle (StandController).

signal finished(winner: int, shootout: PenaltyShootout)

const BETWEEN_KICKS := 1.9

var session: MatchSession
var shootout: PenaltyShootout
var end_side := 1
var running := false

var _keeper_ctl: Array = [null, null]
var _taker: FootballPlayer = null
var _wait := -1.0
var _layer: CanvasLayer
var _rows: Array = []          # per team HBox of kick markers
var _hint: Label
var _score_l: Label
var _phase_l: Label


func start(first_team: int) -> void:
	var ctx := session.ctx
	var rules := session.rules
	var orders := [[], []]
	for t in 2:
		var recs := []
		for p: FootballPlayer in ctx.players:
			if p.team_id == t and not p.sent_off and p.visible and p.player_id != "":
				recs.append(_record_of(p))
		var taker_id := str(session.teams[t].takers.get("penalty", ""))
		orders[t] = PenaltyShootout.make_order(recs, taker_id)
		for p: FootballPlayer in ctx.players:
			if p.team_id == t and p.role == FootballPlayer.Role.GOALKEEPER and _keeper_ctl[t] == null:
				_keeper_ctl[t] = p.controller
	shootout = PenaltyShootout.create(first_team, orders[0], orders[1])
	end_side = 1
	running = true
	session.subs.ai_teams = [false, false]   # no changes during the shoot-out
	rules.begin_shootout(end_side)
	ctx.ball.place(Vector3(end_side * (FieldDims.HALF_LENGTH - FieldDims.PENALTY_SPOT_DIST), 0, 0))
	for p: FootballPlayer in ctx.players:
		p.controller = StandController.at(_wait_spot(p))
		if p.visible:
			rules._snap(p, _wait_spot(p), Vector3(end_side, 0, 0))
	session.hud.cut_flash()
	rules.shootout_kick_taken.connect(_on_kick)
	_build_board()
	DebugCapture.log_event("shootout started, %s kick first" % session.teams[first_team].team_name)
	session.voice.event("shootout", session._vctx(null, first_team))
	session.voice.pa("Kicks from the penalty mark. %s will kick first." % session.teams[first_team].team_name)
	_wait = 2.4


func _record_of(p: FootballPlayer) -> PlayerRecord:
	var r := PlayerRecord.new()
	r.id = p.player_id
	r.positions = PackedStringArray(["GK" if p.role == FootballPlayer.Role.GOALKEEPER else "ST"])
	r.attributes = {"finishing": p.attributes.finishing, "composure": p.attributes.composure}
	return r


func _wait_spot(p: FootballPlayer) -> Vector3:
	return session.rules._shootout_wait_spot(p)


func _node(team: int, id: String) -> FootballPlayer:
	for p: FootballPlayer in session.ctx.players:
		if p.team_id == team and p.player_id == id and not p.sent_off:
			return p
	return null


func _physics_process(dt: float) -> void:
	if not running:
		return
	if _wait > 0.0:
		_wait -= dt
		if _wait <= 0.0:
			_next_kick()
	# The taker stops being a taker once the ball is struck.
	if _taker != null and session.rules.phase == MatchRules.Phase.PLAYING and not (_taker.controller is StandController):
		if session.human == _taker:
			_taker.is_human = false
		_taker.controller = StandController.at(_wait_spot(_taker))


func _next_kick() -> void:
	var team := shootout.next_team()
	if team < 0:
		_finish()
		return
	var id := shootout.next_taker(team)
	var kicker := _node(team, id)
	if kicker == null:
		# Not on the pitch any more: record nothing, use the next in line.
		(shootout.order[team] as Array).erase(id)
		_wait = 0.1
		return
	var rules := session.rules
	var ctx := session.ctx
	rules.award_shootout_kick(team, kicker)
	_taker = kicker
	var human_team := session.human_team
	for p: FootballPlayer in ctx.players:
		p.is_human = false
		if p.model != null:
			p.model.set_controlled(false)
		if p == kicker:
			continue
		var keeps := p.role == FootballPlayer.Role.GOALKEEPER and p.team_id == 1 - team
		if keeps:
			if human_team == p.team_id:
				var mk := ManualKeeperController.new()
				var orig := _keeper_ctl[p.team_id] as KeeperAI
				if orig != null:
					mk.brain = orig.brain
					mk.profile = orig.profile
				p.controller = mk
				p.is_human = true
				if p.model != null:
					p.model.set_controlled(true)
				_hint.text = "YOU'RE IN GOAL  ·  Stick ←/→ to pick a side (↑ = high), SHOOT or PASS to dive"
			else:
				p.controller = _keeper_ctl[p.team_id] if _keeper_ctl[p.team_id] != null else KeeperAI.new()
		else:
			p.controller = StandController.at(_wait_spot(p))
	if team == human_team:
		session._human_ctl.charging_action = ""
		kicker.controller = session._human_ctl
		kicker.is_human = true
		session.human = kicker
		session.hud.minimap.human = kicker
		if kicker.model != null:
			kicker.model.set_controlled(true)
		_hint.text = "YOUR KICK  ·  %s  ·  Aim with the stick, hold SHOOT for power" % kicker.display_name
	else:
		kicker.controller = OutfieldAI.new(session.brains[team])
		if human_team < 0:
			_hint.text = ""
	_hint.visible = _hint.text != "" and human_team >= 0
	_place_camera(kicker)
	_phase_l.text = ("SUDDEN DEATH" if shootout.in_sudden_death() else "KICK %d OF 5" % (shootout.taken(team) + 1)) + "  ·  " + session.teams[team].team_name.to_upper()
	DebugCapture.log_event("shootout kick: %s (team %d)" % [kicker.display_name, team])


## Broadcast-style shot from behind the penalty taker.
func _place_camera(kicker: FootballPlayer) -> void:
	var cam := session.camera
	var spot := Vector3(end_side * (FieldDims.HALF_LENGTH - FieldDims.PENALTY_SPOT_DIST), 0, 0)
	cam.cinematic = true
	cam.place(spot + Vector3(-end_side * 8.5, 3.1, 2.2), FieldDims.goal_centre(end_side) + Vector3(0, 1.0, 0), 38.0)
	session.camera.focus_player = kicker


func _on_kick(team: int, taker: Node3D, scored: bool) -> void:
	shootout.record(team, scored)
	var who := (taker as FootballPlayer).display_name if taker != null else ""
	var hud := session.hud
	if scored:
		hud.announce("SCORED", who, session.teams[team].primary_color.lightened(0.3), 1.4)
		AudioBank.play("net", -2.0)
		AudioBank.play("cheer", -4.0)
		session.stadium.crowd_event("goal", team)
	else:
		hud.announce("MISSED" if not _keeper_touched() else "SAVED", who, UITheme.DANGER, 1.4)
		AudioBank.play("ooh", -3.0)
		session.stadium.crowd_event("chance", team)
	session.voice.event("shootout_goal" if scored else "shootout_miss", session._vctx(taker as FootballPlayer, team))
	_refresh_board()
	DebugCapture.log_event("shootout kick %s by %s -> %d-%d" % ["scored" if scored else "missed", who, shootout.goals(0), shootout.goals(1)])
	_wait = BETWEEN_KICKS
	if shootout.is_decided():
		_wait = 2.2


func _keeper_touched() -> bool:
	var lk := session.ball.last_kicker as FootballPlayer
	return lk != null and lk.role == FootballPlayer.Role.GOALKEEPER


func _finish() -> void:
	running = false
	_wait = -1.0
	var w := shootout.winner()
	session.camera.cinematic = false
	session.camera.resume(false)
	_hint.visible = false
	DebugCapture.log_event("shootout finished: %s win %d-%d" % [session.teams[w].team_name, shootout.goals(w), shootout.goals(1 - w)])
	AudioBank.play("whistle_long", -3.0)
	session.voice.event("shootout_win", session._vctx(null, w))
	finished.emit(w, shootout)


func result_text() -> String:
	var w := shootout.winner()
	if w < 0:
		return ""
	return "%s win %d–%d on penalties" % [session.teams[w].team_name, shootout.goals(w), shootout.goals(1 - w)]


# ------------------------------------------------------------------ board
func _build_board() -> void:
	_layer = CanvasLayer.new()
	_layer.layer = 12
	add_child(_layer)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = UITheme.get_theme()
	_layer.add_child(root)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UITheme.panel_box(Color(UITheme.BG, 0.86)))
	HUD.place(panel, Control.PRESET_CENTER_TOP, Vector2(-330, 24), Vector2(660, 0))
	root.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	panel.add_child(v)
	var head := HBoxContainer.new()
	v.add_child(head)
	var cap := UITheme.caption("Penalty shoot-out", 16, UITheme.ACCENT)
	cap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(cap)
	_score_l = UITheme.display("0 - 0", 30, UITheme.TEXT, 800)
	head.add_child(_score_l)
	for t in 2:
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 8)
		v.add_child(h)
		h.add_child(UITheme.color_chip(UITheme.team_tint(session.teams[t].primary_color), 6, 26))
		var nm := UITheme.display(session.teams[t].short_name, 24, UITheme.TEXT, 700)
		nm.custom_minimum_size = Vector2(90, 0)
		h.add_child(nm)
		var marks := HBoxContainer.new()
		marks.add_theme_constant_override("separation", 6)
		h.add_child(marks)
		_rows.append(marks)
	_phase_l = UITheme.caption("", 14, UITheme.TEXT_DIM)
	v.add_child(_phase_l)
	_hint = UITheme.label("", 18, UITheme.ACCENT, 700)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	HUD.place(_hint, Control.PRESET_CENTER_TOP, Vector2(-700, 160), Vector2(1400, 40))
	_hint.visible = false
	root.add_child(_hint)
	_refresh_board()


func _refresh_board() -> void:
	_score_l.text = "%d - %d" % [shootout.goals(0), shootout.goals(1)]
	for t in 2:
		var row: HBoxContainer = _rows[t]
		for c in row.get_children():
			c.queue_free()
		var n := maxi(PenaltyShootout.REGULATION, maxi(shootout.taken(0), shootout.taken(1)))
		for i in n:
			var k: Array = shootout.kicks[t]
			var col := Color(1, 1, 1, 0.14)
			if i < k.size():
				col = UITheme.ACCENT if k[i] else UITheme.DANGER
			row.add_child(UITheme.color_chip(col, 22, 22))
