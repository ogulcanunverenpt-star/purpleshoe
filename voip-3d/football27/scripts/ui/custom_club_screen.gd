class_name CustomClubScreen
extends Control
## Custom Club: design an original club — name, short name, home / away /
## goalkeeper colours and shirt pattern, crest shape, squad strength,
## formation and tactics, home stadium (name, architectural style, capacity)
## and the league it joins. CREATE generates a 23-player squad and saves the
## club into the user database, so it appears in Kick Off, Tournament and
## Career. Existing custom clubs can be re-designed or deleted. Automated runs
## keep changes in memory only.

signal closed

var _spec := {}
var _editing := ""              # team id of the custom club being edited ("" = new)
var _fields := {}
var _kit_home: KitSwatch
var _kit_away: KitSwatch
var _crest: TeamCrest
var _status: Label
var _first: Control
var _body: VBoxContainer
var _armed_delete := false
var _leagues: Array = []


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
		m.add_theme_constant_override("margin_" + s, 90)
	m.add_theme_constant_override("margin_top", 46)
	m.add_theme_constant_override("margin_bottom", 36)
	add_child(m)
	_body = VBoxContainer.new()
	_body.add_theme_constant_override("separation", 14)
	m.add_child(_body)
	var db := FootballDB.shared()
	for cid in db.competitions:
		if str(db.competitions[cid].get("type", "")) == "league":
			_leagues.append(str(cid))
	_spec = CustomClub.default_spec(db)
	_build()


func focus_first() -> void:
	if _first != null:
		_first.grab_focus()


func back() -> void:
	closed.emit()


func _colour_names() -> Array:
	return CustomClub.PALETTE.map(func(p: Array) -> String: return str(p[0]))


func _colour_index(hex: String) -> int:
	for i in CustomClub.PALETTE.size():
		if Color.html(CustomClub.PALETTE[i][1]).is_equal_approx(Color.html(hex)):
			return i
	return 0


func _build() -> void:
	for c in _body.get_children():
		c.queue_free()
	_fields.clear()
	var db := FootballDB.shared()
	_body.add_child(UITheme.screen_title("Custom Club", "Team management · %s" % ("Edit %s" % db.team(_editing).get("name", "") if _editing != "" else "New club")))
	# Existing custom clubs.
	var customs := CustomClub.custom_ids(db)
	var pick_row := HBoxContainer.new()
	pick_row.add_theme_constant_override("separation", 16)
	_body.add_child(pick_row)
	var opts := ["New club"] + customs.map(func(id: String) -> String: return "Edit: " + str(db.team(id).get("name", id)))
	var pick := UISelector.make(opts, customs.find(_editing) + 1, 560)
	pick.changed.connect(func(i: int) -> void:
		_editing = "" if i == 0 else str(customs[i - 1])
		_spec = CustomClub.default_spec(db) if _editing == "" else CustomClub.spec_of(db, _editing)
		_armed_delete = false
		_build())
	pick_row.add_child(pick)
	pick_row.add_child(UITheme.caption("%d custom club%s saved" % [customs.size(), "" if customs.size() == 1 else "s"], 16))
	_first = pick
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 40)
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body.add_child(row)
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 28)
	grid.add_theme_constant_override("v_separation", 10)
	row.add_child(grid)
	_text(grid, "name", "Club name", 28)
	_text(grid, "short", "Short name (2–4)", 4)
	_text(grid, "stadium_name", "Stadium name", 28)
	var cols := _colour_names()
	_sel(grid, "primary", "Home shirt", cols, _colour_index(str(_spec["primary"])), true)
	_sel(grid, "secondary", "Home second colour", cols, _colour_index(str(_spec["secondary"])), true)
	_sel(grid, "shorts", "Home shorts", cols, _colour_index(str(_spec["shorts"])), true)
	_sel(grid, "pattern", "Shirt pattern", CustomClub.PATTERNS, int(_spec["pattern"]), false)
	_sel(grid, "away_primary", "Away shirt", cols, _colour_index(str(_spec["away_primary"])), true)
	_sel(grid, "away_secondary", "Away second colour", cols, _colour_index(str(_spec["away_secondary"])), true)
	_sel(grid, "keeper", "Goalkeeper kit", cols, _colour_index(str(_spec["keeper"])), true)
	_sel(grid, "crest_shape", "Crest shape", CustomClub.SHAPES.map(func(s: String) -> String: return s.capitalize()), CustomClub.SHAPES.find(str(_spec["crest_shape"])), false)
	var levels := CustomClub.LEVELS.map(func(l: Array) -> String: return "%s (about %d)" % [l[0], int(l[1])])
	_sel(grid, "level", "Squad strength", levels, int(_spec["level"]), false)
	_sel(grid, "formation", "Formation", Formation.IDS.filter(func(f: String) -> bool: return f != "5v5"), maxi(0, Formation.IDS.find(str(_spec["formation"]))), false)
	_sel(grid, "tactics", "Tactics", TeamTactics.PRESETS, maxi(0, TeamTactics.PRESETS.find(str(_spec["tactics"]))), false)
	_sel(grid, "stadium_style", "Stadium style", StadiumStyle.display_names(), maxi(0, StadiumStyle.IDS.find(str(_spec["stadium_style"]))), false)
	var caps := []
	for c in range(10000, CustomClub.MAX_CAPACITY + 1, 5000):
		caps.append("%d seats" % c)
	_sel(grid, "capacity", "Capacity", caps, clampi((int(_spec["capacity"]) - 10000) / 5000, 0, caps.size() - 1), false)
	_sel(grid, "league", "League", _leagues.map(func(id: String) -> String: return str(db.competitions[id].get("name", id))), maxi(0, _leagues.find(str(_spec["league"]))), false)
	if _editing != "":
		for k in ["level", "league"]:
			(_fields[k] as Control).process_mode = Control.PROCESS_MODE_DISABLED
	# Preview
	var pv := VBoxContainer.new()
	pv.add_theme_constant_override("separation", 14)
	pv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(pv)
	pv.add_child(UITheme.caption("Preview", 16, UITheme.ACCENT))
	var kp := PanelContainer.new()
	kp.add_theme_stylebox_override("panel", UITheme.box(Color(0.55, 0.6, 0.62), 8))
	kp.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	pv.add_child(kp)
	var kits := HBoxContainer.new()
	kits.add_theme_constant_override("separation", 22)
	kp.add_child(kits)
	_crest = TeamCrest.make({}, 150)
	kits.add_child(_crest)
	_kit_home = KitSwatch.make({}, Vector2(130, 152))
	kits.add_child(_kit_home)
	_kit_away = KitSwatch.make({}, Vector2(130, 152))
	kits.add_child(_kit_away)
	var note := UITheme.label("The squad is 23 newly generated fictional players at the chosen strength (internal ratings). The club joins the league for Tournament and Career and appears in Kick Off. Strength and league are fixed once the club exists; develop the stadium here or in Career.", 17, UITheme.TEXT_DIM)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.custom_minimum_size = Vector2(460, 0)
	pv.add_child(note)
	_status = UITheme.label("", 18, UITheme.ACCENT2, 600)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.custom_minimum_size = Vector2(460, 0)
	pv.add_child(_status)
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 16)
	_body.add_child(foot)
	foot.add_child(UITheme.button("BACK", back, 200))
	if _editing != "":
		foot.add_child(UITheme.button("CONFIRM DELETE" if _armed_delete else "DELETE CLUB", _delete, 300))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(sp)
	foot.add_child(UITheme.button("SAVE CHANGES" if _editing != "" else "CREATE CLUB", _create, 340, true))
	_refresh_preview()


func _text(grid: GridContainer, key: String, title: String, max_len: int) -> void:
	var v := VBoxContainer.new()
	v.add_child(UITheme.caption(title, 15))
	var le := LineEdit.new()
	le.text = str(_spec.get(key, ""))
	le.max_length = max_len
	le.custom_minimum_size = Vector2(380, 48)
	le.add_theme_font_size_override("font_size", 22)
	le.text_changed.connect(func(t: String) -> void:
		_spec[key] = t
		_refresh_preview())
	v.add_child(le)
	grid.add_child(v)
	_fields[key] = le


func _sel(grid: GridContainer, key: String, title: String, items: Array, idx: int, colour: bool) -> void:
	var v := VBoxContainer.new()
	v.add_child(UITheme.caption(title, 15))
	var s := UISelector.make(items, idx, 380)
	s.changed.connect(func(i: int) -> void:
		_apply(key, i, colour)
		_refresh_preview())
	v.add_child(s)
	grid.add_child(v)
	_fields[key] = s


func _apply(key: String, i: int, colour: bool) -> void:
	if colour:
		_spec[key] = CustomClub.PALETTE[i][1]
		return
	match key:
		"pattern", "level":
			_spec[key] = i
		"crest_shape":
			_spec[key] = CustomClub.SHAPES[i]
		"formation":
			_spec[key] = Formation.IDS.filter(func(f: String) -> bool: return f != "5v5")[i]
		"tactics":
			_spec[key] = TeamTactics.PRESETS[i]
		"stadium_style":
			_spec[key] = StadiumStyle.IDS[i]
		"capacity":
			_spec[key] = 10000 + 5000 * i
		"league":
			_spec[key] = _leagues[i]


func _refresh_preview() -> void:
	var k := CustomClub.kit_of(_spec)
	_crest.set_crest(k["crest"])
	_kit_home.set_kit(k["home"])
	var away: Dictionary = k["away"].duplicate()
	away["trim"] = away.get("secondary", "#ffffff")
	away["socks"] = away.get("primary", "#ffffff")
	_kit_away.set_kit(away)


func _create() -> void:
	var db := FootballDB.shared().duplicate_db()
	var errs := CustomClub.validate_spec(db, _spec, _editing)
	if not errs.is_empty():
		_status.text = "  ".join(errs)
		_status.add_theme_color_override("font_color", UITheme.WARN)
		return
	var tid := _editing
	if _editing == "":
		_spec["seed"] = int(Time.get_unix_time_from_system()) % 100000 if not DebugCapture.bot else 7
		tid = CustomClub.create(db, _spec)
	else:
		CustomClub.update(db, _editing, _spec)
	var verr := db.validate()
	if not verr.is_empty():
		_status.text = "Not saved: %s" % "; ".join(verr.slice(0, 2))
		return
	var msg := _store(db)
	_editing = tid
	_spec = CustomClub.spec_of(FootballDB.shared(), tid)
	_build()
	_status.text = msg
	DebugCapture.log_event("custom club saved: %s (%s), rated %d" % [db.team(tid)["name"], tid, db.team_rating(tid)])


## Saves the database (user copy) and makes it the shared one.
func _store(db: FootballDB) -> String:
	if DebugCapture.bot:
		FootballDB.reset_shared(db)
		return "Automated run: kept in memory only (not written to disk)."
	var err := db.save_dir(FootballDB.USER_DIR)
	if err != OK:
		return "Save failed: %s" % error_string(err)
	db.source_dir = FootballDB.USER_DIR
	FootballDB.reset_shared(db)
	return "Saved. %s is ready in Kick Off, Tournament and Career." % db.team(_editing if _editing != "" else CustomClub.custom_ids(db)[-1]).get("name", "")


func _delete() -> void:
	if not _armed_delete:
		_armed_delete = true
		_build()
		_status.text = "Press CONFIRM DELETE to remove %s and its players permanently." % FootballDB.shared().team(_editing).get("name", "")
		return
	var db := FootballDB.shared().duplicate_db()
	CustomClub.remove(db, _editing)
	var msg := _store(db)
	_editing = ""
	_armed_delete = false
	_spec = CustomClub.default_spec(db)
	_build()
	_status.text = "Club deleted. " + msg
