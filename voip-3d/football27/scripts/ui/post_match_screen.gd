class_name PostMatchScreen
extends Control
## Half-time / full-time report: final score with scorers, then tabs —
## SUMMARY (man of the match, headline numbers), STATS (team comparison incl.
## xG), PLAYER RATINGS (both squads), KEY MOMENTS (timeline). The HIGHLIGHTS
## action (set by MatchSession) replays the recorded clips in the stadium.

var title := "FULL-TIME"
var final := true
var teams: Array = []          # TeamData
var rules: MatchRules
var stats: MatchStats
var caption_text := ""
## [[label, callable, primary?], ...]
var actions: Array = []
## Shoot-out result line under the score ("Merrow win 4–3 on penalties").
var pens_text := ""

var _tab := 0
var _tab_buttons: Array[Button] = []
var _content: Control
var _first_action: Button


func _ready() -> void:
	theme = UITheme.get_theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var bg := ColorRect.new()
	bg.color = Color(UITheme.BG, 0.9)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var m := MarginContainer.new()
	m.set_anchors_preset(Control.PRESET_FULL_RECT)
	for s in ["left", "right"]:
		m.add_theme_constant_override("margin_" + s, 96)
	m.add_theme_constant_override("margin_top", 44)
	m.add_theme_constant_override("margin_bottom", 36)
	add_child(m)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 18)
	m.add_child(v)
	v.add_child(_header())
	var tabs := HBoxContainer.new()
	tabs.alignment = BoxContainer.ALIGNMENT_CENTER
	tabs.add_theme_constant_override("separation", 6)
	v.add_child(tabs)
	var names := ["SUMMARY", "STATS", "PLAYER RATINGS", "KEY MOMENTS"]
	for i in names.size():
		var b := Button.new()
		b.text = names[i]
		b.custom_minimum_size = Vector2(250, 48)
		var idx := i
		b.pressed.connect(func() -> void:
			UITheme._click()
			_show(idx))
		tabs.add_child(b)
		_tab_buttons.append(b)
	_content = MarginContainer.new()
	_content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(_content)
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 16)
	v.add_child(foot)
	var hints := UITheme.hint_bar([["Q / E", "Tabs"], ["ENTER", "Select"]])
	hints.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(hints)
	for a in actions:
		var b := UITheme.button(str(a[0]), a[1], 300, a.size() > 2 and a[2])
		foot.add_child(b)
		if _first_action == null:
			_first_action = b
	_show(clampi(int(str(DebugCapture.args.get("postmatch-tab", "0"))), 0, 3))
	if _first_action != null:
		_first_action.grab_focus()
	UITheme.reveal(v, Vector2(0, 24), 0.3)


func _unhandled_input(e: InputEvent) -> void:
	if not visible:
		return
	if e is InputEventKey and e.pressed and not e.echo:
		var k := (e as InputEventKey).physical_keycode
		if k == KEY_Q or k == KEY_E:
			_show(posmod(_tab + (1 if k == KEY_E else -1), 4))
			get_viewport().set_input_as_handled()
	elif e is InputEventJoypadButton and e.pressed:
		var jb := (e as InputEventJoypadButton).button_index
		if jb == JOY_BUTTON_LEFT_SHOULDER or jb == JOY_BUTTON_RIGHT_SHOULDER:
			_show(posmod(_tab + (1 if jb == JOY_BUTTON_RIGHT_SHOULDER else -1), 4))
			get_viewport().set_input_as_handled()


func _tc(t: int) -> Color:
	return UITheme.team_tint((teams[t] as TeamData).primary_color)


func _header() -> Control:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	var cap := UITheme.caption(caption_text if caption_text != "" else "Match report", 17, UITheme.ACCENT)
	cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(cap)
	var t := UITheme.display(title, 44, UITheme.TEXT_DIM, 700)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 28)
	v.add_child(row)
	for s in 2:
		var td: TeamData = teams[s]
		var side := VBoxContainer.new()
		side.custom_minimum_size = Vector2(560, 0)
		side.add_theme_constant_override("separation", 2)
		var nm_row := HBoxContainer.new()
		nm_row.add_theme_constant_override("separation", 18)
		nm_row.alignment = BoxContainer.ALIGNMENT_END if s == 0 else BoxContainer.ALIGNMENT_BEGIN
		var crest := TeamCrest.make(td.crest, 96)
		var nm := UITheme.display(td.team_name.to_upper(), 44, UITheme.TEXT, 700)
		nm.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		if s == 0:
			nm_row.add_child(nm)
			nm_row.add_child(crest)
		else:
			nm_row.add_child(crest)
			nm_row.add_child(nm)
		side.add_child(nm_row)
		var scorers := UITheme.label(_scorers(s), 18, UITheme.TEXT_DIM, 600)
		scorers.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT if s == 0 else HORIZONTAL_ALIGNMENT_LEFT
		scorers.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		side.add_child(scorers)
		row.add_child(side)
		if s == 0:
			var sc := PanelContainer.new()
			sc.add_theme_stylebox_override("panel", UITheme.skew_box(UITheme.ACCENT, 0.15))
			sc.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
			var sl := UITheme.display("%d - %d" % [rules.score[0], rules.score[1]], 96, UITheme.BG, 800)
			sl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			sl.custom_minimum_size = Vector2(240, 0)
			sc.add_child(sl)
			row.add_child(sc)
	if pens_text != "":
		var pl := UITheme.display(pens_text.to_upper(), 30, UITheme.ACCENT, 700)
		pl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(pl)
	return v


func _scorers(team: int) -> String:
	var by := {}
	var order := []
	for g in stats.goals:
		if int(g["team"]) != team:
			continue
		var key := str(g["name"]) + (" (OG)" if g["own_goal"] else "")
		if not by.has(key):
			by[key] = []
			order.append(key)
		by[key].append("%d'" % g["minute"])
	var parts := PackedStringArray()
	for k in order:
		parts.append("%s %s" % [k, ", ".join(PackedStringArray(by[k]))])
	return "   ".join(parts)


func _show(i: int) -> void:
	_tab = i
	for k in _tab_buttons.size():
		var on := k == i
		_tab_buttons[k].add_theme_stylebox_override("normal", UITheme.skew_box(UITheme.ACCENT if on else Color(1, 1, 1, 0.05), 0.2))
		_tab_buttons[k].add_theme_color_override("font_color", UITheme.BG if on else UITheme.TEXT)
	for c in _content.get_children():
		c.queue_free()
	var page: Control
	match i:
		0: page = _summary()
		1: page = _stats_page()
		2: page = _ratings_page()
		_: page = _moments_page()
	_content.add_child(page)
	UITheme.reveal(page, Vector2(30, 0), 0.2)


func _rows() -> Array:
	var s0: Dictionary = rules.stats[0]
	var s1: Dictionary = rules.stats[1]
	return [
		["Possession", "%d%%" % rules.possession_percent(0), "%d%%" % rules.possession_percent(1), float(rules.possession_percent(0)), float(rules.possession_percent(1))],
		["Shots", str(s0["shots"]), str(s1["shots"]), float(s0["shots"]), float(s1["shots"])],
		["Shots on target", str(s0["on_target"]), str(s1["on_target"]), float(s0["on_target"]), float(s1["on_target"])],
		["Expected goals (xG)", "%.2f" % stats.xg[0], "%.2f" % stats.xg[1], stats.xg[0], stats.xg[1]],
		["Passes", str(s0["passes"]), str(s1["passes"]), float(s0["passes"]), float(s1["passes"])],
		["Pass accuracy", "%d%%" % stats.pass_accuracy(0), "%d%%" % stats.pass_accuracy(1), float(stats.pass_accuracy(0)), float(stats.pass_accuracy(1))],
		["Tackles won", str(s0["tackles_won"]), str(s1["tackles_won"]), float(s0["tackles_won"]), float(s1["tackles_won"])],
		["Fouls", str(s0["fouls"]), str(s1["fouls"]), float(s0["fouls"]), float(s1["fouls"])],
		["Yellow cards", str(s0["yellow"]), str(s1["yellow"]), float(s0["yellow"]), float(s1["yellow"])],
		["Red cards", str(s0["red"]), str(s1["red"]), float(s0["red"]), float(s1["red"])],
		["Corners", str(s0["corners"]), str(s1["corners"]), float(s0["corners"]), float(s1["corners"])],
		["Offsides", str(s0["offsides"]), str(s1["offsides"]), float(s0["offsides"]), float(s1["offsides"])],
	]


func _summary() -> Control:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 48)
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	var motm := stats.man_of_the_match()
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(560, 0)
	card.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	h.add_child(card)
	var cv := VBoxContainer.new()
	cv.add_theme_constant_override("separation", 6)
	card.add_child(cv)
	cv.add_child(UITheme.caption("Man of the match" if final else "Top performer so far", 18, UITheme.ACCENT))
	if motm.is_empty():
		cv.add_child(UITheme.label("Not enough minutes played to rate players.", 20, UITheme.TEXT_DIM))
	else:
		var top := HBoxContainer.new()
		top.add_theme_constant_override("separation", 20)
		cv.add_child(top)
		var badge := PanelContainer.new()
		badge.add_theme_stylebox_override("panel", UITheme.box(_rating_col(motm["rating"]), 4))
		var rl := UITheme.display("%.1f" % motm["rating"], 64, UITheme.BG, 800)
		badge.add_child(rl)
		top.add_child(badge)
		var nv := VBoxContainer.new()
		nv.alignment = BoxContainer.ALIGNMENT_CENTER
		top.add_child(nv)
		nv.add_child(UITheme.display(str(motm["name"]).to_upper(), 44, UITheme.TEXT, 700))
		nv.add_child(UITheme.label("#%d · %s" % [motm["number"], (teams[motm["team"]] as TeamData).team_name], 19, _tc(motm["team"]), 600))
		var line := "%d goal%s · %d assist%s · %d/%d passes · %d tackles" % [motm["goals"], "" if motm["goals"] == 1 else "s",
			motm["assists"], "" if motm["assists"] == 1 else "s", motm["passes_completed"], motm["passes"], motm["tackles"]]
		if motm["keeper"]:
			line = "%d saves · %d/%d passes" % [motm["saves"], motm["passes_completed"], motm["passes"]]
		cv.add_child(UITheme.label(line, 19, UITheme.TEXT_DIM, 600))
	var right := VBoxContainer.new()
	right.add_theme_constant_override("separation", 14)
	right.custom_minimum_size = Vector2(760, 0)
	h.add_child(right)
	var rows := _rows()
	for idx in [0, 1, 2, 3, 5]:
		var r: Array = rows[idx]
		right.add_child(UITheme.compare_row(r[0], r[1], r[2], r[3], r[4], _tc(0), _tc(1), 760))
	return h


func _stats_page() -> Control:
	var v := VBoxContainer.new()
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 80)
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(h)
	var rows := _rows()
	for col in 2:
		var cv := VBoxContainer.new()
		cv.add_theme_constant_override("separation", 14)
		h.add_child(cv)
		for i in range(col * 6, col * 6 + 6):
			var r: Array = rows[i]
			cv.add_child(UITheme.compare_row(r[0], r[1], r[2], r[3], r[4], _tc(0), _tc(1), 620))
	var note := UITheme.label("xG = expected goals from an approximate shot model (distance, angle to goal, defender pressure; penalties 0.76).", 16, UITheme.TEXT_DIM)
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(note)
	return v


static func _rating_col(r: float) -> Color:
	if r >= 8.0:
		return UITheme.ACCENT
	if r >= 7.0:
		return UITheme.ACCENT2
	if r >= 6.0:
		return Color(0.85, 0.87, 0.9)
	return UITheme.DANGER


func _ratings_page() -> Control:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 48)
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	var motm := stats.man_of_the_match()
	for t in 2:
		var cv := VBoxContainer.new()
		cv.add_theme_constant_override("separation", 3)
		cv.custom_minimum_size = Vector2(700, 0)
		h.add_child(cv)
		var head := HBoxContainer.new()
		head.add_child(UITheme.color_chip(_tc(t), 6, 26))
		var hl := UITheme.caption("  " + (teams[t] as TeamData).team_name, 17, UITheme.TEXT)
		head.add_child(hl)
		cv.add_child(head)
		for row in ratings_sorted(t):
			var r := HBoxContainer.new()
			r.add_theme_constant_override("separation", 12)
			var bg := PanelContainer.new()
			var st := UITheme.box(Color(1, 1, 1, 0.035), 3)
			st.content_margin_top = 3
			st.content_margin_bottom = 3
			bg.add_theme_stylebox_override("panel", st)
			bg.add_child(r)
			var badge := PanelContainer.new()
			var bs := UITheme.box(_rating_col(row["rating"]) if row["minutes"] >= 10 else Color(1, 1, 1, 0.1), 3)
			bs.content_margin_left = 8
			bs.content_margin_right = 8
			bs.content_margin_top = 0
			bs.content_margin_bottom = 0
			badge.add_theme_stylebox_override("panel", bs)
			badge.custom_minimum_size = Vector2(64, 0)
			var bl := UITheme.display("%.1f" % row["rating"] if row["minutes"] >= 10 else "–", 24, UITheme.BG if row["minutes"] >= 10 else UITheme.TEXT_DIM, 800)
			bl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			badge.add_child(bl)
			r.add_child(badge)
			var num := UITheme.display(str(row["number"]), 22, UITheme.TEXT_DIM, 600)
			num.custom_minimum_size = Vector2(34, 0)
			r.add_child(num)
			var nm := UITheme.display(str(row["name"]), 23, UITheme.TEXT, 600)
			nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			nm.clip_text = true
			r.add_child(nm)
			var tags := ""
			if row["goals"] > 0:
				tags += "⚽×%d  " % row["goals"] if row["goals"] > 1 else "⚽  "
			if row["assists"] > 0:
				tags += "A×%d  " % row["assists"]
			if row["yellow"] > 0:
				tags += "▮Y  "
			if row["red"] > 0:
				tags += "▮R  "
			if not motm.is_empty() and motm["id"] == row["id"] and motm["team"] == t:
				tags += "★ MOTM"
			var tl := UITheme.label(tags, 17, UITheme.ACCENT, 700)
			r.add_child(tl)
			var mins := UITheme.label("%d'" % row["minutes"], 17, UITheme.TEXT_DIM, 600)
			mins.custom_minimum_size = Vector2(44, 0)
			mins.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			r.add_child(mins)
			cv.add_child(bg)
	return h


func ratings_sorted(t: int) -> Array:
	return stats.ratings(t)


func _moments_page() -> Control:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.custom_minimum_size = Vector2(1100, 520)
	sc.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(sc)
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 6)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(list)
	var kind_col := {"goal": UITheme.ACCENT, "save": UITheme.ACCENT2, "chance": UITheme.WARN, "woodwork": UITheme.WARN,
		"yellow": Color(1.0, 0.85, 0.1), "red": UITheme.DANGER, "penalty": UITheme.DANGER, "sub": Color(0.7, 0.75, 0.8)}
	if stats.moments.is_empty():
		list.add_child(UITheme.label("No key moments yet.", 20, UITheme.TEXT_DIM))
	for mo in stats.moments:
		var r := HBoxContainer.new()
		r.add_theme_constant_override("separation", 14)
		var mn := UITheme.display("%d'" % mo["minute"], 28, UITheme.TEXT, 700)
		mn.custom_minimum_size = Vector2(64, 0)
		mn.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		r.add_child(mn)
		r.add_child(UITheme.color_chip(_tc(mo["team"]), 6, 34))
		var tag := PanelContainer.new()
		var ts := UITheme.box(kind_col.get(mo["kind"], UITheme.TEXT), 3)
		ts.content_margin_top = 2
		ts.content_margin_bottom = 2
		ts.content_margin_left = 10
		ts.content_margin_right = 10
		tag.add_theme_stylebox_override("panel", ts)
		tag.custom_minimum_size = Vector2(130, 0)
		var tl := UITheme.caption(str(mo["kind"]), 15, UITheme.BG)
		tl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		tag.add_child(tl)
		r.add_child(tag)
		r.add_child(UITheme.display(str(mo["text"]), 24, UITheme.TEXT, 600))
		list.add_child(r)
	var note := UITheme.label("Goals, saves, woodwork and near misses can be replayed with HIGHLIGHTS (shown when the match produced any).", 16, UITheme.TEXT_DIM)
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(note)
	return v
