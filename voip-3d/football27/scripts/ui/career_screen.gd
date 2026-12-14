class_name CareerScreen
extends Control
## Career mode hub. Without a career: pick a club (custom clubs included) and
## a manager name, or continue / load a save. With one: OVERVIEW (objectives,
## board confidence, next match, latest news), SQUAD (fitness, injuries,
## contracts, renewals, releases, season stats), TRANSFERS (market with
## negotiation, personal terms, offers for your players), YOUTH (academy
## prospects), LEAGUE (table, scorers, results), CLUB (stadium development,
## achievements, history) and INBOX. PLAY MATCH runs the fixture in the match
## engine; SIMULATE uses the quick model. Autosaves after every matchday and
## at the end of the season (never in automated runs).

signal closed
signal play_match

const TABS := ["OVERVIEW", "SQUAD", "TRANSFERS", "YOUTH", "LEAGUE", "CLUB", "INBOX"]
const POS_FILTERS := [["", "All positions"], ["GK", "Goalkeepers"], ["CB", "Centre-backs"], ["FB", "Full-backs"], ["DM", "Defensive mid"],
	["CM", "Central mid"], ["AM", "Attacking mid"], ["WM", "Wide mid"], ["W", "Wingers"], ["ST", "Strikers"]]

var bot := false
var _body: VBoxContainer
var _first: Control
var _tab := 0
var _sel := ""                   # selected player id (squad / market)
var _pos_filter := 0
var _msg := ""
var _overlay: Control = null
var _club_ids: Array = []
var _club_sel: UISelector
var _name_edit: LineEdit
var _bid_spin: SpinBox
var _wage_spin: SpinBox
var _years_sel: UISelector


func _ready() -> void:
	theme = UITheme.get_theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var bg := ColorRect.new()
	bg.color = Color(UITheme.BG, 0.95)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var m := MarginContainer.new()
	m.set_anchors_preset(Control.PRESET_FULL_RECT)
	for s in ["left", "right"]:
		m.add_theme_constant_override("margin_" + s, 80)
	m.add_theme_constant_override("margin_top", 44)
	m.add_theme_constant_override("margin_bottom", 34)
	add_child(m)
	_body = VBoxContainer.new()
	_body.add_theme_constant_override("separation", 14)
	m.add_child(_body)
	# Bot-only inspection hook: --career-demo=MATCHDAYS (never saved).
	if bot and DebugCapture.args.has("career-demo") and SceneRouter.career == null:
		var c := Career.create(FootballDB.shared(), str(DebugCapture.args.get("career-club", "c_irv")), "Demo Manager", 4)
		for i in int(str(DebugCapture.args["career-demo"])):
			if c.season_over:
				break
			c.simulate_user_match()
		SceneRouter.career = c
		_tab = clampi(int(str(DebugCapture.args.get("career-tab", "0"))), 0, TABS.size() - 1)
	_rebuild()


func focus_first() -> void:
	if _overlay != null and _overlay.has_method("focus_first"):
		_overlay.call("focus_first")
	elif _first != null:
		_first.grab_focus()


func back() -> void:
	if _overlay != null:
		_close_overlay()
		return
	_autosave()
	closed.emit()


func _c() -> Career:
	return SceneRouter.career


func _autosave() -> void:
	if bot or _c() == null:
		return
	var err := _c().save_slot(0)
	if err != OK:
		_msg = "Autosave failed: %s" % error_string(err)


func _rebuild() -> void:
	for c in _body.get_children():
		c.queue_free()
	_first = null
	if _c() == null:
		_build_setup()
	else:
		_build_hub()
	focus_first.call_deferred()


# ================================================================== setup
func _build_setup() -> void:
	var db := FootballDB.shared()
	_body.add_child(UITheme.screen_title("Career Mode", "New career"))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	v.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	v.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body.add_child(v)
	v.add_child(UITheme.caption("Manager name", 17))
	_name_edit = LineEdit.new()
	_name_edit.text = "Manager"
	_name_edit.max_length = 24
	_name_edit.custom_minimum_size = Vector2(760, 50)
	_name_edit.add_theme_font_size_override("font_size", 22)
	v.add_child(_name_edit)
	v.add_child(UITheme.caption("Club", 17))
	_club_ids = db.clubs().filter(func(id: String) -> bool:
		var lg := str(db.team(id).get("league", ""))
		return db.competitions.has(lg) and (db.competitions[lg].get("teams", []) as Array).size() >= 4)
	var names := _club_ids.map(func(id: String) -> String: return str(db.team(id)["name"]) + ("  (custom)" if id.begins_with("u_") else ""))
	var subs := _club_ids.map(func(id: String) -> String:
		return "%s · Rated %d" % [db.competitions[str(db.team(id)["league"])].get("name", ""), db.team_rating(id)])
	_club_sel = UISelector.make(names, 0, 760, subs)
	v.add_child(_club_sel)
	var note := UITheme.label("Manage the club over as many seasons as you like: a home-and-away league each season, transfer windows before the season and at the halfway point, contracts and wages, injuries and fitness, player development and decline, a youth academy, stadium expansion and board objectives. Fail the board badly and you are dismissed.", 18, UITheme.TEXT_DIM)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.custom_minimum_size = Vector2(760, 0)
	v.add_child(note)
	_first = _club_sel
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 18)
	_body.add_child(foot)
	foot.add_child(UITheme.button("BACK", back, 200))
	foot.add_child(UITheme.button("LOAD CAREER", _open_slots.bind(false), 260))
	var auto := SaveStore.read(SaveStore.slot_name("career", 0)) if not bot else {}
	if auto.get("ok", false):
		var cont := UITheme.button("CONTINUE", func() -> void:
			SceneRouter.career = Career.from_dict(auto["payload"])
			_rebuild(), 240)
		foot.add_child(cont)
		_first = cont
		var l := UITheme.caption("Autosave: " + str(auto["label"]), 15)
		l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		foot.add_child(l)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(sp)
	foot.add_child(UITheme.button("START CAREER", _start, 340, true))


func _start() -> void:
	var seed := int(Time.get_unix_time_from_system()) % 100000 if not bot else 4
	SceneRouter.career = Career.create(FootballDB.shared(), str(_club_ids[_club_sel.index]), _name_edit.text, seed)
	_tab = 0
	_autosave()
	_rebuild()


# ================================================================== hub
func _build_hub() -> void:
	var c := _c()
	var db := c.db
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 20)
	_body.add_child(head)
	head.add_child(TeamCrest.make(db.kits.get(c.club, {}).get("crest", {}), 70))
	var title := UITheme.screen_title(c.club_name(), "Career · %s · Season %d (%s) · %s" % [c.manager, c.season, c.date_text(), c.league.name])
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	for chip in [["Transfer funds", Career.money(c.budget)], ["Wages", "%s / %s" % [Career.money(c.wage_bill()), Career.money(c.wage_budget)]],
			["Board", "%d%%" % c.confidence], ["Status", "Season over" if c.season_over else "Matchday %d / %d" % [c.matchday(), c.league.rounds()]]]:
		var cv := VBoxContainer.new()
		cv.add_child(UITheme.caption(chip[0], 14))
		cv.add_child(UITheme.display(chip[1], 26, UITheme.ACCENT if chip[0] == "Transfer funds" else UITheme.TEXT, 700))
		head.add_child(cv)
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 6)
	_body.add_child(tabs)
	for i in TABS.size():
		var b := Button.new()
		b.text = TABS[i]
		b.custom_minimum_size = Vector2(170, 44)
		b.add_theme_stylebox_override("normal", UITheme.skew_box(UITheme.ACCENT if i == _tab else Color(1, 1, 1, 0.05), 0.2))
		b.add_theme_color_override("font_color", UITheme.BG if i == _tab else UITheme.TEXT)
		var idx := i
		b.pressed.connect(func() -> void:
			UITheme._click()
			_tab = idx
			_sel = ""
			_msg = ""
			_rebuild())
		tabs.add_child(b)
	var content := HBoxContainer.new()
	content.add_theme_constant_override("separation", 30)
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body.add_child(content)
	match _tab:
		0: _overview(content)
		1: _squad(content)
		2: _transfers(content)
		3: _youth(content)
		4: _league(content)
		5: _club(content)
		6: _inbox(content)
	_wrap_labels(content)
	var status := UITheme.label(_msg, 18, UITheme.ACCENT2, 600)
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body.add_child(status)
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 14)
	_body.add_child(foot)
	foot.add_child(UITheme.button("BACK", back, 170))
	foot.add_child(UITheme.button("SAVE / LOAD", _open_slots.bind(true), 230))
	if not c.sacked:
		foot.add_child(UITheme.button("LINE-UP & TACTICS", _edit_lineup, 300))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(sp)
	if c.sacked:
		var nb := UITheme.button("START A NEW CAREER", func() -> void:
			SceneRouter.career = null
			_rebuild(), 380, true)
		foot.add_child(nb)
		_first = nb
	elif c.season_over:
		var eb := UITheme.button("END OF SEASON", _end_season, 340, true)
		foot.add_child(eb)
		_first = eb
	else:
		foot.add_child(UITheme.button("SIMULATE", _simulate, 220))
		var pb := UITheme.button("PLAY MATCH", func() -> void:
			_autosave()
			play_match.emit(), 290, true)
		foot.add_child(pb)
		if _first == null:
			_first = pb
		if _overlay == null:
			_bot_play_next(func() -> void: play_match.emit())


## Long text in the side panels wraps instead of widening the layout.
func _wrap_labels(n: Node) -> void:
	for ch in n.get_children():
		if ch is Label and ch.get_parent() is VBoxContainer and not (ch as Label).clip_text:
			(ch as Label).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			(ch as Label).custom_minimum_size.x = maxf((ch as Label).custom_minimum_size.x, 200)
		_wrap_labels(ch)


func _panel(parent: Control, title: String, w := 0.0) -> VBoxContainer:
	var p := PanelContainer.new()
	if w > 0:
		p.custom_minimum_size = Vector2(w, 0)
	else:
		p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	p.add_child(v)
	if title != "":
		v.add_child(UITheme.caption(title, 16, UITheme.ACCENT))
	return v


func _scroll(parent: Control, h := 0.0) -> VBoxContainer:
	var s := ScrollContainer.new()
	s.size_flags_vertical = Control.SIZE_EXPAND_FILL
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	if h > 0:
		s.custom_minimum_size = Vector2(0, h)
	parent.add_child(s)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.add_child(v)
	return v


## A clickable table row: cells = [[text, width(0 = expand)], ...].
func _row(parent: Control, cells: Array, selected: bool, cb: Callable, dim := false) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(0, 38)
	b.add_theme_stylebox_override("normal", UITheme.box(Color(UITheme.ACCENT, 0.18) if selected else Color(1, 1, 1, 0.03), 3))
	b.add_theme_stylebox_override("hover", UITheme.box(Color(1, 1, 1, 0.08), 3))
	b.add_theme_stylebox_override("focus", UITheme.box(Color(UITheme.ACCENT, 0.12), 3, 1, UITheme.ACCENT))
	b.pressed.connect(func() -> void:
		UITheme._click()
		cb.call())
	var h := HBoxContainer.new()
	h.set_anchors_preset(Control.PRESET_FULL_RECT)
	h.offset_left = 10
	h.offset_right = -10
	h.add_theme_constant_override("separation", 8)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(h)
	for cell in cells:
		var l := UITheme.label(str(cell[0]), 17, UITheme.TEXT_DIM if dim else UITheme.TEXT, 500)
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		l.clip_text = true
		if float(cell[1]) <= 0:
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		else:
			l.custom_minimum_size = Vector2(float(cell[1]), 0)
		h.add_child(l)
	parent.add_child(b)
	return b


func _header(parent: Control, cells: Array) -> void:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 10)
	m.add_theme_constant_override("margin_right", 10)
	m.add_child(h)
	for cell in cells:
		var l := UITheme.caption(str(cell[0]), 13)
		if float(cell[1]) <= 0:
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		else:
			l.custom_minimum_size = Vector2(float(cell[1]), 0)
		h.add_child(l)
	parent.add_child(m)


# ------------------------------------------------------------------ overview
func _overview(content: HBoxContainer) -> void:
	var c := _c()
	var left := _panel(content, "Board objectives", 720)
	for o: Dictionary in c.objectives:
		var done_txt := ""
		if c.season_over or c.history.size() > 0 and c.history[-1]["season"] == c.season:
			done_txt = "  ✔" if o["met"] else "  ✘"
		left.add_child(UITheme.label("•  " + str(o["text"]) + done_txt, 20))
	left.add_child(UITheme.caption("Board confidence", 15))
	left.add_child(PreMatchScreen.line_bar("", c.confidence, UITheme.ACCENT if c.confidence >= 40 else UITheme.WARN, 600))
	var form := " ".join(c.results.slice(-6)) if not c.results.is_empty() else "—"
	left.add_child(UITheme.label("Form (last 6): " + form, 20))
	var pos := 0
	var rows := c.league.table(c.db)
	for i in rows.size():
		if rows[i]["team"] == c.club:
			pos = i + 1
	left.add_child(UITheme.label("League position: %s of %d · %d pts" % [Tournament._ordinal(pos), rows.size(), int(rows[pos - 1]["pts"])], 20))
	var inj := c.injuries.size()
	left.add_child(UITheme.label("Injured players: %d" % inj, 20, UITheme.WARN if inj > 0 else UITheme.TEXT))
	left.add_child(UITheme.label("Transfer window: %s" % ("OPEN" if c.window_open() else "closed (opens before the season and at the halfway point)"), 20,
		UITheme.ACCENT if c.window_open() else UITheme.TEXT_DIM))
	if not c.offers.is_empty():
		left.add_child(UITheme.label("%d offer(s) for your players — see TRANSFERS." % c.offers.size(), 20, UITheme.ACCENT2))
	var right := _panel(content, "Next match" if not c.season_over else "Season complete")
	var fi := c.next_fixture()
	if fi >= 0:
		var f: Dictionary = c.league.fixtures[fi]
		var opp := str(f["away"] if f["home"] == c.club else f["home"])
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 18)
		h.add_child(TeamCrest.make(c.db.kits.get(opp, {}).get("crest", {}), 90))
		var tv := VBoxContainer.new()
		tv.add_child(UITheme.display(str(c.db.team(opp)["name"]).to_upper(), 36, UITheme.TEXT, 800))
		tv.add_child(UITheme.caption("Matchday %d · %s · opponent rated %d · you %d" % [int(f["round"]), "HOME" if f["home"] == c.club else "AWAY", c.db.team_rating(opp), c.db.team_rating(c.club)], 15))
		h.add_child(tv)
		right.add_child(h)
	elif c.season_over:
		right.add_child(UITheme.label("All matches played. Press END OF SEASON for the final table, the board's verdict, prize money, player development and the youth intake.", 19, UITheme.TEXT_DIM))
	right.add_child(UITheme.caption("Latest news", 15, UITheme.ACCENT))
	var news := _scroll(right)
	var items := c.inbox.slice(-6)
	items.reverse()
	for n: Dictionary in items:
		var l := UITheme.label("%s — %s" % [n["title"], n["text"]], 17)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		news.add_child(l)


# ------------------------------------------------------------------ squad
func _squad(content: HBoxContainer) -> void:
	var c := _c()
	var left := _panel(content, "Squad (%d)" % c.squad().size(), 1150)
	var cols := [["NAME", 0], ["POS", 54], ["AGE", 46], ["OVR", 60], ["POT", 50], ["FIT", 60], ["STATUS", 150], ["UNTIL", 66], ["WAGE/WK", 100], ["VALUE", 100]]
	_header(left, cols)
	var list := _scroll(left)
	var ids := c.squad()
	ids.sort_custom(func(a: String, b: String) -> bool: return c.db.player(a).overall > c.db.player(b).overall)
	var xi := c.db.squad_part(c.club, "starting")
	for pid in ids:
		var r := c.db.player(pid)
		var d := r.overall - int(c.start_overall.get(pid, r.overall))
		var st := "XI" if xi.has(pid) else ("Bench" if c.db.squad_part(c.club, "bench").has(pid) else "Reserve")
		if c.injuries.has(pid):
			st = "%s (%dd)" % [c.injuries[pid]["type"], int(c.injuries[pid]["days"])]
		var b := _row(list, [[r.display_name() + (" ★" if c.youth_ids.has(pid) else ""), 0], [r.primary_position(), 54], [r.age(c.db.reference_date()), 46],
			["%d%s" % [r.overall, (" %+d" % d) if d != 0 else ""], 60], [r.potential, 50], ["%d%%" % int(float(c.fitness.get(pid, 1.0)) * 100), 60],
			[st, 150], [c.contract_until(pid), 66], [Career.money(c.wage(pid)), 100], [Career.money(c.value(pid)), 100]], pid == _sel,
			func() -> void:
				_sel = pid
				_msg = ""
				_rebuild(), c.injuries.has(pid))
		if _first == null:
			_first = b
	var right := _panel(content, "Player")
	if _sel == "" or not c.squad().has(_sel):
		right.add_child(UITheme.label("Select a player for contract talks, release and season statistics.", 18, UITheme.TEXT_DIM))
		return
	var r2 := c.db.player(_sel)
	right.add_child(UITheme.display(r2.display_name().to_upper(), 32, UITheme.TEXT, 800))
	var s: Dictionary = c.stats.get(_sel, {"apps": 0, "goals": 0, "assists": 0, "rating_sum": 0.0})
	right.add_child(UITheme.label("This season: %d apps · %d goals · %d assists · avg rating %s" % [s["apps"], s["goals"], s["assists"],
		("%.1f" % (float(s["rating_sum"]) / s["apps"])) if int(s["apps"]) > 0 else "—"], 17))
	right.add_child(UITheme.label("Contract until summer %d at %s a week. Value %s." % [c.contract_until(_sel), Career.money(c.wage(_sel)), Career.money(c.value(_sel))], 17))
	right.add_child(UITheme.caption("New contract — wage per week and length", 15, UITheme.ACCENT))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	right.add_child(h)
	_wage_spin = _money_spin(maxi(c.wage(_sel), Career.wage_for(c.value(_sel))), 500)
	h.add_child(_wage_spin)
	var years := range(1, c.max_years(_sel) + 1).map(func(y: int) -> String: return "%d year%s" % [y, "" if y == 1 else "s"])
	_years_sel = UISelector.make(years, mini(2, years.size() - 1), 220)
	h.add_child(_years_sel)
	right.add_child(UITheme.button("OFFER NEW CONTRACT", func() -> void:
		var res := c.renew(_sel, int(_wage_spin.value), _years_sel.index + 1)
		_msg = str(res["text"])
		_rebuild(), 360))
	right.add_child(UITheme.caption("Releasing pays half of the remaining contract: %s" % Career.money(c.release_cost(_sel)), 15))
	right.add_child(UITheme.button("RELEASE PLAYER", func() -> void:
		var res := c.release(_sel)
		_msg = str(res["text"])
		if res["ok"]:
			_sel = ""
		_rebuild(), 360))


func _money_spin(v: int, step: int) -> SpinBox:
	var sp := SpinBox.new()
	sp.min_value = 0
	sp.max_value = 500000000
	sp.step = step
	sp.value = v
	sp.prefix = "€"
	sp.custom_minimum_size = Vector2(240, 46)
	sp.select_all_on_focus = true
	return sp


# ------------------------------------------------------------------ transfers
func _transfers(content: HBoxContainer) -> void:
	var c := _c()
	var left := _panel(content, "Transfer market · window %s" % ("OPEN" if c.window_open() else "CLOSED"), 1080)
	var fsel := UISelector.make(POS_FILTERS.map(func(p: Array) -> String: return str(p[1])), _pos_filter, 420)
	fsel.changed.connect(func(i: int) -> void:
		_pos_filter = i
		_rebuild())
	left.add_child(fsel)
	_first = fsel
	var cols := [["NAME", 0], ["POS", 54], ["AGE", 46], ["OVR", 50], ["POT", 50], ["CLUB", 200], ["ASKING", 110]]
	_header(left, cols)
	var list := _scroll(left)
	var ids := c.market(str(POS_FILTERS[_pos_filter][0]))
	for pid in ids.slice(0, 60):
		var r := c.db.player(pid)
		var club := "Free agent" if r.club_id == "" else str(c.db.team(r.club_id).get("name", ""))
		_row(list, [[r.display_name(), 0], [r.primary_position(), 54], [r.age(c.db.reference_date()), 46], [r.overall, 50], [r.potential, 50],
			[club, 200], [Career.money(c.asking_price(pid)) if r.club_id != "" else "—", 110]], pid == _sel,
			func() -> void:
				_sel = pid
				_msg = ""
				_rebuild())
	var right := _panel(content, "")
	if not c.offers.is_empty():
		right.add_child(UITheme.caption("Offers for your players", 16, UITheme.ACCENT))
		for i in c.offers.size():
			var o: Dictionary = c.offers[i]
			var h := HBoxContainer.new()
			h.add_theme_constant_override("separation", 8)
			var l := UITheme.label("%s bid %s for %s" % [c.db.team(str(o["club"])).get("short_name", ""), Career.money(int(o["fee"])), c.db.player(str(o["player"])).display_name()], 17)
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			h.add_child(l)
			var idx := i
			h.add_child(UITheme.button("ACCEPT", func() -> void:
				_msg = str(c.accept_offer(idx)["text"])
				_rebuild(), 140))
			h.add_child(UITheme.button("REJECT", func() -> void:
				c.reject_offer(idx)
				_msg = "Offer rejected."
				_rebuild(), 140))
			right.add_child(h)
	if _sel == "" or c.db.player(_sel) == null or c.db.player(_sel).club_id == c.club:
		right.add_child(UITheme.label("Select a player to make an offer. The selling club values its starters most; a bid close to the asking price gets a counter-offer. Three attempts per player per window.", 18, UITheme.TEXT_DIM))
		return
	var r2 := c.db.player(_sel)
	right.add_child(UITheme.display(r2.display_name().to_upper(), 30, UITheme.TEXT, 800))
	var attrs := "PAC %d · SHO %d · PAS %d · DRI %d · DEF %d · PHY %d" % [
		(r2.attr("acceleration") + r2.attr("sprint_speed")) / 2, (r2.attr("finishing") + r2.attr("shot_power")) / 2,
		(r2.attr("short_passing") + r2.attr("long_passing")) / 2, (r2.attr("dribbling") + r2.attr("agility")) / 2,
		(r2.attr("tackling") + r2.attr("marking")) / 2, (r2.attr("strength") + r2.attr("stamina")) / 2]
	right.add_child(UITheme.caption(attrs + " (internal ratings)", 15))
	var b: Dictionary = c.bids.get(_sel, {})
	var agreed := int(b.get("agreed_fee", -1))
	if agreed < 0:
		right.add_child(UITheme.label("Value %s · asking %s%s" % [Career.money(c.value(_sel)), Career.money(c.asking_price(_sel)),
			(" · their counter: %s" % Career.money(int(b["counter"]))) if int(b.get("counter", 0)) > 0 else ""], 18))
		right.add_child(UITheme.caption("Your bid (transfer fee)", 15, UITheme.ACCENT))
		_bid_spin = _money_spin(int(b.get("counter", 0)) if int(b.get("counter", 0)) > 0 else int(c.asking_price(_sel) * 0.9 / 10000) * 10000, 50000)
		right.add_child(_bid_spin)
		right.add_child(UITheme.button("MAKE OFFER" if r2.club_id != "" else "APPROACH FREE AGENT", func() -> void:
			var res := c.bid(_sel, int(_bid_spin.value) if r2.club_id != "" else 0)
			_msg = str(res["text"])
			_rebuild(), 360, true))
	else:
		right.add_child(UITheme.label("Fee agreed: %s. Personal terms — %s asks %s a week." % [Career.money(agreed), r2.display_name(), Career.money(c.wage_demand(_sel))], 18, UITheme.ACCENT))
		var h2 := HBoxContainer.new()
		h2.add_theme_constant_override("separation", 10)
		right.add_child(h2)
		_wage_spin = _money_spin(c.wage_demand(_sel), 500)
		h2.add_child(_wage_spin)
		var years := range(1, c.max_years(_sel) + 1).map(func(y: int) -> String: return "%d year%s" % [y, "" if y == 1 else "s"])
		_years_sel = UISelector.make(years, mini(2, years.size() - 1), 220)
		h2.add_child(_years_sel)
		right.add_child(UITheme.button("SIGN PLAYER", func() -> void:
			var res := c.sign(_sel, int(_wage_spin.value), _years_sel.index + 1)
			_msg = str(res["text"])
			if res["ok"]:
				_sel = ""
				_autosave()
			_rebuild(), 360, true))


# ------------------------------------------------------------------ youth
func _youth(content: HBoxContainer) -> void:
	var c := _c()
	var left := _panel(content, "Youth academy (%d prospects)" % c.youth.size(), 1100)
	if c.youth.is_empty():
		left.add_child(UITheme.label("No prospects at the moment. A new intake arrives at the start of every season.", 18, UITheme.TEXT_DIM))
	_header(left, [["NAME", 0], ["POS", 60], ["AGE", 60], ["OVR", 60], ["POTENTIAL", 110], ["", 330]])
	for i in c.youth.size():
		var r := PlayerRecord.from_dict(c.youth[i])
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 8)
		for cell in [[r.display_name(), 0], [r.primary_position(), 60], [r.age(c.db.reference_date()), 60], [r.overall, 60], [r.potential, 110]]:
			var l := UITheme.label(str(cell[0]), 18)
			if int(cell[1]) == 0:
				l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			else:
				l.custom_minimum_size = Vector2(cell[1], 0)
			h.add_child(l)
		var idx := i
		var pb := UITheme.button("PROMOTE", func() -> void:
			_msg = str(c.promote_youth(idx)["text"])
			_rebuild(), 160, true)
		h.add_child(pb)
		h.add_child(UITheme.button("RELEASE", func() -> void:
			c.release_youth(idx)
			_msg = "Prospect released."
			_rebuild(), 160))
		left.add_child(h)
		if _first == null:
			_first = pb
	var right := _panel(content, "Development")
	var l2 := UITheme.label("Players aged 24 and under improve with minutes and good performances until they reach their potential; from 31 they start to decline. Every player develops or declines over the summer, and veterans retire. Promoted prospects join on a three-year contract at €1.5k a week.", 18, UITheme.TEXT_DIM)
	l2.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	right.add_child(l2)


# ------------------------------------------------------------------ league
func _league(content: HBoxContainer) -> void:
	var c := _c()
	var left := _panel(content, "%s · %s" % [c.league.name, c.date_text()], 900)
	_header(left, [["#", 40], ["TEAM", 0], ["P", 50], ["W", 50], ["D", 50], ["L", 50], ["GD", 60], ["PTS", 60]])
	var rows := c.league.table(c.db)
	for i in rows.size():
		var r: Dictionary = rows[i]
		var b := _row(left, [[i + 1, 40], [c.db.team(str(r["team"]))["name"], 0], [r["p"], 50], [r["w"], 50], [r["d"], 50], [r["l"], 50],
			["%+d" % r["gd"] if r["gd"] != 0 else "0", 60], [r["pts"], 60]], r["team"] == c.club, func() -> void: pass)
		if _first == null:
			_first = b
	var right := _panel(content, "Top scorers")
	var st := c.league.player_stats(c.db, "goals")
	for i in mini(8, st.size()):
		right.add_child(UITheme.label("%d. %s (%s) — %d" % [i + 1, st[i]["name"], c.db.team(str(st[i]["team"])).get("short_name", ""), int(st[i]["goals"])], 18,
			UITheme.ACCENT if st[i]["team"] == c.club else UITheme.TEXT))
	if st.is_empty():
		right.add_child(UITheme.label("No goals yet.", 18, UITheme.TEXT_DIM))
	right.add_child(UITheme.caption("Your results", 15, UITheme.ACCENT))
	var res := _scroll(right)
	for f in c.league.fixtures:
		if f["user"] and f["played"]:
			var opp := str(f["away"] if f["home"] == c.club else f["home"])
			res.add_child(UITheme.label("MD%d  %s  %d-%d  %s %s" % [int(f["round"]), c.user_result(f), int(f["hg"]), int(f["ag"]),
				"v" if f["home"] == c.club else "at", c.db.team(opp)["name"]], 17))


# ------------------------------------------------------------------ club
func _club(content: HBoxContainer) -> void:
	var c := _c()
	var left := _panel(content, "Stadium", 640)
	left.add_child(UITheme.display(str(c.stadium["name"]).to_upper(), 34, UITheme.TEXT, 800))
	left.add_child(UITheme.label("Capacity %d · %d expansion(s)" % [int(c.stadium["capacity"]), int(c.stadium["level"])], 20))
	left.add_child(UITheme.label("Home gate receipts: about €25 a seat; 30%% of each gate goes to transfer funds.", 17, UITheme.TEXT_DIM))
	var up := UITheme.button("BUILD NEW STAND (+%d SEATS · %s)" % [Career.STADIUM_STEP, Career.money(c.stadium_upgrade_cost())], func() -> void:
		_msg = str(c.upgrade_stadium()["text"])
		_rebuild(), 600, true)
	left.add_child(up)
	_first = up
	left.add_child(UITheme.caption("History", 16, UITheme.ACCENT))
	if c.history.is_empty():
		left.add_child(UITheme.label("First season in charge.", 18, UITheme.TEXT_DIM))
	for h: Dictionary in c.history:
		left.add_child(UITheme.label("Season %d (%d): %s%s · champions %s%s" % [int(h["season"]), int(h["year"]), Tournament._ordinal(int(h["position"])),
			"" if h["objective"] else " (objective missed)", c.db.team(str(h["champion"])).get("short_name", h["champion"]),
			(" · top scorer " + str(h["top_scorer"])) if str(h["top_scorer"]) != "" else ""], 17))
	var right := _panel(content, "Achievements (%d / %d)" % [c.achievements.size(), Career.ACHIEVEMENTS.size()])
	for id in Career.ACHIEVEMENTS:
		var got := c.achievements.has(id)
		right.add_child(UITheme.label(("✔  " if got else "○  ") + str(Career.ACHIEVEMENTS[id]) + ("  (season %d)" % int(c.achievements[id]["season"]) if got else ""), 18,
			UITheme.ACCENT if got else UITheme.TEXT_DIM))


func _inbox(content: HBoxContainer) -> void:
	var c := _c()
	var p := _panel(content, "Inbox (%d)" % c.inbox.size())
	var list := _scroll(p)
	var items := c.inbox.duplicate()
	items.reverse()
	for n: Dictionary in items:
		list.add_child(UITheme.caption("Season %d · matchday %d" % [int(n["season"]), int(n["matchday"])], 13))
		list.add_child(UITheme.label(str(n["title"]), 20, UITheme.TEXT, 700))
		var l := UITheme.label(str(n["text"]), 17, UITheme.TEXT_DIM)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		list.add_child(l)


# ================================================================== actions
func _simulate() -> void:
	var c := _c()
	var res := c.simulate_user_match()
	if res.is_empty():
		return
	var fi := -1
	for i in c.league.fixtures.size():
		if c.league.fixtures[i]["user"] and c.league.fixtures[i]["played"]:
			fi = i
	var f: Dictionary = c.league.fixtures[fi]
	_msg = "Matchday %d: %s %d-%d %s (simulated)." % [int(f["round"]), c.db.team(str(f["home"]))["name"], int(f["hg"]), int(f["ag"]), c.db.team(str(f["away"]))["name"]]
	_autosave()
	_rebuild()
	DebugCapture.log_event("career sim: " + _msg)


func _end_season() -> void:
	var c := _c()
	var champ := c.league.champion(c.db)
	var crest: Dictionary = c.db.kits.get(champ, {}).get("crest", {})
	var champ_name := str(c.db.team(champ).get("name", champ))
	var k: Dictionary = c.db.kits.get(champ, {}).get("home", {})
	var comp := "%s · %s" % [c.league.name, c.date_text()]
	var summary := c.end_season()
	if summary.is_empty():
		return
	_autosave()
	DebugCapture.log_event("career season end: position %d, sacked=%s" % [int(summary["position"]), str(c.sacked)])
	var show_summary := func() -> void: _open(_summary_panel(summary))
	if champ == c.club:
		var ts := TrophyScreen.new()
		ts.competition = comp
		ts.champion_name = champ_name
		ts.champion_crest = crest
		ts.colors = [Color.from_string(str(k.get("primary", "#c8ff2e")), UITheme.ACCENT), Color.from_string(str(k.get("secondary", "#ffffff")), Color.WHITE)]
		ts.user_won = true
		ts.lines = ["Season %d as manager of %s." % [int(summary["season"]), champ_name]]
		ts.closed.connect(show_summary)
		_open(ts)
	else:
		show_summary.call()


func _summary_panel(s: Dictionary) -> Control:
	var c := _c()
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	var bg := ColorRect.new()
	bg.color = Color(UITheme.BG, 0.97)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(bg)
	var cc := CenterContainer.new()
	cc.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(cc)
	var p := PanelContainer.new()
	p.custom_minimum_size = Vector2(1300, 0)
	cc.add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	p.add_child(v)
	v.add_child(UITheme.screen_title("End of season %d" % int(s["season"]), "%d/%02d" % [int(s["year"]), (int(s["year"]) + 1) % 100]))
	v.add_child(UITheme.display("FINISHED %s OF %d" % [Tournament._ordinal(int(s["position"])).to_upper(), int(s["teams"])], 48, UITheme.ACCENT, 800))
	v.add_child(UITheme.label("Champions: %s" % c.db.team(str(s["champion"])).get("name", s["champion"]), 20))
	for o: Dictionary in s["objectives"]:
		v.add_child(UITheme.label(("✔  " if o["met"] else "✘  ") + str(o["text"]), 20, UITheme.ACCENT if o["met"] else UITheme.WARN))
	v.add_child(UITheme.label("Prize money: %s · board confidence %d%%" % [Career.money(int(s["prize"])), int(s["confidence"])], 20))
	var ts: Dictionary = s.get("top_scorer", {})
	if not ts.is_empty():
		v.add_child(UITheme.label("League golden boot: %s (%d goals)" % [ts.get("name", ""), int(ts.get("goals", 0))], 19))
	var dev: Array = s.get("development", [])
	if not dev.is_empty():
		var parts := []
		for d in dev.slice(0, 6):
			parts.append("%s %+d (%d)" % [d["name"], int(d["change"]), int(d["overall"])])
		var dl := UITheme.label("Development this season: " + ", ".join(parts), 18, UITheme.TEXT_DIM)
		dl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(dl)
	if not (s.get("retired", []) as Array).is_empty():
		v.add_child(UITheme.label("Retired: " + ", ".join(s["retired"]), 18, UITheme.TEXT_DIM))
	if not (s.get("departures", []) as Array).is_empty():
		v.add_child(UITheme.label("Contracts expired: " + ", ".join(s["departures"]), 18, UITheme.TEXT_DIM))
	if c.sacked:
		v.add_child(UITheme.display("YOU HAVE BEEN DISMISSED", 40, UITheme.DANGER, 800))
	else:
		v.add_child(UITheme.label("Season %d begins: new objectives, %d youth prospects, transfer window open." % [c.season, c.youth.size()], 20, UITheme.ACCENT2))
	var b := UITheme.button("CONTINUE", func() -> void:
		_close_overlay()
		_tab = 0
		_rebuild(), 300, true)
	v.add_child(b)
	root.set_meta("focus", b)
	return root


func _edit_lineup() -> void:
	var c := _c()
	c.cover_injuries()
	var host := Control.new()
	host.set_anchors_preset(Control.PRESET_FULL_RECT)
	var dim := ColorRect.new()
	dim.color = Color(UITheme.BG, 0.94)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	host.add_child(dim)
	var cc := CenterContainer.new()
	cc.set_anchors_preset(Control.PRESET_FULL_RECT)
	host.add_child(cc)
	var sq := SquadScreen.new()
	sq.external_db = c.db
	sq.locked_team = c.club
	sq.closed.connect(func() -> void:
		_close_overlay()
		_rebuild())
	cc.add_child(sq)
	host.set_meta("focus", sq)
	_open(host)


func _open(o: Control) -> void:
	if _overlay != null:
		_overlay.queue_free()
	_overlay = o
	add_child(o)
	var f: Variant = o.get_meta("focus") if o.has_meta("focus") else o
	if f != null and (f as Object).has_method("focus_first"):
		(f as Object).call_deferred("focus_first")
	elif f is Control:
		(f as Control).call_deferred("grab_focus")


func _close_overlay() -> void:
	if _overlay != null:
		_overlay.queue_free()
		_overlay = null
	focus_first()


func _open_slots(allow_save: bool) -> void:
	var sp := SaveSlotsPanel.new()
	sp.kind = "career"
	sp.title = "Career saves"
	sp.allow_save = allow_save and _c() != null
	sp.closed.connect(_close_overlay)
	sp.load_requested.connect(func(n: int) -> void:
		var loaded := Career.load_slot(n)
		if loaded == null:
			sp.set_status("That save could not be loaded.")
			return
		SceneRouter.career = loaded
		_msg = "Loaded %s." % ("the autosave" if n == 0 else "slot %d" % n)
		_close_overlay()
		_rebuild())
	sp.save_requested.connect(func(n: int) -> void:
		if bot:
			sp.set_status("Automated run: not saved.")
			return
		var err := _c().save_slot(n)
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
