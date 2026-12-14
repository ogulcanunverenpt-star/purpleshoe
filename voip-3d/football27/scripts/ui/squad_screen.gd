class_name SquadScreen
extends PanelContainer
## Squad management on a working copy of the football database:
## starting XI / bench / reserves (swap), formation, tactics, captain and
## set-piece takers, player details, shirt number and short name, transfers
## and free agents, save / revert, CSV export and import.

signal closed

const FREE := "__free"
const IMPORT_DIR := "user://import"
const EXPORT_DIR := "user://export"

var db: FootballDB
## Career mode: edit this database in place (the career's own copy), one
## team only; transfers happen in the career's market, files are hidden.
var external_db: FootballDB = null
var locked_team := ""
var dirty := false
var team_id := ""
var _teams: Array = []
var _rows: Array = []          # player id per list row ("" for headings)
var _selected := ""
var _swap_from := ""

var _team_opt: OptionButton
var _formation_opt: OptionButton
var _tactics_opt: OptionButton
var _rating: Label
var _list: ItemList
var _detail: RichTextLabel
var _role_opts := {}           # role -> OptionButton
var _role_ids: Array = []
var _known: LineEdit
var _number: SpinBox
var _transfer_opt: OptionButton
var _transfer_ids: Array = []
var _swap_btn: Button
var _status: Label
var _comp: Label


func _ready() -> void:
	theme = UITheme.get_theme()
	add_theme_stylebox_override("panel", UITheme.box(UITheme.PANEL, 16, 1, Color(1, 1, 1, 0.08)))
	custom_minimum_size = Vector2(1800, 0)
	db = external_db if external_db != null else FootballDB.shared().duplicate_db()
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	add_child(v)
	# --- header
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 14)
	v.add_child(head)
	var title := UITheme.label("SQUADS", 40, UITheme.TEXT, 900)
	title.add_theme_font_override("font", UITheme.display_font())
	title.custom_minimum_size = Vector2(200, 0)
	head.add_child(title)
	_team_opt = _opt(head, 520)
	_team_opt.item_selected.connect(func(i: int) -> void: _select_team(_teams[i]))
	_formation_opt = _opt(head, 170)
	for f in Formation.IDS:
		_formation_opt.add_item(f)
	_formation_opt.item_selected.connect(func(i: int) -> void:
		db.teams[team_id]["formation"] = Formation.IDS[i]
		_changed("Formation set to %s — press AUTO-PICK XI to refit the line-up." % Formation.IDS[i]))
	_tactics_opt = _opt(head, 250)
	for t in TeamTactics.PRESETS:
		_tactics_opt.add_item(t)
	_tactics_opt.item_selected.connect(func(i: int) -> void:
		db.teams[team_id]["tactics"] = TeamTactics.PRESETS[i]
		_changed("Tactics set to %s." % TeamTactics.PRESETS[i]))
	_rating = UITheme.label("", 20, UITheme.ACCENT, 700)
	head.add_child(_rating)
	# --- body
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 18)
	v.add_child(body)
	var left := VBoxContainer.new()
	left.add_theme_constant_override("separation", 8)
	body.add_child(left)
	_list = ItemList.new()
	_list.custom_minimum_size = Vector2(640, 600)
	_list.add_theme_font_override("font", HUD._mono())
	_list.add_theme_font_size_override("font_size", 18)
	_list.item_selected.connect(func(i: int) -> void:
		if _rows[i] != "":
			_show_player(_rows[i]))
	left.add_child(_list)
	var lb := HBoxContainer.new()
	lb.add_theme_constant_override("separation", 10)
	left.add_child(lb)
	_swap_btn = _button(lb, "SWAP", _on_swap, 200)
	_button(lb, "AUTO-PICK XI", func() -> void:
		if team_id == FREE:
			return
		db.auto_pick(team_id)
		_changed("Best XI picked for %s." % db.teams[team_id]["formation"]), 220)
	_button(lb, "VIEW IN 3D", _view_3d, 200)
	_detail = RichTextLabel.new()
	_detail.bbcode_enabled = true
	_detail.custom_minimum_size = Vector2(620, 650)
	_detail.add_theme_font_size_override("normal_font_size", 17)
	_detail.add_theme_font_size_override("bold_font_size", 17)
	_detail.add_theme_font_override("mono_font", HUD._mono())
	body.add_child(_detail)
	var right := VBoxContainer.new()
	right.add_theme_constant_override("separation", 8)
	right.custom_minimum_size = Vector2(450, 0)
	body.add_child(right)
	right.add_child(UITheme.label("TEAM ROLES", 20, UITheme.TEXT_DIM, 700))
	for role in [["captain", "Captain"], ["penalty", "Penalties"], ["free_kick", "Free kicks"], ["corner", "Corners"]]:
		var h := HBoxContainer.new()
		right.add_child(h)
		var l := UITheme.label(role[1], 18, UITheme.TEXT, 500)
		l.custom_minimum_size = Vector2(130, 0)
		h.add_child(l)
		var ob := _opt(h, 310)
		var key: String = role[0]
		ob.item_selected.connect(func(i: int) -> void: _set_role(key, _role_ids[i]))
		_role_opts[key] = ob
	right.add_child(UITheme.label("SELECTED PLAYER", 20, UITheme.TEXT_DIM, 700))
	var h2 := HBoxContainer.new()
	right.add_child(h2)
	h2.add_child(UITheme.label("Short name", 18))
	_known = LineEdit.new()
	_known.custom_minimum_size = Vector2(300, 40)
	_known.placeholder_text = "(full name)"
	h2.add_child(_known)
	var h3 := HBoxContainer.new()
	right.add_child(h3)
	h3.add_child(UITheme.label("Shirt number", 18))
	_number = SpinBox.new()
	_number.min_value = 1
	_number.max_value = 99
	h3.add_child(_number)
	_button(h3, "APPLY", _apply_player, 140)
	var tl := UITheme.label("TRANSFER", 20, UITheme.TEXT_DIM, 700)
	right.add_child(tl)
	_transfer_opt = _opt(right, 440)
	var tb := _button(right, "TRANSFER SELECTED PLAYER", _transfer, 440)
	if locked_team != "":
		for c: Control in [tl, _transfer_opt, tb]:
			c.visible = false
	_comp = UITheme.label("", 15, UITheme.TEXT_DIM)
	_comp.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_comp.custom_minimum_size = Vector2(440, 0)
	right.add_child(_comp)
	# --- footer
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 10)
	v.add_child(foot)
	if locked_team == "":
		_button(foot, "SAVE CHANGES", _save, 230)
		_button(foot, "REVERT TO SHIPPED DATA", _revert, 320)
		_button(foot, "EXPORT CSV", _export, 200)
		_button(foot, "IMPORT CSV", _import, 200)
	_button(foot, "DONE" if locked_team != "" else "BACK", func() -> void: closed.emit(), 160)
	_status = UITheme.label("", 17, UITheme.ACCENT2)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(_status)
	_fill_teams()
	_select_team(_teams[0])
	_status.text = "Ratings are internal FOOTBALL 27 ratings (not official). All shipped teams and players are fictional."
	if locked_team != "":
		_status.text = "Career squad: line-up, formation, tactics and roles apply to your next match. Buy and sell in TRANSFERS."


func focus_first() -> void:
	_team_opt.grab_focus()


func _opt(parent: Control, w: float) -> OptionButton:
	var ob := OptionButton.new()
	ob.custom_minimum_size = Vector2(w, 44)
	ob.clip_text = true
	parent.add_child(ob)
	return ob


func _button(parent: Control, text: String, cb: Callable, w: float) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(w, 48)
	b.pressed.connect(func() -> void:
		AudioBank.play("ui_click", -6.0)
		cb.call())
	parent.add_child(b)
	return b


# ------------------------------------------------------------------ teams
func _fill_teams() -> void:
	_teams.clear()
	_team_opt.clear()
	for tid in ([locked_team] if locked_team != "" else db.team_order):
		var t: Dictionary = db.teams[tid]
		var grp := str(db.competitions.get(str(t.get("league", "")), {}).get("name", "National teams" if t.get("kind") == "national" else "Other"))
		_team_opt.add_item("%s — %s" % [t["name"], grp])
		_teams.append(tid)
	if locked_team == "":
		_team_opt.add_item("Free agents (%d)" % db.free_agents().size())
		_teams.append(FREE)
	_transfer_opt.clear()
	_transfer_ids.clear()
	for tid in db.clubs():
		_transfer_opt.add_item("to %s" % db.teams[tid]["name"])
		_transfer_ids.append(tid)
	_transfer_opt.add_item("release (free agent)")
	_transfer_ids.append("")
	var lines := PackedStringArray(["COMPETITIONS (playable as leagues in TOURNAMENT):"])
	for cid in db.competitions:
		var c: Dictionary = db.competitions[cid]
		lines.append("· %s, %s, %d teams" % [c["name"], c.get("season", ""), (c.get("teams", []) as Array).size()])
	lines.append("Database: %s · season %s · %s" % [db.meta.get("database_version", "?"), db.meta.get("season", "?"),
		"your edited copy" if db.source_dir == FootballDB.USER_DIR else "shipped data"])
	_comp.text = "\n".join(lines)


func _select_team(tid: String) -> void:
	team_id = tid
	_team_opt.select(_teams.find(tid))
	_swap_from = ""
	_swap_btn.text = "SWAP"
	var club := tid != FREE
	_formation_opt.disabled = not club
	_tactics_opt.disabled = not club
	for k in _role_opts:
		(_role_opts[k] as OptionButton).disabled = not club
	if club:
		var t: Dictionary = db.teams[tid]
		_formation_opt.select(Formation.IDS.find(str(t["formation"])))
		_tactics_opt.select(TeamTactics.PRESETS.find(str(t["tactics"])))
	_refresh()


func _refresh() -> void:
	var keep := _selected
	_list.clear()
	_rows.clear()
	if team_id == FREE:
		_heading("FREE AGENTS")
		for id in db.free_agents():
			_player_row(id, "")
		_rating.text = ""
	else:
		var f := Formation.create(str(db.teams[team_id]["formation"]))
		_heading("STARTING XI")
		var xi: Array = db.squad_part(team_id, "starting")
		for i in xi.size():
			_player_row(str(xi[i]), f.role(i))
		_heading("BENCH")
		for id in db.squad_part(team_id, "bench"):
			_player_row(str(id), "SUB")
		_heading("RESERVES")
		for id in db.squad_part(team_id, "reserves"):
			_player_row(str(id), "RES")
		_rating.text = "XI rating %d · squad %d" % [db.team_rating(team_id), db.squad_ids(team_id).size()]
		_fill_roles()
	var idx := _rows.find(keep) if keep != "" else -1
	if idx < 0:
		idx = _rows.find(_first_player())
	if idx >= 0:
		_list.select(idx)
		_show_player(_rows[idx])
	else:
		_detail.text = ""
		_selected = ""


func _first_player() -> String:
	for r in _rows:
		if r != "":
			return r
	return ""


func _heading(text: String) -> void:
	var i := _list.add_item("── %s ──" % text)
	_list.set_item_selectable(i, false)
	_list.set_item_custom_fg_color(i, UITheme.ACCENT)
	_rows.append("")


func _player_row(id: String, role: String) -> void:
	var r := db.player(id)
	var mark := "⇄ " if id == _swap_from else ""
	var tags := ""
	if team_id != FREE:
		var t: Dictionary = db.teams[team_id]
		if t.get("captain", "") == id:
			tags += " (C)"
	var fit := db.fit(r, role) if role.length() <= 3 and role != "SUB" and role != "RES" and role != "" else r.overall
	var i := _list.add_item("%s%-4s %2d  %-22s %-7s %2d %s%s" % [mark, role, r.shirt_number, r.display_name().left(22),
		"/".join(r.positions).left(7), fit, "!" if fit < r.overall - 2 else " ", tags])
	_list.set_item_custom_fg_color(i, _rating_color(fit))
	_rows.append(id)


static func _rating_color(v: int) -> Color:
	if v >= 80:
		return Color(0.55, 1.0, 0.45)
	if v >= 70:
		return Color(0.95, 0.95, 0.6)
	if v >= 60:
		return Color(0.95, 0.75, 0.45)
	return Color(0.95, 0.5, 0.45)


func _fill_roles() -> void:
	_role_ids = db.squad_part(team_id, "starting") + db.squad_part(team_id, "bench")
	var t: Dictionary = db.teams[team_id]
	for key in _role_opts:
		var ob: OptionButton = _role_opts[key]
		ob.clear()
		for id in _role_ids:
			ob.add_item(db.player(str(id)).display_name())
		var cur := str(t.get("captain", "")) if key == "captain" else str(t.get("takers", {}).get(key, ""))
		ob.select(_role_ids.find(cur))


func _set_role(key: String, id: String) -> void:
	var t: Dictionary = db.teams[team_id]
	if key == "captain":
		t["captain"] = id
	else:
		t["takers"][key] = id
	_changed("%s: %s." % [key.replace("_", " ").capitalize(), db.player(id).display_name()])


# ------------------------------------------------------------------ player
func _show_player(id: String) -> void:
	_selected = id
	var r := db.player(id)
	_known.text = r.known_as
	_number.value = r.shirt_number
	var nat: Dictionary = db.nations.get(r.nationality, {})
	var club_name := str(db.team(r.club_id).get("name", "free agent"))
	var t := PackedStringArray()
	t.append("[font_size=28][b]%s[/b][/font_size]   #%d   [color=#9aa6c0]%s[/color]" % [r.full_name(), r.shirt_number, id])
	t.append("%s · %s · age %d (born %s)" % [club_name, nat.get("name", r.nationality), r.age(db.reference_date()), r.date_of_birth])
	t.append("Positions: [b]%s[/b]%s · %d cm · %d kg · %s foot · weak foot %s" % [r.primary_position(),
		(" (also %s)" % ", ".join(r.positions.slice(1))) if r.positions.size() > 1 else "", r.height_cm, r.weight_kg, r.preferred_foot,
		"★".repeat(r.weak_foot) + "☆".repeat(5 - r.weak_foot)])
	t.append("[font_size=24]Overall [b][color=#%s]%d[/color][/b]   Potential [b]%d[/b][/font_size]" % [_rating_color(r.overall).to_html(false), r.overall, r.potential])
	t.append("[color=#9aa6c0]%s · data: %s[/color]" % ["Internal FOOTBALL 27 rating — not an official rating" if r.rating_source == "internal" else "Ratings from source '%s'" % r.rating_source, r.data_source])
	t.append("")
	var groups := [
		["PACE", ["acceleration", "sprint_speed"]],
		["SHOOTING", ["finishing", "shot_power", "long_shots", "curve"]],
		["PASSING", ["short_passing", "long_passing", "crossing"]],
		["DRIBBLING", ["ball_control", "dribbling", "agility", "balance"]],
		["DEFENDING", ["tackling", "marking", "interceptions", "positioning"]],
		["PHYSICAL", ["strength", "stamina", "jumping", "heading"]],
		["MENTAL", ["composure", "reactions"]],
		["GOALKEEPING", ["gk_diving", "gk_handling", "gk_reflexes", "gk_positioning", "gk_kicking"]],
	]
	t.append("[table=7]")
	for g in groups:
		var keys: Array = g[1]
		for i in range(0, keys.size(), 3):
			t.append("[cell][color=#c8ff3d][b]%s[/b][/color]   [/cell]" % (g[0] if i == 0 else ""))
			for j in 3:
				if i + j < keys.size():
					var k: String = keys[i + j]
					var val := r.attr(k)
					t.append("[cell]%s [/cell][cell][b][color=#%s]%d[/color][/b]   [/cell]" % [k.replace("gk_", "").replace("_", " ").capitalize(), _rating_color(val).to_html(false), val])
				else:
					t.append("[cell][/cell][cell][/cell]")
	t.append("[/table]")
	_detail.text = "\n".join(t)


func _apply_player() -> void:
	if _selected == "":
		return
	var r := db.player(_selected)
	var n := int(_number.value)
	if r.club_id != "":
		for id in db.squad_ids(r.club_id):
			if id != _selected and db.player(id).shirt_number == n:
				_status.text = "Number %d is already worn by %s." % [n, db.player(id).display_name()]
				return
	r.shirt_number = n
	r.known_as = _known.text.strip_edges()
	_changed("%s updated." % r.display_name())


func _on_swap() -> void:
	if team_id == FREE or _selected == "":
		return
	if _swap_from == "":
		_swap_from = _selected
		_swap_btn.text = "SWAP WITH…"
		_status.text = "Select the player to swap %s with, then press SWAP again." % db.player(_selected).display_name()
		_refresh()
		return
	var a := _swap_from
	_swap_from = ""
	_swap_btn.text = "SWAP"
	if a == _selected:
		_refresh()
		return
	if db.swap(team_id, a, _selected):
		var xi: Array = db.squad_part(team_id, "starting")
		if xi.size() > 0 and not db.player(str(xi[0])).is_keeper():
			db.swap(team_id, a, _selected)   # undo: the first XI slot must be a goalkeeper
			_status.text = "The goalkeeper slot must hold a goalkeeper."
			_refresh()
			return
		_changed("Swapped %s and %s." % [db.player(a).display_name(), db.player(_selected).display_name()])


func _transfer() -> void:
	if _selected == "" or _transfer_opt.selected < 0:
		return
	var to: String = _transfer_ids[_transfer_opt.selected]
	var pname := db.player(_selected).display_name()
	var err := db.transfer(_selected, to)
	if err != "":
		_status.text = "Transfer refused: %s." % err
		return
	var moved := _selected
	_fill_teams()
	_select_team(team_id)
	_changed("%s moved to %s." % [pname, db.team(to).get("name", "free agency")])
	if _rows.find(moved) < 0:
		_selected = ""


func _view_3d() -> void:
	if team_id == FREE or _selected == "":
		return
	if locked_team != "":
		_status.text = "The 3D viewer shows the shared database; open it from TEAM MANAGEMENT."
		return
	if dirty:
		_status.text = "Save your changes first — the 3D viewer shows the saved squads."
		return
	SceneRouter.goto_inspect(ClubLibrary.index_of(team_id), db.squad_ids(team_id).find(_selected))


# ------------------------------------------------------------------ files
func _changed(msg: String) -> void:
	dirty = locked_team == ""
	_status.text = msg + "  (unsaved)"
	_refresh()


func _save() -> void:
	var errs := db.validate()
	if not errs.is_empty():
		_status.text = "Not saved — %d problem(s): %s" % [errs.size(), "; ".join(errs.slice(0, 3))]
		return
	if DebugCapture.bot:
		_status.text = "Automated run: not saved."
		return
	var err := db.save_dir(FootballDB.USER_DIR)
	if err != OK:
		_status.text = "Save failed: %s" % error_string(err)
		return
	db.source_dir = FootballDB.USER_DIR
	FootballDB.reset_shared(db.duplicate_db())
	dirty = false
	_fill_teams()
	_status.text = "Saved to %s. Exhibition matches now use these squads." % ProjectSettings.globalize_path(FootballDB.USER_DIR)


func _revert() -> void:
	if DebugCapture.bot:
		return
	var n := DBCsv.delete_user_copy()
	FootballDB.reset_shared(null)
	db = FootballDB.shared().duplicate_db()
	dirty = false
	_fill_teams()
	_select_team(_teams[0])
	_status.text = "Back to the shipped database (%d edited file(s) removed)." % n


func _export() -> void:
	var err := DBCsv.export_csv(db, EXPORT_DIR)
	_status.text = "Exported CSV to %s (%s)." % [ProjectSettings.globalize_path(EXPORT_DIR), error_string(err)]


func _import() -> void:
	var dir := IMPORT_DIR
	if not DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(dir)):
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
		_status.text = "Put CSV files (same columns as EXPORT CSV, plus sources.csv) in %s and press IMPORT again." % ProjectSettings.globalize_path(dir)
		return
	var rep := DBCsv.import_dir(db, dir)
	var errs: PackedStringArray = rep["errors"]
	if not errs.is_empty():
		_status.text = "Import rejected — %d problem(s): %s" % [errs.size(), "; ".join(errs.slice(0, 3))]
		return
	db = rep["db"]
	_fill_teams()
	_select_team(team_id if db.teams.has(team_id) else _teams[0])
	_changed("Imported: %s." % "; ".join(PackedStringArray(rep["log"]).slice(-1)))
