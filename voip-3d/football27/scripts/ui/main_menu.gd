extends Node3D
## Front end: live stadium with an orbiting camera behind the menu UI.
## Every button leads to implemented functionality (no placeholders).

## Menu entries: [id, label, feature-card title, body]. Every enabled entry
## opens working functionality; CAREER MODE is shown as plain text only.
const ROOT := [
	["kickoff", "KICK OFF", "KICK OFF", "Full football match against an AI side: 11 v 11 or 5-a-side with kick-offs, throw-ins, corners, goal kicks, free kicks, penalties, offside, fouls and cards. Pick teams and kits, the stadium, weather and time, difficulty and your line-up — or watch the computer play itself."],
	["shootout", "PENALTY SHOOT-OUT", "PENALTY SHOOT-OUT", "Straight to penalties: five kicks each, then sudden death. Take your team's kicks and dive as the goalkeeper for the opponent's — or watch the computer take them all."],
	["tournament", "TOURNAMENT", "TOURNAMENT", "League, home-and-away league, groups + knock-out or a knock-out cup with byes and penalties. Play or simulate your fixtures; tables, bracket, golden boot, trophy ceremony and save slots."],
	["career", "CAREER MODE", "CAREER MODE", "Manage a club over many seasons: league fixtures, transfer windows with negotiations, contracts and wages, injuries and fitness, player development, youth academy, stadium expansion, board objectives and achievements."],
	["training", "TRAINING", "TRAINING", "Seven drills: free practice, shooting, 1v1, passing, dribbling slalom, free kicks and penalties (shooting and goalkeeping). Personal bests are saved."],
	["team", "TEAM MANAGEMENT", "TEAM MANAGEMENT", "Edit squads, line-ups, formations, tactics, captains and set-piece takers; transfer players; import and export CSV — or inspect every footballer in the 3D Squad Viewer."],
	["theatre", "REPLAY THEATRE", "REPLAY THEATRE", "Watch the highlights saved from your matches — goals, saves, woodwork and near misses — replayed in the original stadium from several camera angles, with slow motion."],
	["settings", "SETTINGS", "SETTINGS", "Graphics, display and resolution, audio, camera, gameplay, control remapping, gamepad and accessibility."],
	["exit", "EXIT GAME", "EXIT GAME", "Close FOOTBALL 27. Settings and records are already saved."],
]
const TRAINING := [
	["free", "TRAINING GROUND", "TRAINING GROUND", "Free practice with an AI team-mate against a reactive goalkeeper. Pass, dribble, shoot and switch players. Tracks goals, shots and pass accuracy."],
	["shooting", "SHOOTING CHALLENGE", "SHOOTING CHALLENGE", "60 seconds. Random spots between 17 and 28 metres. Beat the keeper — top-corner goals count double."],
	["1v1", "1V1 ATTACK", "1V1 ATTACK", "Ten attempts to beat a pressing AI defender and the goalkeeper. Tackles, jockeying and keeper rushes."],
	["passing", "PASSING PRACTICE", "PASSING PRACTICE", "60 seconds with three moving team-mates: pass to the highlighted one, they play it back. Passes of 20 m or more score double."],
	["dribbling", "DRIBBLING CHALLENGE", "DRIBBLING CHALLENGE", "A slalom through seven gates against the clock. Keep the ball close — a missed gate costs three seconds."],
	["freekick", "FREE-KICK PRACTICE", "FREE-KICK PRACTICE", "Ten free kicks from 18 to 30 metres. Bend or drive the ball past a four-man wall and the goalkeeper."],
	["penalty", "PENALTY PRACTICE", "PENALTY PRACTICE", "Take five penalties, then go in goal and try to save five: pick a side with the stick and dive with shoot or pass."],
]
const TEAM := [
	["squads", "SQUADS & DATABASE", "SQUADS & DATABASE", "18 fictional teams (two leagues and four national sides) and 322 players. Line-ups, formations, tactics, captains and takers; transfers; CSV import / export. All ratings are internal FOOTBALL 27 ratings."],
	["custom", "CUSTOM CLUB", "CUSTOM CLUB", "Create an original club: name, colours, home and away kits, crest, squad strength, home stadium and league. Use it in Kick Off, Tournament and Career."],
	["viewer", "SQUAD VIEWER (3D)", "SQUAD VIEWER", "Inspect every footballer up close: rotate the 3D model, look at faces, hair, kits (home / away / keeper), boots and body proportions, and preview animations."],
]

var _cam: Camera3D
var _t := 0.0
var _players: Array[FootballPlayer] = []
var _ui: Control
var _menu_root: Control
var _menu_box: VBoxContainer
var _menu_crumb: Label
var _card_title: Label
var _card_body: Label
var _card_extra: Label
var _card: PanelContainer
var _level := "root"
var _last_root := 0
var _focus_idx := 0
var _overlay_host: Control
var _overlay: Control = null


func _ready() -> void:
	FootballPlayer.use_avatars = GameSettings.player_models == 1
	var stadium := StadiumBuilder.new().configure(DebugCapture.stadium_overrides({
		"stadium": StadiumStyle.IDS[clampi(GameSettings.stadium, 0, StadiumStyle.IDS.size() - 1)],
		"time": Atmosphere.TIMES[clampi(GameSettings.time_of_day, 0, 2)],
		"weather": Atmosphere.WEATHERS[clampi(GameSettings.weather, 0, 3)]}))
	add_child(stadium)
	var ball := Ball.new()
	add_child(ball)
	ball.place(Vector3(0, 0, 0))
	var team := ClubLibrary.make(0)
	var rival := ClubLibrary.make(1)
	var spots := [[team, 9, Vector3(-0.9, 0, 0.4), Vector3(1, 0, -0.3)], [rival, 10, Vector3(1.2, 0, -0.6), Vector3(-1, 0, 0.4)], [team, 10, Vector3(-3.5, 0, -3), Vector3(1, 0, 0.5)]]
	for s in spots:
		var td: TeamData = s[0]
		var p := FootballPlayer.new()
		p.setup(FootballPlayer.Role.OUTFIELD, 0 if td == team else 1, td.attributes[s[1]], td.player_names[s[1]], td.numbers[s[1]])
		p.kit_primary = td.primary_color
		p.kit_shorts = td.shorts_color
		p.kit_socks = td.primary_color
		p.kit_def = td.kit("home")
		MatchFactory.apply_record(p, td.starter_records[s[1]], td)
		p.position = s[2]
		p.facing = (s[3] as Vector3).normalized()
		p.rotation.y = atan2(p.facing.x, p.facing.z)
		add_child(p)
		_players.append(p)

	_cam = Camera3D.new()
	_cam.fov = 40.0
	_cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(_cam)
	_cam.make_current()
	_build_ui()
	AudioBank.set_crowd(true)
	AudioBank.set_music(true)


func _exit_tree() -> void:
	AudioBank.set_crowd(false)
	AudioBank.set_music(false)


func _process(dt: float) -> void:
	_t += dt
	var a := _t * 0.06 + 0.6
	var r := 15.0 + sin(_t * 0.1) * 3.0
	_cam.position = Vector3(cos(a) * r, 3.2 + sin(_t * 0.13) * 1.0, sin(a) * r)
	_cam.look_at(Vector3(0, 0.9, 0), Vector3.UP)


func _physics_process(dt: float) -> void:
	for p in _players:
		p.post_ball_update(dt)


func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	_ui = Control.new()
	_ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ui.theme = UITheme.get_theme()
	layer.add_child(_ui)
	_ui.add_child(_gradient(Vector2(0, 0.5), Vector2(1, 0.5), 0.94, 0.0, Control.PRESET_LEFT_WIDE, 1200))
	_ui.add_child(_gradient(Vector2(0.5, 1), Vector2(0.5, 0), 0.9, 0.0, Control.PRESET_BOTTOM_WIDE, 300))
	_menu_root = Control.new()
	_menu_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_menu_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.add_child(_menu_root)
	# --- top bar: wordmark + status chips
	var top := HBoxContainer.new()
	HUD.place(top, Control.PRESET_TOP_WIDE, Vector2(96, 56), Vector2.ZERO)
	top.offset_right = -96
	top.offset_bottom = 150
	top.add_theme_constant_override("separation", 0)
	_menu_root.add_child(top)
	var mark := HBoxContainer.new()
	mark.add_theme_constant_override("separation", 10)
	mark.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(mark)
	mark.add_child(UITheme.display("FOOTBALL", 84, UITheme.TEXT, 800))
	var n27 := UITheme.display("27", 84, UITheme.ACCENT, 800)
	mark.add_child(n27)
	var chips := HBoxContainer.new()
	chips.add_theme_constant_override("separation", 10)
	chips.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(chips)
	var db := FootballDB.shared()
	for c in ["SEASON " + str(db.meta.get("season", "")), "DIFFICULTY · " + str(GameSettings.DIFFICULTY_NAMES[GameSettings.difficulty]).to_upper(),
			"%d TEAMS · %d PLAYERS" % [db.teams.size(), db.players.size()]]:
		chips.add_child(_chip(c))
	# --- left column
	var col := VBoxContainer.new()
	HUD.place(col, Control.PRESET_LEFT_WIDE, Vector2(96, 230), Vector2.ZERO)
	col.offset_right = 760
	col.offset_bottom = -120
	col.add_theme_constant_override("separation", 6)
	_menu_root.add_child(col)
	_menu_crumb = UITheme.caption("Main menu", 17, UITheme.ACCENT)
	col.add_child(_menu_crumb)
	col.add_child(UITheme.accent_bar(64, 4))
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 14)
	col.add_child(gap)
	_menu_box = VBoxContainer.new()
	_menu_box.add_theme_constant_override("separation", 2)
	col.add_child(_menu_box)
	# --- right feature card
	_card = PanelContainer.new()
	HUD.place(_card, Control.PRESET_BOTTOM_RIGHT, Vector2(-760, -440), Vector2(664, 0))
	_card.offset_bottom = -150
	_card.grow_vertical = Control.GROW_DIRECTION_BEGIN   # long text grows upwards, never over the footer
	_card.add_theme_stylebox_override("panel", UITheme.panel_box(Color(UITheme.BG, 0.82)))
	_menu_root.add_child(_card)
	var cv := VBoxContainer.new()
	cv.add_theme_constant_override("separation", 10)
	_card.add_child(cv)
	cv.add_child(UITheme.accent_bar(48, 4))
	_card_title = UITheme.display("", 50, UITheme.TEXT, 700)
	cv.add_child(_card_title)
	_card_body = UITheme.label("", 20, UITheme.TEXT_DIM, 500)
	_card_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	cv.add_child(_card_body)
	_card_extra = UITheme.label("", 19, UITheme.ACCENT, 700)
	_card_extra.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	cv.add_child(_card_extra)
	# --- bottom hints + footer
	var foot := HBoxContainer.new()
	HUD.place(foot, Control.PRESET_BOTTOM_WIDE, Vector2(96, -84), Vector2.ZERO)
	foot.offset_right = -96
	foot.offset_bottom = -44
	_menu_root.add_child(foot)
	var hints := UITheme.hint_bar([["↑↓", "Navigate"], ["ENTER", "Select"], ["ESC", "Back"]])
	hints.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(hints)
	foot.add_child(UITheme.label("Original game · fictional teams and players · internal ratings", 16, UITheme.TEXT_DIM, 500))
	# --- overlay host (full-screen sub-screens)
	_overlay_host = Control.new()
	_overlay_host.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay_host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.add_child(_overlay_host)
	_show_level("root", 0)
	UITheme.reveal(col, Vector2(-40, 0), 0.35)
	UITheme.reveal(_card, Vector2(40, 0), 0.35, 0.08)
	# Visual-inspection hook / return target.
	var want := str(DebugCapture.args.get("menu-panel", ""))
	if SceneRouter.menu_open != "":
		want = SceneRouter.menu_open
		SceneRouter.menu_open = ""
	match want:
		"match", "kickoff":
			_activate("kickoff")
		"tournament", "settings", "squads", "theatre", "career", "shootout", "custom":
			_activate(want)
		"highlights":
			_activate("theatre")
		"training", "team":
			_activate(want)
		"controls":
			_activate("settings")
			(_overlay as SettingsPanel).open_tab("controls")
		"bindings":
			_activate("settings")
			(_overlay as SettingsPanel).open_tab("controls")
			(_overlay as SettingsPanel).open_bindings()


func _gradient(from: Vector2, to: Vector2, a0: float, a1: float, preset: int, extent: float) -> TextureRect:
	var tr := TextureRect.new()
	var gt := GradientTexture2D.new()
	var g := Gradient.new()
	g.set_color(0, Color(UITheme.BG, a0))
	g.set_color(1, Color(UITheme.BG, a1))
	gt.gradient = g
	gt.fill_from = from
	gt.fill_to = to
	gt.width = 64
	gt.height = 64
	tr.texture = gt
	tr.stretch_mode = TextureRect.STRETCH_SCALE
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tr.set_anchors_preset(preset)
	if preset == Control.PRESET_LEFT_WIDE:
		tr.offset_right = extent
	else:
		tr.offset_top = -extent
	return tr


func _chip(text: String) -> PanelContainer:
	var p := PanelContainer.new()
	var st := UITheme.box(Color(1, 1, 1, 0.07), 3, 1, Color(1, 1, 1, 0.12))
	st.content_margin_left = 14
	st.content_margin_right = 14
	st.content_margin_top = 6
	st.content_margin_bottom = 6
	p.add_theme_stylebox_override("panel", st)
	p.add_child(UITheme.caption(text, 15, UITheme.TEXT))
	return p


func _items(level: String) -> Array:
	match level:
		"training":
			return TRAINING
		"team":
			return TEAM
	return ROOT


func _show_level(level: String, focus_index: int) -> void:
	_level = level
	for c in _menu_box.get_children():
		_menu_box.remove_child(c)
		c.queue_free()
	_menu_crumb.text = {"root": "Main menu", "training": "Main menu · Training", "team": "Main menu · Team management"}[level]
	var first: Control = null
	var items := _items(level)
	var k := 0
	for it in items:
		var e: Control = _entry(it)
		_menu_box.add_child(e)
		if e is Button and (first == null or k == focus_index):
			first = e
		k += 1
	if level != "root":
		var b := _entry(["back", "‹  BACK", "BACK", "Return to the main menu."])
		_menu_box.add_child(b)
	if first != null:
		first.grab_focus()
	if not UITheme.reduce_motion:
		var i := 0
		for e in _menu_box.get_children():
			UITheme.reveal(e, Vector2(-24, 0), 0.2, 0.03 * i)
			i += 1


func _entry(it: Array) -> Control:
	var id: String = it[0]
	var b := Button.new()
	b.text = it[1]
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size = Vector2(620, 70)
	b.add_theme_font_override("font", UITheme.display_font(700))
	b.add_theme_font_size_override("font_size", 50)
	var clear := StyleBoxFlat.new()
	clear.bg_color = Color(0, 0, 0, 0)
	clear.content_margin_left = 18
	var hov := UITheme.skew_box(Color(1, 1, 1, 0.06), 0.18)
	hov.content_margin_left = 18
	var foc := UITheme.skew_box(UITheme.ACCENT, 0.18)
	foc.content_margin_left = 18
	b.add_theme_stylebox_override("normal", clear)
	b.add_theme_stylebox_override("hover", hov)
	b.add_theme_stylebox_override("pressed", foc)
	b.add_theme_stylebox_override("focus", foc)
	b.add_theme_color_override("font_color", UITheme.TEXT)
	b.add_theme_color_override("font_hover_color", UITheme.TEXT)
	b.add_theme_color_override("font_focus_color", UITheme.BG)
	b.add_theme_color_override("font_pressed_color", UITheme.BG)
	b.add_theme_color_override("font_hover_pressed_color", UITheme.BG)
	b.focus_entered.connect(func() -> void:
		_show_card(it)
		UITheme._hover())
	b.mouse_entered.connect(func() -> void: b.grab_focus())
	b.pressed.connect(func() -> void:
		UITheme._click()
		_activate(id))
	return b


func _show_card(it: Array) -> void:
	_card_title.text = it[2]
	_card_body.text = it[3]
	var extra := ""
	match str(it[0]):
		"kickoff":
			extra = "Last settings: %d-minute match · %s" % [GameSettings.MATCH_LENGTHS[GameSettings.match_length], GameSettings.DIFFICULTY_NAMES[GameSettings.difficulty]]
		"tournament":
			var t: Tournament = SceneRouter.tournament
			if t != null:
				extra = "In progress: %s · %s" % [t.name, t.stage_text()]
			else:
				var r := SaveStore.read(SaveStore.slot_name("tournament", 0)) if not DebugCapture.bot else {}
				extra = ("Autosave: " + str(r["label"])) if r.get("ok", false) else "No tournament in progress."
		"career":
			var c: Career = SceneRouter.career
			if c != null:
				extra = c.label()
			else:
				var r2 := SaveStore.read(SaveStore.slot_name("career", 0)) if not DebugCapture.bot else {}
				extra = ("Autosave: " + str(r2["label"])) if r2.get("ok", false) else "No career in progress."
		"theatre":
			var n := HighlightsStore.list().size()
			extra = "%d saved match%s." % [n, "" if n == 1 else "es"] if n > 0 else "No saved highlights yet."
		"shooting":
			extra = "Personal best: %d" % GameSettings.best_shooting
		"1v1":
			extra = "Personal best: %d / 10" % GameSettings.best_one_v_one
		"passing", "freekick", "penalty":
			var b := int(GameSettings.records[str(it[0])])
			extra = ("Personal best: %d" % b) if b > 0 else "No personal best yet."
		"dribbling":
			var bd := int(GameSettings.records["dribbling"])
			extra = ("Personal best: %.1f s" % (bd / 10.0)) if bd > 0 else "No personal best yet."
	_card_extra.text = extra
	_card_extra.visible = extra != ""
	UITheme.reveal(_card, Vector2.ZERO, 0.15)


func _activate(id: String) -> void:
	_focus_idx = _index_of(_items(_level), id)
	if _level == "root":
		_last_root = _focus_idx
	match id:
		"kickoff", "shootout":
			var pm := PreMatchScreen.new()
			pm.mode = "shootout" if id == "shootout" else "match"
			pm.closed.connect(_close_overlay)
			_open(pm)
		"career":
			var cs := CareerScreen.new()
			cs.bot = DebugCapture.bot
			cs.closed.connect(_close_overlay)
			cs.play_match.connect(_play_career)
			_open(cs)
		"custom":
			var cc := CustomClubScreen.new()
			cc.closed.connect(_close_overlay)
			_open(cc)
		"tournament":
			var ts := TournamentScreen.new()
			ts.bot = DebugCapture.bot
			ts.closed.connect(_close_overlay)
			ts.play_fixture.connect(_play_fixture)
			_open(ts)
		"training", "team":
			_show_level(id, 0)
		"free", "shooting", "1v1", "passing", "dribbling", "freekick", "penalty":
			SceneRouter.goto_training(id)
		"squads":
			var host := Control.new()
			host.set_anchors_preset(Control.PRESET_FULL_RECT)
			var dim := ColorRect.new()
			dim.color = Color(UITheme.BG, 0.9)
			dim.set_anchors_preset(Control.PRESET_FULL_RECT)
			host.add_child(dim)
			var cc := CenterContainer.new()
			cc.set_anchors_preset(Control.PRESET_FULL_RECT)
			host.add_child(cc)
			var sq := SquadScreen.new()
			sq.closed.connect(_close_overlay)
			cc.add_child(sq)
			host.set_meta("focus", sq)
			_open(host)
		"viewer":
			SceneRouter.goto_inspect()
		"theatre":
			var hs := HighlightsScreen.new()
			hs.closed.connect(_close_overlay)
			_open(hs)
		"settings":
			var sp := SettingsPanel.new()
			sp.closed.connect(_close_overlay)
			_open(sp)
		"exit":
			get_tree().quit()
		"back":
			_show_level("root", _last_root)


func _index_of(items: Array, id: String) -> int:
	for i in items.size():
		if items[i][0] == id:
			return i
	return 0


func _play_career() -> void:
	var c: Career = SceneRouter.career
	if c == null or c.next_fixture() < 0:
		return
	var pm := PreMatchScreen.new()
	pm.source_db = c.db
	pm.extra_cfg = c.match_config()
	pm.closed.connect(func() -> void: _activate("career"))
	_open(pm)


func _play_fixture(index: int) -> void:
	var pm := PreMatchScreen.new()
	pm.tournament = SceneRouter.tournament
	pm.fixture = index
	pm.closed.connect(func() -> void: _activate("tournament"))
	_open(pm)


func _open(panel: Control) -> void:
	if _overlay != null:
		_overlay.queue_free()
	_overlay = panel
	_menu_root.visible = false
	_overlay_host.add_child(panel)
	var f: Variant = panel.get_meta("focus") if panel.has_meta("focus") else panel
	if f != null and (f as Object).has_method("focus_first"):
		(f as Object).call("focus_first")
	UITheme.reveal(panel, Vector2(0, 0), 0.18)


func _close_overlay() -> void:
	if _overlay != null:
		_overlay.queue_free()
		_overlay = null
	_menu_root.visible = true
	_show_level(_level, _focus_idx)


func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed("pause") and not event.is_action_pressed("ui_cancel"):
		return
	if _overlay != null:
		if _overlay is SettingsPanel and (_overlay as SettingsPanel).is_listening():
			return
		if _overlay.has_method("back"):
			_overlay.call("back")
		else:
			_close_overlay()
		get_viewport().set_input_as_handled()
	elif _level != "root":
		_show_level("root", _last_root)
		get_viewport().set_input_as_handled()
