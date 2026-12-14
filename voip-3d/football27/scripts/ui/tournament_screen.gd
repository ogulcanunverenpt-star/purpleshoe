class_name TournamentScreen
extends Control
## Tournament hub. Without a tournament: choose competition, team and format
## (league, home-and-away league, groups + knock-out, knock-out cup) or load a
## save. With one: tabs for the table / group tables, the knock-out bracket,
## fixtures & results and player statistics (golden boot, assists); the
## user's next match (PLAY → pre-match flow with the teams fixed, or
## SIMULATE); SAVE / LOAD slots; the trophy ceremony at the end. Progress is
## autosaved after every match (never in automated runs).

signal closed
signal play_fixture(index: int)

const FORMAT_CHOICES := [["league", false, "League", "Everyone plays everyone once"],
	["league", true, "League · home and away", "Everyone plays everyone twice"],
	["groups", false, "Groups + knock-out", "Round-robin groups, top two into a knock-out bracket"],
	["knockout", false, "Knock-out cup", "Single matches, penalties after a draw, byes for the top seeds"]]
const TABS := ["TABLE", "BRACKET", "FIXTURES", "STATS"]

var db: FootballDB
var bot := false               # automated runs never write save files
var _body: VBoxContainer
var _comp_ids: Array = []
var _comp_sel: UISelector
var _team_sel: UISelector
var _fmt_sel: UISelector
var _team_ids: Array = []
var _first: Control
var _tab := 0
var _overlay: Control = null
var _msg := ""


func _ready() -> void:
	theme = UITheme.get_theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	db = FootballDB.shared()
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
	_body = VBoxContainer.new()
	_body.add_theme_constant_override("separation", 18)
	m.add_child(_body)
	if not bot:
		SaveStore.import_legacy_tournament()
	if SceneRouter.tournament == null and not bot:
		SceneRouter.tournament = Tournament.load_slot(0)
	# Visual-inspection hook (bot runs only, never saved):
	# --tournament-demo=ROUNDS [--tournament-format=league|groups|knockout] [--tournament-tab=N]
	if bot and DebugCapture.args.has("tournament-demo") and SceneRouter.tournament == null:
		var fmt := str(DebugCapture.args.get("tournament-format", "league"))
		var comp := "ccc" if fmt != "league" else "abn_pd"
		var user := str(db.competitions[comp]["teams"][0])
		var t := Tournament.create(db, comp, user, false, 27, fmt)
		for i in int(str(DebugCapture.args["tournament-demo"])):
			if t.is_finished():
				break
			var u := t.next_user_fixture()
			if u >= 0 and int(t.fixtures[u]["round"]) == t.current_round():
				t.sim_fixture(db, u, "demo")
			t.sim_other_fixtures(db, t.current_round())
		SceneRouter.tournament = t
		_tab = clampi(int(str(DebugCapture.args.get("tournament-tab", "0"))), 0, TABS.size() - 1)
	_rebuild()
	if _t() != null and _t().is_finished() and not _t().ceremony_done:
		_ceremony.call_deferred()


func focus_first() -> void:
	if _overlay != null and _overlay.has_method("focus_first"):
		_overlay.call("focus_first")
	elif _first != null:
		_first.grab_focus()


func back() -> void:
	if _overlay != null:
		_close_overlay()
		return
	closed.emit()


func _t() -> Tournament:
	return SceneRouter.tournament


func _autosave() -> void:
	if not bot and _t() != null:
		var err := _t().save_slot(0)
		if err != OK:
			_msg = "Autosave failed: %s" % error_string(err)


func _rebuild() -> void:
	for c in _body.get_children():
		c.queue_free()
	_first = null
	if _t() == null:
		_build_setup()
	else:
		_build_hub()
	focus_first()
	UITheme.reveal(_body, Vector2(0, 20), 0.25)


# ------------------------------------------------------------------ setup
func _build_setup() -> void:
	_body.add_child(UITheme.screen_title("Tournament", "New competition"))
	_comp_ids.clear()
	var names := []
	var subs := []
	for cid in db.competitions:
		var c: Dictionary = db.competitions[cid]
		if (c.get("teams", []) as Array).size() < 2:
			continue
		_comp_ids.append(cid)
		names.append(str(c.get("name", cid)))
		subs.append("%d teams · %s · %s" % [(c["teams"] as Array).size(), str(c.get("type", "league")).replace("_", " ").capitalize(), str(c.get("season", ""))])
	var grid := VBoxContainer.new()
	grid.add_theme_constant_override("separation", 14)
	grid.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body.add_child(grid)
	grid.add_child(UITheme.caption("Competition", 17))
	_comp_sel = UISelector.make(names, 0, 760, subs)
	grid.add_child(_comp_sel)
	grid.add_child(UITheme.caption("Your team", 17))
	_team_sel = UISelector.make(["-"], 0, 760, ["-"])
	grid.add_child(_team_sel)
	grid.add_child(UITheme.caption("Format", 17))
	var fn := []
	var fs := []
	for f in FORMAT_CHOICES:
		fn.append(f[2])
		fs.append(f[3])
	_fmt_sel = UISelector.make(fn, 0, 760, fs)
	grid.add_child(_fmt_sel)
	var note := UITheme.label("Your matches are played in the match engine (or simulated); every other fixture uses a rating-based result model with scorers drawn from the line-ups. Knock-out ties level after 90 minutes go to penalties (no extra time). Progress is autosaved after every match.", 18, UITheme.TEXT_DIM)
	note.custom_minimum_size = Vector2(760, 0)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	grid.add_child(note)
	_fill_teams()
	_fmt_sel.select(_default_format(0))
	_comp_sel.changed.connect(func(i: int) -> void:
		_fill_teams()
		_fmt_sel.select(_default_format(i)))
	_first = _comp_sel
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 20)
	_body.add_child(foot)
	foot.add_child(UITheme.button("BACK", back, 200))
	foot.add_child(UITheme.button("LOAD SAVED", _open_slots.bind(false), 260))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(sp)
	foot.add_child(UITheme.button("START TOURNAMENT", _start, 380, true))


func _default_format(i: int) -> int:
	return 0 if str(db.competitions[str(_comp_ids[i])].get("type", "")) == "league" else 2


func _fill_teams() -> void:
	var c: Dictionary = db.competitions[_comp_ids[_comp_sel.index]]
	_team_ids = (c.get("teams", []) as Array).filter(func(x: Variant) -> bool: return db.teams.has(str(x)))
	var names := []
	var subs := []
	for id in _team_ids:
		names.append(str(db.team(str(id))["name"]))
		subs.append("Rated %d" % db.team_rating(str(id)))
	_team_sel.subs = subs
	_team_sel.set_options(names, 0)


func _start() -> void:
	var seed := int(Time.get_unix_time_from_system()) % 100000 if not bot else 27
	var f: Array = FORMAT_CHOICES[_fmt_sel.index]
	SceneRouter.tournament = Tournament.create(db, str(_comp_ids[_comp_sel.index]), str(_team_ids[_team_sel.index]), bool(f[1]), seed, str(f[0]))
	_tab = 0
	_msg = ""
	_autosave()
	_rebuild()


# ------------------------------------------------------------------ hub
func _build_hub() -> void:
	var t := _t()
	var head := HBoxContainer.new()
	_body.add_child(head)
	var fmt_name: String = {"league": "League", "groups": "Groups + knock-out", "knockout": "Knock-out cup"}.get(t.format, "")
	var title := UITheme.screen_title(t.name, "Tournament · %s · %s · You: %s" % [fmt_name, t.season, db.team(t.user_team).get("name", "")])
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	var status := UITheme.display(t.stage_text(), 38, UITheme.ACCENT, 700)
	status.size_flags_vertical = Control.SIZE_SHRINK_END
	head.add_child(status)
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 6)
	_body.add_child(tabs)
	for i in TABS.size():
		if i == 1 and t.format == "league":
			continue
		var b := Button.new()
		b.text = TABS[i] if not (i == 0 and t.format == "groups") else "GROUPS"
		b.custom_minimum_size = Vector2(200, 46)
		b.add_theme_stylebox_override("normal", UITheme.skew_box(UITheme.ACCENT if i == _tab else Color(1, 1, 1, 0.05), 0.2))
		b.add_theme_color_override("font_color", UITheme.BG if i == _tab else UITheme.TEXT)
		var idx := i
		b.pressed.connect(func() -> void:
			UITheme._click()
			_tab = idx
			_rebuild())
		tabs.add_child(b)
	if _msg != "":
		tabs.add_child(UITheme.label("   " + _msg, 17, UITheme.ACCENT2))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 40)
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body.add_child(row)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(980, 0)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	row.add_child(scroll)
	var left := VBoxContainer.new()
	left.add_theme_constant_override("separation", 12)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(left)
	match _tab:
		0:
			if t.format == "knockout":
				left.add_child(_bracket_panel(t))
			elif t.format == "groups":
				for g in t.groups.size():
					left.add_child(UITheme.caption("Group %s · top %d go through" % [char(65 + g), t.advance], 16, UITheme.ACCENT))
					left.add_child(_table_panel(t, g))
			else:
				left.add_child(_table_panel(t, -1))
		1:
			left.add_child(_bracket_panel(t))
		2:
			var cr := t.current_round()
			for rnd in range(maxi(1, cr - 1), mini(t.rounds(), cr + 1) + 1):
				left.add_child(_round_panel(t, rnd))
		3:
			left.add_child(_stats_panel(t))
	var right := VBoxContainer.new()
	right.add_theme_constant_override("separation", 16)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(right)
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 16)
	_body.add_child(foot)
	foot.add_child(UITheme.button("BACK", back, 180))
	foot.add_child(UITheme.button("SAVE / LOAD", _open_slots.bind(true), 240))
	foot.add_child(UITheme.button("ABANDON", _abandon, 200))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(sp)
	if t.is_finished():
		right.add_child(_champion_card(t))
		foot.add_child(UITheme.button("TROPHY CEREMONY", _ceremony, 320))
		var nb := UITheme.button("NEW TOURNAMENT", _abandon, 340, true)
		foot.add_child(nb)
		_first = nb
		return
	var fi := t.next_user_fixture()
	if fi >= 0:
		right.add_child(_next_match_card(t, fi))
		foot.add_child(UITheme.button("SIMULATE", func() -> void: _simulate(fi), 220))
		var play := UITheme.button("PLAY MATCH", func() -> void: play_fixture.emit(fi), 300, true)
		foot.add_child(play)
		_first = play
		_bot_play_next(func() -> void: play_fixture.emit(fi))
	else:
		if t.user_has_bye():
			var bye := UITheme.label("Your team has a bye this round and goes straight into the next one. Simulate the round to continue.", 19, UITheme.TEXT_DIM)
			bye.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			right.add_child(bye)
		elif not t.user_alive():
			var out := UITheme.label("Your team is out: %s. Simulate the remaining rounds to see who lifts the trophy." % t.finish_text(db, t.user_team), 19, UITheme.TEXT_DIM)
			out.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			right.add_child(out)
		var adv := UITheme.button("SIMULATE ROUND", _sim_round, 340, true)
		foot.add_child(adv)
		_first = adv
	if _tab != 2:
		right.add_child(_round_panel(t, t.current_round()))
		if t.current_round() > 1:
			right.add_child(_round_panel(t, t.current_round() - 1))


func _sim_round() -> void:
	var t := _t()
	t.sim_other_fixtures(db, t.current_round())
	_autosave()
	_rebuild()
	if t.is_finished():
		_ceremony()


func _table_panel(t: Tournament, group: int) -> Control:
	var p := PanelContainer.new()
	p.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	p.add_child(v)
	v.add_child(_table_row(["#", "TEAM", "P", "W", "D", "L", "GD", "PTS"], true, false, Color.TRANSPARENT, false))
	var rows := t.table(db, group)
	for i in rows.size():
		var r: Dictionary = rows[i]
		var tid := str(r["team"])
		var col := Color.from_string(str(db.kits.get(tid, {}).get("home", {}).get("primary", "#ffffff")), Color.WHITE)
		var through := group >= 0 and i < t.advance
		v.add_child(_table_row([str(i + 1), str(db.team(tid).get("name", tid)), str(r["p"]), str(r["w"]), str(r["d"]), str(r["l"]),
			("%+d" % r["gd"]) if r["gd"] != 0 else "0", str(r["pts"])], false, tid == t.user_team, col, through))
	return p


func _table_row(cells: Array, header: bool, mine: bool, chip: Color, through: bool) -> Control:
	var bg := PanelContainer.new()
	var st := UITheme.box(Color(UITheme.ACCENT, 0.16) if mine else (Color(1, 1, 1, 0.03) if not header else Color.TRANSPARENT), 3,
		2 if through else 0, Color(UITheme.ACCENT2, 0.7))
	st.content_margin_left = 12
	st.content_margin_right = 12
	st.content_margin_top = 5
	st.content_margin_bottom = 5
	bg.add_theme_stylebox_override("panel", st)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	bg.add_child(h)
	var widths := [40, 0, 54, 54, 54, 54, 70, 70]
	for i in cells.size():
		if i == 1 and not header:
			h.add_child(UITheme.color_chip(UITheme.team_tint(chip), 5, 26))
		var l := UITheme.caption(str(cells[i]), 15) if header else UITheme.display(str(cells[i]), 24, UITheme.ACCENT if (mine and i == 1) else UITheme.TEXT, 700 if i in [1, 7] else 500)
		if widths[i] == 0:
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			l.clip_text = true
		else:
			l.custom_minimum_size = Vector2(widths[i], 0)
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		h.add_child(l)
	return bg


## Knock-out rounds side by side, ties as score cards (penalties shown).
func _bracket_panel(t: Tournament) -> Control:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 18)
	var by_round := {}
	for f in t.fixtures:
		if f["stage"] == "ko":
			if not by_round.has(int(f["round"])):
				by_round[int(f["round"])] = []
			by_round[int(f["round"])].append(f)
	if by_round.is_empty():
		var l := UITheme.label("The knock-out bracket is drawn when the group stage ends (group winners meet runners-up from another group).", 20, UITheme.TEXT_DIM)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size = Vector2(900, 0)
		h.add_child(l)
		return h
	var ks := by_round.keys()
	ks.sort()
	for rnd in ks:
		var col := VBoxContainer.new()
		col.alignment = BoxContainer.ALIGNMENT_CENTER
		col.add_theme_constant_override("separation", 14)
		col.custom_minimum_size = Vector2(290, 0)
		col.add_child(UITheme.caption(t.round_label(int(rnd)), 16, UITheme.ACCENT))
		for f: Dictionary in by_round[rnd]:
			col.add_child(_tie_card(t, f))
		var bk := "byes_%d" % int(rnd)
		if t.has_meta(bk):
			var byes: Array = t.get_meta(bk)
			if not byes.is_empty():
				var bl := UITheme.caption("Bye: " + ", ".join(byes.map(func(id: Variant) -> String: return str(db.team(str(id)).get("short_name", id)))), 14)
				bl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				col.add_child(bl)
		h.add_child(col)
	return h


func _tie_card(t: Tournament, f: Dictionary) -> Control:
	var p := PanelContainer.new()
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	p.add_child(v)
	var w := t.winner_of(f) if f["played"] else ""
	for side in 2:
		var tid := str(f["home"] if side == 0 else f["away"])
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 8)
		h.add_child(UITheme.color_chip(UITheme.team_tint(Color.from_string(str(db.kits.get(tid, {}).get("home", {}).get("primary", "#ffffff")), Color.WHITE)), 5, 22))
		var nm := UITheme.display(str(db.team(tid).get("short_name", tid)), 22,
			UITheme.ACCENT if tid == t.user_team else (UITheme.TEXT if w == "" or w == tid else UITheme.TEXT_DIM), 700 if w == tid else 500)
		nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(nm)
		var sc := ""
		if f["played"]:
			sc = str(f["hg"] if side == 0 else f["ag"])
			var pens: Array = f.get("pens", [])
			if pens.size() == 2:
				sc += " (%d)" % int(pens[side])
		h.add_child(UITheme.display(sc, 22, UITheme.TEXT, 700))
		v.add_child(h)
	return p


func _stats_panel(t: Tournament) -> Control:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 30)
	for key in ["goals", "assists"]:
		var p := PanelContainer.new()
		p.custom_minimum_size = Vector2(460, 0)
		p.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 4)
		p.add_child(v)
		v.add_child(UITheme.caption("Golden boot · top scorers" if key == "goals" else "Top assists", 16, UITheme.ACCENT))
		var rows := t.player_stats(db, key)
		if rows.is_empty():
			v.add_child(UITheme.label("None yet.", 18, UITheme.TEXT_DIM))
		for i in mini(10, rows.size()):
			var r: Dictionary = rows[i]
			var line := HBoxContainer.new()
			line.add_theme_constant_override("separation", 10)
			var pos := UITheme.display(str(i + 1), 20, UITheme.TEXT_DIM, 600)
			pos.custom_minimum_size = Vector2(30, 0)
			line.add_child(pos)
			var nm := UITheme.display(str(r["name"]), 20, UITheme.ACCENT if str(r["team"]) == t.user_team else UITheme.TEXT, 600)
			nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			nm.clip_text = true
			line.add_child(nm)
			line.add_child(UITheme.caption(str(db.team(str(r["team"])).get("short_name", "")), 14))
			var n := UITheme.display(str(r[key]), 22, UITheme.TEXT, 800)
			n.custom_minimum_size = Vector2(40, 0)
			n.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			line.add_child(n)
			v.add_child(line)
		h.add_child(p)
	return h


func _next_match_card(t: Tournament, fi: int) -> Control:
	var f: Dictionary = t.fixtures[fi]
	var p := PanelContainer.new()
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	p.add_child(v)
	v.add_child(UITheme.caption("Your next match · %s%s" % [t.round_label(int(f["round"])), "  ·  a draw goes to penalties" if f["stage"] == "ko" else ""], 17, UITheme.ACCENT))
	var h := HBoxContainer.new()
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	h.add_theme_constant_override("separation", 24)
	v.add_child(h)
	for s in 2:
		var tid := str(f["home"] if s == 0 else f["away"])
		var cv := VBoxContainer.new()
		cv.custom_minimum_size = Vector2(250, 0)
		var cr := TeamCrest.make(db.kits.get(tid, {}).get("crest", {}), 96)
		cr.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		cv.add_child(cr)
		var nm := UITheme.display(str(db.team(tid)["name"]).to_upper(), 26, UITheme.ACCENT if tid == t.user_team else UITheme.TEXT, 700)
		nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		nm.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		cv.add_child(nm)
		var rt := UITheme.caption("%s · Rated %d" % ["Home" if s == 0 else "Away", db.team_rating(tid)], 15)
		rt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cv.add_child(rt)
		h.add_child(cv)
		if s == 0:
			var vs := UITheme.display("VS", 52, UITheme.ACCENT, 800)
			vs.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			h.add_child(vs)
	return p


func _round_panel(t: Tournament, rnd: int) -> Control:
	var p := PanelContainer.new()
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	p.add_child(v)
	v.add_child(UITheme.caption(t.round_label(rnd) + (" · results" if rnd < t.current_round() else " · fixtures"), 16, UITheme.ACCENT))
	for f in t.fixtures:
		if int(f["round"]) != rnd:
			continue
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 12)
		var hn := UITheme.display(str(db.team(str(f["home"]))["name"]), 21, UITheme.ACCENT if f["home"] == t.user_team else UITheme.TEXT, 600)
		hn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hn.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		hn.clip_text = true
		h.add_child(hn)
		var txt := ("%d - %d" % [f["hg"], f["ag"]]) if f["played"] else "v"
		var pens: Array = f.get("pens", [])
		if f["played"] and pens.size() == 2:
			txt += "  p%d-%d" % [int(pens[0]), int(pens[1])]
		var sc := UITheme.display(txt, 22, UITheme.TEXT if f["played"] else UITheme.TEXT_DIM, 800)
		sc.custom_minimum_size = Vector2(150, 0)
		sc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		h.add_child(sc)
		var an := UITheme.display(str(db.team(str(f["away"]))["name"]), 21, UITheme.ACCENT if f["away"] == t.user_team else UITheme.TEXT, 600)
		an.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		an.clip_text = true
		h.add_child(an)
		var tag := UITheme.caption("SIM" if f["played"] and f["sim"] else ("PLAYED" if f["played"] else ""), 13)
		tag.custom_minimum_size = Vector2(64, 0)
		h.add_child(tag)
		v.add_child(h)
	return p


func _champion_card(t: Tournament) -> Control:
	var champ := t.champion(db)
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UITheme.box(Color(UITheme.ACCENT, 0.12), 6, 2, UITheme.ACCENT))
	var v := VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 8)
	p.add_child(v)
	var cap := UITheme.caption("Champions", 18, UITheme.ACCENT)
	cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(cap)
	var cr := TeamCrest.make(db.kits.get(champ, {}).get("crest", {}), 130)
	cr.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	v.add_child(cr)
	var nm := UITheme.display(str(db.team(champ).get("name", champ)).to_upper(), 44, UITheme.TEXT, 800)
	nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(nm)
	var mine := champ == t.user_team
	var l := UITheme.label("You won the title!" if mine else "Your team: %s." % t.finish_text(db, t.user_team), 22, UITheme.ACCENT if mine else UITheme.TEXT_DIM, 700)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(l)
	var boot := t.golden_boot(db)
	if not boot.is_empty():
		var bl := UITheme.label("Golden boot: %s (%s) · %d goals" % [boot["name"], db.team(str(boot["team"])).get("short_name", ""), int(boot["goals"])], 19, UITheme.TEXT, 600)
		bl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(bl)
	return p


func _simulate(fi: int) -> void:
	var t := _t()
	var f: Dictionary = t.fixtures[fi]
	t.sim_fixture(db, fi, "user")
	t.sim_other_fixtures(db, int(f["round"]))
	_autosave()
	_rebuild()
	if t.is_finished():
		_ceremony()


func _abandon() -> void:
	SceneRouter.tournament = null
	if not bot:
		SaveStore.remove(SaveStore.slot_name("tournament", 0))
	_msg = ""
	_rebuild()


# ------------------------------------------------------------------ overlays
func _open(o: Control) -> void:
	if _overlay != null:
		_overlay.queue_free()
	_overlay = o
	add_child(o)
	if o.has_method("focus_first"):
		o.call_deferred("focus_first")


func _close_overlay() -> void:
	if _overlay != null:
		_overlay.queue_free()
		_overlay = null
	focus_first()


func _ceremony() -> void:
	var t := _t()
	if t == null or not t.is_finished():
		return
	var champ := t.champion(db)
	var ts := TrophyScreen.new()
	ts.competition = "%s · %s" % [t.name, t.season]
	ts.champion_name = str(db.team(champ).get("name", champ))
	ts.champion_crest = db.kits.get(champ, {}).get("crest", {})
	var k: Dictionary = db.kits.get(champ, {}).get("home", {})
	ts.colors = [Color.from_string(str(k.get("primary", "#c8ff2e")), UITheme.ACCENT), Color.from_string(str(k.get("secondary", "#ffffff")), Color.WHITE)]
	ts.user_won = champ == t.user_team
	var boot := t.golden_boot(db)
	if not boot.is_empty():
		ts.lines.append("Golden boot: %s (%s) — %d goals" % [boot["name"], db.team(str(boot["team"])).get("name", ""), int(boot["goals"])])
	ts.lines.append("Your team, %s: %s" % [db.team(t.user_team).get("name", ""), t.finish_text(db, t.user_team)])
	ts.closed.connect(func() -> void:
		t.ceremony_done = true
		_autosave()
		_close_overlay())
	_open(ts)
	DebugCapture.log_event("trophy ceremony: %s" % ts.champion_name)


func _open_slots(allow_save: bool) -> void:
	var sp := SaveSlotsPanel.new()
	sp.kind = "tournament"
	sp.title = "Tournament saves"
	sp.allow_save = allow_save and _t() != null
	sp.closed.connect(_close_overlay)
	sp.load_requested.connect(func(n: int) -> void:
		var t := Tournament.load_slot(n)
		if t == null:
			sp.set_status("That save could not be loaded.")
			return
		SceneRouter.tournament = t
		_msg = "Loaded %s." % ("the autosave" if n == 0 else "slot %d" % n)
		_close_overlay()
		_rebuild())
	sp.save_requested.connect(func(n: int) -> void:
		if bot:
			sp.set_status("Automated run: not saved.")
			return
		var err := _t().save_slot(n)
		sp.set_status("Saved to slot %d." % n if err == OK else "Save failed: %s" % error_string(err)))
	_open(sp)

## Bot flow hook (--play-next=N): press PLAY MATCH N times in total.
func _bot_play_next(play: Callable) -> void:
	if not DebugCapture.bot or not DebugCapture.args.has("play-next"):
		return
	var left := int(str(DebugCapture.args["play-next"]))
	if left <= 0:
		return
	DebugCapture.args["play-next"] = str(left - 1)
	DebugCapture.log_event("flow: PLAY MATCH (%d left)" % (left - 1))
	get_tree().create_timer(1.2).timeout.connect(play)
