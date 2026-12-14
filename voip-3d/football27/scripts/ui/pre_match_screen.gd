class_name PreMatchScreen
extends Control
## Kick-off flow in four steps: TEAMS (teams, kits, side) → CONDITIONS
## (format, length, difficulty, stadium, time, weather, intro) → LINE-UP
## (formation, tactics, XI / bench swaps on a pitch) → PREVIEW (star player
## renders, ratings, KICK OFF). Line-up edits live in a working copy of the
## database that is handed to the match (the saved squads are not changed).

signal closed

const STEPS := ["TEAMS", "CONDITIONS", "LINE-UP", "PREVIEW"]

var db: FootballDB
var home_i := 0
var away_i := 1
var home_kit := 0              # 0 home kit, 1 away kit
var away_kit := 0
var side := 0                  # 0 play home, 1 play away, 2 watch
var tournament: Tournament = null
var fixture := -1
## "match" or "shootout" (penalty shoot-out mode: no format / length).
var mode := "match"
## Fixed teams (tournament / career fixtures): [home id, away id].
var fixed: Array = []
## Career: its own database, extra match config (fitness, fixture, side).
var source_db: FootballDB = null
var extra_cfg := {}
var caption := ""
var knockout := false
var _step := 0
var _pages: Array[Control] = []
var _step_buttons: Array[Button] = []
var _next: Button
var _crumb: Label
var _title_box: VBoxContainer
# teams page
var _cards := []               # per side: {sel, crest, kit_sel, swatch, lines, clash}
var _side_sel: UISelector
# conditions page
var _cond := {}
# line-up page
var _edit_side := 0
var _edit_sel: UISelector
var _form_sel: UISelector
var _tac_sel: UISelector
var _pitch: Control
var _bench: ItemList
var _bench_ids: Array = []
var _picked := ""
var _lineup_info: Label
# preview page
var _preview_box: HBoxContainer


func _ready() -> void:
	theme = UITheme.get_theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	db = (source_db if source_db != null else FootballDB.shared()).duplicate_db()
	if tournament != null and fixture >= 0:
		var f: Dictionary = tournament.fixtures[fixture]
		fixed = [str(f["home"]), str(f["away"])]
		side = 0 if str(f["home"]) == tournament.user_team else 1
		knockout = tournament.is_knockout_fixture(fixture)
		var lab := tournament.round_label(int(f["round"]))
		caption = "%s · %s" % [tournament.name, lab]
	elif extra_cfg.has("home_id"):
		fixed = [str(extra_cfg["home_id"]), str(extra_cfg["away_id"])]
		side = int(extra_cfg.get("human_team", 0))
		caption = str(extra_cfg.get("caption", ""))
	if not fixed.is_empty():
		home_i = ClubLibrary.index_of(fixed[0])
		away_i = ClubLibrary.index_of(fixed[1])
	var bg := ColorRect.new()
	bg.color = Color(UITheme.BG, 0.93)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var m := MarginContainer.new()
	m.set_anchors_preset(Control.PRESET_FULL_RECT)
	for s in ["left", "right"]:
		m.add_theme_constant_override("margin_" + s, 96)
	m.add_theme_constant_override("margin_top", 52)
	m.add_theme_constant_override("margin_bottom", 40)
	add_child(m)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 22)
	m.add_child(v)
	var head := HBoxContainer.new()
	v.add_child(head)
	var crumb := caption if caption != "" else ("Penalty shoot-out" if mode == "shootout" else "Exhibition match")
	_title_box = UITheme.screen_title("Penalty Shoot-out" if mode == "shootout" else "Kick Off", crumb)
	_title_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_title_box)
	var steps := HBoxContainer.new()
	steps.add_theme_constant_override("separation", 6)
	steps.size_flags_vertical = Control.SIZE_SHRINK_END
	head.add_child(steps)
	for i in STEPS.size():
		var b := Button.new()
		b.text = "%d  %s" % [i + 1, STEPS[i]]
		b.custom_minimum_size = Vector2(230, 50)
		b.focus_mode = Control.FOCUS_NONE
		var idx := i
		b.pressed.connect(func() -> void:
			UITheme._click()
			_go(idx))
		steps.add_child(b)
		_step_buttons.append(b)
	var body := Control.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(body)
	for builder in [_build_teams, _build_conditions, _build_lineup, _build_preview]:
		var page := VBoxContainer.new()
		page.set_anchors_preset(Control.PRESET_FULL_RECT)
		page.visible = false
		body.add_child(page)
		_pages.append(page)
		builder.call(page)
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 20)
	v.add_child(foot)
	foot.add_child(UITheme.button("BACK", _back, 200))
	var hints := UITheme.hint_bar([["←→", "Change"], ["↑↓", "Move"], ["ENTER", "Confirm"], ["ESC", "Back"]])
	hints.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hints.alignment = BoxContainer.ALIGNMENT_CENTER
	foot.add_child(hints)
	_next = UITheme.button("NEXT", _forward, 300, true)
	foot.add_child(_next)
	_refresh_teams()
	_go(clampi(int(str(DebugCapture.args.get("prematch-step", "1"))) - 1, 0, STEPS.size() - 1))
	# End-to-end test hook (bot runs only): step through every page, then kick off.
	if DebugCapture.bot and DebugCapture.args.has("flow-test"):
		for i in STEPS.size():
			get_tree().create_timer(1.2 + i * 1.6).timeout.connect(func() -> void:
				DebugCapture.snap("prematch_%d" % (_step + 1))
				DebugCapture.log_event("flow: pre-match step %d (%s)" % [_step + 1, STEPS[_step]])
				get_tree().create_timer(0.3).timeout.connect(_forward))


func focus_first() -> void:
	_focus_page()


func _focus_page() -> void:
	match _step:
		0: (_cards[0]["sel"] as Control).grab_focus() if fixed.is_empty() else (_cards[0]["kit_sel"] as Control).grab_focus()
		1: (_cond["format" if _cond.has("format") else "difficulty"] as Control).grab_focus()
		2: _form_sel.grab_focus()
		3: _next.grab_focus()


func back() -> void:
	_back()


func _back() -> void:
	if _step > 0:
		_go(_step - 1)
	else:
		closed.emit()


func _forward() -> void:
	if _step < STEPS.size() - 1:
		_go(_step + 1)
	else:
		_kick_off()


func _go(i: int) -> void:
	_step = i
	for k in _pages.size():
		_pages[k].visible = k == i
	for k in _step_buttons.size():
		var b := _step_buttons[k]
		var on := k == i
		b.add_theme_stylebox_override("normal", UITheme.skew_box(UITheme.ACCENT if on else Color(1, 1, 1, 0.05), 0.2))
		b.add_theme_color_override("font_color", UITheme.BG if on else (UITheme.TEXT if k < i else UITheme.TEXT_DIM))
	_next.text = "KICK OFF" if i == STEPS.size() - 1 else "NEXT  ›"
	if i == 2:
		_refresh_lineup()
	if i == 3:
		_refresh_preview()
	UITheme.reveal(_pages[i], Vector2.ZERO, 0.2)
	_focus_page()


func _team_id(s: int) -> String:
	if not fixed.is_empty():
		return str(fixed[s])
	return ClubLibrary.team_id(home_i if s == 0 else away_i)


func _make_td(s: int) -> TeamData:
	return db.team_data(_team_id(s))


# ================================================================== TEAMS
func _build_teams(page: VBoxContainer) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 32)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_child(row)
	var names := []
	var subs := []
	for i in ClubLibrary.count():
		var t: Dictionary = db.team(ClubLibrary.team_id(i))
		names.append(str(t["name"]))
		var comp := str(db.competitions.get(str(t.get("league", "")), {}).get("name", "National team" if t.get("kind") == "national" else ""))
		subs.append("%s · Rated %d" % [comp, db.team_rating(ClubLibrary.team_id(i))])
	for s in 2:
		var card := PanelContainer.new()
		card.custom_minimum_size = Vector2(640, 0)
		card.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var cv := VBoxContainer.new()
		cv.add_theme_constant_override("separation", 16)
		card.add_child(cv)
		var cap := UITheme.caption("Home team" if s == 0 else "Away team", 18, UITheme.ACCENT)
		cv.add_child(cap)
		var top := HBoxContainer.new()
		top.add_theme_constant_override("separation", 24)
		cv.add_child(top)
		var crest := TeamCrest.make({}, 150)
		top.add_child(crest)
		var tv := VBoxContainer.new()
		tv.add_theme_constant_override("separation", 10)
		tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		top.add_child(tv)
		var sel := UISelector.make(names, home_i if s == 0 else away_i, 460, subs)
		if not fixed.is_empty():
			var fid := str(fixed[s])
			sel = UISelector.make([str(db.team(fid).get("name", fid))], 0, 460, ["Rated %d" % db.team_rating(fid)])
		var sd := s
		sel.changed.connect(func(i: int) -> void:
			if sd == 0:
				home_i = i
			else:
				away_i = i
			_refresh_teams())
		if not fixed.is_empty():
			sel.process_mode = Control.PROCESS_MODE_DISABLED
			sel.focus_mode = Control.FOCUS_NONE
		tv.add_child(sel)
		var lines := VBoxContainer.new()
		lines.add_theme_constant_override("separation", 4)
		tv.add_child(lines)
		var kit_row := HBoxContainer.new()
		kit_row.add_theme_constant_override("separation", 20)
		cv.add_child(kit_row)
		var swatch := KitSwatch.make({}, Vector2(110, 128))
		kit_row.add_child(swatch)
		var kv := VBoxContainer.new()
		kv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		kv.alignment = BoxContainer.ALIGNMENT_CENTER
		kit_row.add_child(kv)
		kv.add_child(UITheme.caption("Kit", 16))
		var ksel := UISelector.make(["Home kit", "Away kit"], 0, 460)
		ksel.changed.connect(func(i: int) -> void:
			if sd == 0:
				home_kit = i
			else:
				away_kit = i
			_refresh_teams())
		kv.add_child(ksel)
		var clash := UITheme.label("", 16, UITheme.WARN, 600)
		kv.add_child(clash)
		_cards.append({"sel": sel, "crest": crest, "kit_sel": ksel, "swatch": swatch, "lines": lines, "clash": clash})
		row.add_child(card)
		if s == 0:
			var mid := VBoxContainer.new()
			mid.alignment = BoxContainer.ALIGNMENT_CENTER
			mid.add_theme_constant_override("separation", 18)
			var vs := UITheme.display("VS", 96, UITheme.ACCENT, 800)
			vs.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			mid.add_child(vs)
			mid.add_child(UITheme.caption("You control", 16))
			_side_sel = UISelector.make(["Home team", "Away team", "Watch (CPU v CPU)"], side, 300)
			_side_sel.changed.connect(func(i: int) -> void: side = i)
			if not fixed.is_empty():
				_side_sel.process_mode = Control.PROCESS_MODE_DISABLED
				_side_sel.focus_mode = Control.FOCUS_NONE
			mid.add_child(_side_sel)
			row.add_child(mid)
	if not fixed.is_empty():
		var note := UITheme.label("Competition fixture: the teams are fixed. Line-up changes here apply to this match only." + ("  Knock-out tie: a draw goes to penalties." if knockout else ""), 17, UITheme.TEXT_DIM)
		note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		page.add_child(note)


static func line_bar(tag: String, value: int, c: Color = UITheme.ACCENT, w := 300.0) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	var l := UITheme.caption(tag, 15)
	l.custom_minimum_size = Vector2(40, 0)
	h.add_child(l)
	var track := ColorRect.new()
	track.color = Color(1, 1, 1, 0.08)
	track.custom_minimum_size = Vector2(w, 8)
	track.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(track)
	var fill := ColorRect.new()
	fill.color = c
	fill.size = Vector2(w * clampf((value - 40.0) / 55.0, 0.04, 1.0), 8)
	track.add_child(fill)
	var n := UITheme.display(str(value), 22, UITheme.TEXT, 700)
	h.add_child(n)
	return h


func _kit_dict(s: int) -> Dictionary:
	var td := _make_td(s)
	var k := td.kit("away" if (home_kit if s == 0 else away_kit) == 1 else "home")
	return k


func _refresh_teams() -> void:
	if away_i == home_i and fixed.is_empty():
		away_i = (home_i + 1) % ClubLibrary.count()
		(_cards[1]["sel"] as UISelector).select(away_i)
	for s in 2:
		var c: Dictionary = _cards[s]
		var tid := _team_id(s)
		(c["crest"] as TeamCrest).set_crest(db.kits.get(tid, {}).get("crest", {}))
		var lines: VBoxContainer = c["lines"]
		for ch in lines.get_children():
			ch.queue_free()
		var tl := db.team_lines(tid)
		for pair in [["ATT", "att"], ["MID", "mid"], ["DEF", "def"], ["GK", "gk"]]:
			lines.add_child(line_bar(pair[0], int(tl[pair[1]])))
		(c["swatch"] as KitSwatch).set_kit(_kit_dict(s))
	# Clash preview: same rule the match uses.
	var h := _make_td(0)
	var a := _make_td(1)
	ClubLibrary.wear(h, "away" if home_kit == 1 else "home")
	ClubLibrary.wear(a, "away" if away_kit == 1 else "home")
	var before := a.primary_color
	ClubLibrary.resolve_clash(h, a)
	var clashed := a.primary_color != before
	(_cards[1]["clash"] as Label).text = "Colour clash — the away side will wear its change kit." if clashed else ""
	if clashed:
		(_cards[1]["swatch"] as KitSwatch).set_kit(a.kit("away"))


# ================================================================== CONDITIONS
func _build_conditions(page: VBoxContainer) -> void:
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 48)
	grid.add_theme_constant_override("v_separation", 18)
	grid.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	page.add_child(grid)
	var lengths := []
	for mm in GameSettings.MATCH_LENGTHS:
		lengths.append("%d minutes" % mm)
	if mode != "shootout":
		_cond_row(grid, "format", "Format", ["11 v 11", "5-a-side"], 0, ["Full teams, substitutions, all laws", "Five per side, no bench"])
		_cond_row(grid, "length", "Match length", lengths, GameSettings.match_length, [])
	_cond_row(grid, "difficulty", "Difficulty", GameSettings.DIFFICULTY_NAMES, GameSettings.difficulty,
		["Forgiving shape and slow reads", "Some mistakes", "Organised and alert", "Sharp decisions, quick pressing", "Elite reading of the game"])
	var stadiums := ["Home team's ground"] + Array(StadiumStyle.display_names())
	_cond_row(grid, "stadium", "Stadium", stadiums, 0, [])
	_cond_row(grid, "time", "Time of day", Atmosphere.TIME_NAMES, clampi(GameSettings.time_of_day, 0, 2), ["Afternoon sun", "Low golden sun", "Floodlights"])
	_cond_row(grid, "weather", "Weather", Atmosphere.WEATHER_NAMES, clampi(GameSettings.weather, 0, 3), ["Dry, clear sky", "Overcast", "Rain and a wet pitch (visual)", "Mist over the stadium"])
	_cond_row(grid, "intro", "Stadium intro", ["On", "Off"], 0 if GameSettings.show_intro else 1, ["Fly-over before kick-off", "Straight to kick-off"])
	if _cond.has("format") and not fixed.is_empty():
		(_cond["format"] as UISelector).process_mode = Control.PROCESS_MODE_DISABLED
		(_cond["format"] as UISelector).focus_mode = Control.FOCUS_NONE
	var note := UITheme.label("Difficulty changes how well the computer reads the game — never player speed or accuracy.", 17, UITheme.TEXT_DIM)
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	page.add_child(note)


func _cond_row(grid: GridContainer, key: String, title: String, items: Array, sel: int, subs: Array) -> void:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	v.add_child(UITheme.caption(title, 17))
	var s := UISelector.make(items, sel, 600, subs)
	if key == "stadium":
		s.subs = _stadium_subs()
	v.add_child(s)
	grid.add_child(v)
	_cond[key] = s


func _stadium_subs() -> Array:
	var out := ["The home club's own stadium"]
	for id in StadiumStyle.IDS:
		out.append(StadiumStyle.preset(id).inspiration.get_slice(",", 0).get_slice(" (", 0))
	return out


# ================================================================== LINE-UP
func _build_lineup(page: VBoxContainer) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 32)
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_child(row)
	var left := VBoxContainer.new()
	left.add_theme_constant_override("separation", 12)
	left.custom_minimum_size = Vector2(440, 0)
	row.add_child(left)
	left.add_child(UITheme.caption("Team", 16))
	_edit_sel = UISelector.make(["Home", "Away"], 0, 440)
	_edit_sel.changed.connect(func(i: int) -> void:
		_edit_side = i
		_picked = ""
		_refresh_lineup())
	left.add_child(_edit_sel)
	left.add_child(UITheme.caption("Formation", 16))
	_form_sel = UISelector.make(Formation.IDS, 0, 440)
	_form_sel.changed.connect(func(i: int) -> void:
		db.teams[_team_id(_edit_side)]["formation"] = Formation.IDS[i]
		db.auto_pick(_team_id(_edit_side))
		_refresh_lineup())
	left.add_child(_form_sel)
	left.add_child(UITheme.caption("Tactics", 16))
	_tac_sel = UISelector.make(TeamTactics.PRESETS, 0, 440)
	_tac_sel.changed.connect(func(i: int) -> void:
		db.teams[_team_id(_edit_side)]["tactics"] = TeamTactics.PRESETS[i])
	left.add_child(_tac_sel)
	left.add_child(UITheme.button("AUTO-PICK BEST XI", func() -> void:
		db.auto_pick(_team_id(_edit_side))
		_picked = ""
		_refresh_lineup(), 440))
	_lineup_info = UITheme.label("", 17, UITheme.TEXT_DIM)
	_lineup_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_lineup_info.custom_minimum_size = Vector2(440, 0)
	left.add_child(_lineup_info)
	_pitch = Panel.new()
	_pitch.custom_minimum_size = Vector2(760, 0)
	_pitch.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pitch.draw.connect(_draw_pitch)
	_pitch.resized.connect(_place_tokens)
	var pst := StyleBoxFlat.new()
	pst.bg_color = Color(0.06, 0.2, 0.12)
	pst.set_corner_radius_all(6)
	_pitch.add_theme_stylebox_override("panel", pst)
	row.add_child(_pitch)
	var right := VBoxContainer.new()
	right.add_theme_constant_override("separation", 8)
	right.custom_minimum_size = Vector2(440, 0)
	row.add_child(right)
	right.add_child(UITheme.caption("Bench & reserves", 16))
	_bench = ItemList.new()
	_bench.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_bench.add_theme_font_size_override("font_size", 19)
	_bench.item_selected.connect(func(i: int) -> void:
		if i < _bench_ids.size() and _bench_ids[i] != "":
			_pick(str(_bench_ids[i])))
	right.add_child(_bench)


func _draw_pitch() -> void:
	var s := _pitch.size
	var r := Rect2(Vector2(30, 24), s - Vector2(60, 48))
	var line := Color(1, 1, 1, 0.45)
	for i in 8:
		if i % 2 == 0:
			_pitch.draw_rect(Rect2(r.position + Vector2(0, r.size.y * i / 8.0), Vector2(r.size.x, r.size.y / 8.0)), Color(1, 1, 1, 0.025))
	_pitch.draw_rect(r, line, false, 2.0)
	_pitch.draw_line(Vector2(r.position.x, r.get_center().y), Vector2(r.end.x, r.get_center().y), line, 2.0)
	_pitch.draw_arc(r.get_center(), r.size.x * 0.13, 0, TAU, 40, line, 2.0)
	var bw := r.size.x * 0.6
	var bh := r.size.y * 0.16
	_pitch.draw_rect(Rect2(Vector2(r.get_center().x - bw * 0.5, r.end.y - bh), Vector2(bw, bh)), line, false, 2.0)
	_pitch.draw_rect(Rect2(Vector2(r.get_center().x - bw * 0.5, r.position.y), Vector2(bw, bh)), line, false, 2.0)


func _token_pos(slot: Vector2) -> Vector2:
	# Formation slot: x 0 (own goal) .. 1 (attack), y -1 .. 1 across. Pitch drawn attacking upwards.
	var s := _pitch.size
	var r := Rect2(Vector2(30, 24), s - Vector2(60, 48))
	var depth := clampf(slot.x / 0.6, 0.0, 1.0)   # defensive shape spans ~0..0.6 of the pitch
	return Vector2(r.get_center().x + slot.y * r.size.x * 0.42, r.end.y - (0.07 + depth * 0.8) * r.size.y)


func _refresh_lineup() -> void:
	if _pitch == null:
		return
	var tid := _team_id(_edit_side)
	var t: Dictionary = db.teams[tid]
	_edit_sel.set_options(["Home: " + str(db.team(_team_id(0))["name"]), "Away: " + str(db.team(_team_id(1))["name"])], _edit_side)
	_form_sel.select(Formation.IDS.find(str(t["formation"])))
	_tac_sel.select(TeamTactics.PRESETS.find(str(t["tactics"])))
	for c in _pitch.get_children():
		c.queue_free()
	var xi: Array = db.squad_part(tid, "starting")
	var f := Formation.create(str(t["formation"]))
	for i in xi.size():
		var r := db.player(str(xi[i]))
		var b := Button.new()
		b.custom_minimum_size = Vector2(150, 64)
		b.set_meta("slot", f.slots[i])
		var fitv := db.fit(r, f.role(i))
		b.text = "%d  %s\n%s  %d" % [r.shirt_number, r.display_name().get_slice(" ", r.display_name().get_slice_count(" ") - 1).left(12), f.role(i), fitv]
		b.add_theme_font_size_override("font_size", 17)
		b.add_theme_font_override("font", UITheme.display_font(600))
		var col := UITheme.ACCENT if str(xi[i]) == _picked else (UITheme.WARN if fitv < r.overall - 2 else Color.WHITE)
		var st := UITheme.box(Color(0.03, 0.05, 0.06, 0.85), 4, 2, col if str(xi[i]) == _picked else Color(1, 1, 1, 0.15))
		st.content_margin_left = 6
		st.content_margin_right = 6
		st.content_margin_top = 4
		st.content_margin_bottom = 4
		b.add_theme_stylebox_override("normal", st)
		b.add_theme_color_override("font_color", col)
		var pid := str(xi[i])
		b.pressed.connect(func() -> void:
			UITheme._click()
			_pick(pid))
		_pitch.add_child(b)
	_place_tokens()
	_pitch.queue_redraw()
	_bench.clear()
	_bench_ids.clear()
	for part in ["bench", "reserves"]:
		var hi := _bench.add_item("— %s —" % part.to_upper())
		_bench.set_item_selectable(hi, false)
		_bench.set_item_custom_fg_color(hi, UITheme.ACCENT)
		_bench_ids.append("")
		for id in db.squad_part(tid, part):
			var r2 := db.player(str(id))
			var i2 := _bench.add_item("%2d  %-18s %-6s %d" % [r2.shirt_number, r2.display_name().left(18), "/".join(r2.positions).left(6), r2.overall])
			if str(id) == _picked:
				_bench.set_item_custom_bg_color(i2, Color(UITheme.ACCENT, 0.25))
			_bench_ids.append(str(id))
	_bench.add_theme_font_override("font", UITheme.mono())
	_lineup_info.text = ("Selected: %s — now pick a player to swap with." % db.player(_picked).display_name()) if _picked != "" \
		else "Click a player on the pitch, then another player or a substitute, to swap them. Yellow = out of position.\nXI rating %d · changes apply to this match only." % db.team_rating(tid)


func _place_tokens() -> void:
	if _pitch == null:
		return
	for b in _pitch.get_children():
		if b is Button and b.has_meta("slot"):
			var p := _token_pos(b.get_meta("slot"))
			(b as Button).position = p - Vector2(75, 32)
	_pitch.queue_redraw()


func _pick(id: String) -> void:
	var tid := _team_id(_edit_side)
	if _picked == "":
		_picked = id
	elif _picked == id:
		_picked = ""
	else:
		var a := _picked
		_picked = ""
		if db.swap(tid, a, id):
			var xi: Array = db.squad_part(tid, "starting")
			if not db.player(str(xi[0])).is_keeper():
				db.swap(tid, a, id)   # the first slot must stay a goalkeeper
	_refresh_lineup()


# ================================================================== PREVIEW
func _build_preview(page: VBoxContainer) -> void:
	_preview_box = HBoxContainer.new()
	_preview_box.add_theme_constant_override("separation", 24)
	_preview_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_preview_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_child(_preview_box)


func _refresh_preview() -> void:
	for c in _preview_box.get_children():
		c.queue_free()
	var tds := []
	for s in 2:
		var td := _make_td(s)
		ClubLibrary.wear(td, "away" if (home_kit if s == 0 else away_kit) == 1 else "home")
		tds.append(td)
	ClubLibrary.resolve_clash(tds[0], tds[1])
	for s in 2:
		if s == 1:
			_preview_box.add_child(_preview_centre(tds))
		_preview_box.add_child(_star_card(s, tds[s]))


func _star_card(s: int, td: TeamData) -> Control:
	var tid := _team_id(s)
	var star := db.star_player(tid)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	v.custom_minimum_size = Vector2(440, 0)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(UITheme.caption("Star player", 16, UITheme.ACCENT))
	if GameSettings.player_models == 1 and star != null:
		var kit := "away" if td.wear_away else "home"
		v.add_child(PlayerRender.make(star, td, kit, Vector2(440, 560), 18.0 if s == 0 else -18.0))
	else:
		var k := td.kit("away" if td.wear_away else "home")
		k["number"] = star.shirt_number if star != null else 10
		var sw := KitSwatch.make(k, Vector2(300, 350))
		sw.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		v.add_child(sw)
	if star != null:
		var nm := UITheme.display(star.display_name().to_upper(), 36, UITheme.TEXT, 700)
		nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(nm)
		var info := UITheme.label("#%d · %s · Overall %d" % [star.shirt_number, star.primary_position(), star.overall], 18, UITheme.TEXT_DIM, 600)
		info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(info)
	return v


func _preview_centre(tds: Array) -> Control:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	v.custom_minimum_size = Vector2(780, 0)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	var crests := HBoxContainer.new()
	crests.alignment = BoxContainer.ALIGNMENT_CENTER
	crests.add_theme_constant_override("separation", 40)
	v.add_child(crests)
	for s in 2:
		var cv := VBoxContainer.new()
		cv.custom_minimum_size = Vector2(300, 0)
		var cr := TeamCrest.make(db.kits.get(_team_id(s), {}).get("crest", {}), 130)
		cr.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		cv.add_child(cr)
		var nm := UITheme.display(str(db.team(_team_id(s))["name"]).to_upper(), 34, UITheme.TEXT, 700)
		nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		nm.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		cv.add_child(nm)
		var t: Dictionary = db.team(_team_id(s))
		var meta := UITheme.label("%s · %s" % [t["formation"], t["tactics"]], 17, UITheme.TEXT_DIM, 600)
		meta.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cv.add_child(meta)
		var who: String = ["YOU", "CPU"][0 if (side == s) else 1]
		var tag := UITheme.caption(who, 16, UITheme.ACCENT if who == "YOU" else UITheme.TEXT_DIM)
		tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cv.add_child(tag)
		crests.add_child(cv)
		if s == 0:
			var vs := UITheme.display("VS", 72, UITheme.ACCENT, 800)
			vs.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			crests.add_child(vs)
	var la := db.team_lines(_team_id(0))
	var lb := db.team_lines(_team_id(1))
	var ca: Color = UITheme.team_tint((tds[0] as TeamData).primary_color)
	var cb: Color = UITheme.team_tint((tds[1] as TeamData).primary_color)
	for pair in [["Overall", "ovr"], ["Attack", "att"], ["Midfield", "mid"], ["Defence", "def"], ["Goalkeeper", "gk"]]:
		v.add_child(UITheme.compare_row(pair[0], str(la[pair[1]]), str(lb[pair[1]]), float(la[pair[1]]) - 40.0, float(lb[pair[1]]) - 40.0, ca, cb, 780))
	var st: UISelector = _cond["stadium"]
	var stadium_name := "%s (home ground)" % str(db.stadiums.get(str(db.team(_team_id(0)).get("stadium", "")), {}).get("name", "Home ground")) if st.index == 0 else str(st.options[st.index])
	var cond := UITheme.label("%s  ·  %s  ·  %s  ·  %s  ·  %s" % [stadium_name, (_cond["time"] as UISelector).options[(_cond["time"] as UISelector).index],
		(_cond["weather"] as UISelector).options[(_cond["weather"] as UISelector).index], (_cond["difficulty"] as UISelector).options[(_cond["difficulty"] as UISelector).index],
		(_cond["length"] as UISelector).options[(_cond["length"] as UISelector).index] if _cond.has("length") else "Penalties only"], 18, UITheme.TEXT, 600)
	cond.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cond.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(cond)
	return v


# ================================================================== start
func _kick_off() -> void:
	var stv: int = (_cond["stadium"] as UISelector).index
	if _cond.has("length"):
		GameSettings.match_length = (_cond["length"] as UISelector).index
	GameSettings.difficulty = (_cond["difficulty"] as UISelector).index
	GameSettings.time_of_day = (_cond["time"] as UISelector).index
	GameSettings.weather = (_cond["weather"] as UISelector).index
	GameSettings.show_intro = (_cond["intro"] as UISelector).index == 0
	if stv > 0:
		GameSettings.stadium = stv - 1
	if not DebugCapture.bot:
		GameSettings.save_settings()
	var cfg := {
		"home": home_i,
		"away": away_i,
		"format": "5v5" if _cond.has("format") and (_cond["format"] as UISelector).index == 1 else "11v11",
		"formation": "club",
		"away_formation": "club",
		"tactics": "club",
		"away_tactics": "club",
		"half_seconds": float(str(DebugCapture.args["half-seconds"])) if DebugCapture.bot and DebugCapture.args.has("half-seconds") else GameSettings.half_real_seconds(),
		"human_team": [0, 1, -1][side],
		"home_kit": "away" if home_kit == 1 else "home",
		"away_kit": "away" if away_kit == 1 else "home",
		"stadium": "home" if stv == 0 else StadiumStyle.IDS[stv - 1],
		"time": Atmosphere.TIMES[GameSettings.time_of_day],
		"weather": Atmosphere.WEATHERS[GameSettings.weather],
		"tournament_fixture": fixture if tournament != null else -1,
		"mode": mode,
		"knockout": knockout,
		"caption": caption,
		"career": false,
	}
	if not fixed.is_empty():
		cfg["home_id"] = fixed[0]
		cfg["away_id"] = fixed[1]
	else:
		SceneRouter.match_config.erase("home_id")
		SceneRouter.match_config.erase("away_id")
	SceneRouter.match_config.erase("fitness")
	for k in extra_cfg:
		cfg[k] = extra_cfg[k]
	if bool(cfg.get("career", false)):
		cfg["human_team"] = [0, 1, -1][side] if side < 2 else int(extra_cfg.get("human_team", 0))
	SceneRouter.match_db = db
	SceneRouter.loading = {"title": "%s  v  %s" % [db.team(_team_id(0))["name"], db.team(_team_id(1))["name"]],
		"crests": [db.kits.get(_team_id(0), {}).get("crest", {}), db.kits.get(_team_id(1), {}).get("crest", {})],
		"caption": caption if caption != "" else ("Penalty shoot-out" if mode == "shootout" else "Exhibition match")}
	SceneRouter.goto_match(cfg)
