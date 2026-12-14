class_name SaveSlotsPanel
extends Control
## Save / load slots of one mode (SaveStore): the autosave plus three manual
## slots. Shows each slot's label, date and state (empty, ok, recovered from
## backup, damaged). LOAD / SAVE HERE / DELETE (DELETE asks for a second press).

signal closed
signal load_requested(n: int)
signal save_requested(n: int)

var kind := "career"
var allow_save := true
var allow_load := true
var title := "Save / Load"
var _rows: VBoxContainer
var _status: Label
var _armed_delete := -1
var _first: Control


func _ready() -> void:
	theme = UITheme.get_theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var bg := ColorRect.new()
	bg.color = Color(UITheme.BG, 0.95)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var cc := CenterContainer.new()
	cc.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(cc)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(1240, 0)
	cc.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 16)
	panel.add_child(v)
	v.add_child(UITheme.screen_title(title, "%s saves · autosave + %d slots" % [kind.capitalize(), SaveStore.MANUAL_SLOTS]))
	_rows = VBoxContainer.new()
	_rows.add_theme_constant_override("separation", 10)
	v.add_child(_rows)
	_status = UITheme.label("", 17, UITheme.ACCENT2)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_status)
	var foot := HBoxContainer.new()
	v.add_child(foot)
	foot.add_child(UITheme.button("BACK", back, 220))
	_refresh()


func focus_first() -> void:
	if _first != null:
		_first.grab_focus()


func back() -> void:
	closed.emit()


func set_status(t: String) -> void:
	_status.text = t
	_refresh()


func _refresh() -> void:
	for c in _rows.get_children():
		c.queue_free()
	_first = null
	for info: Dictionary in SaveStore.list(kind):
		var n := int(info["n"])
		var row := PanelContainer.new()
		var st := str(info["state"])
		row.add_theme_stylebox_override("panel", UITheme.box(Color(1, 1, 1, 0.04), 6, 1, Color(UITheme.DANGER, 0.6) if st == "corrupt" else Color(1, 1, 1, 0.08)))
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 16)
		row.add_child(h)
		var name_l := UITheme.display("AUTOSAVE" if n == 0 else "SLOT %d" % n, 28, UITheme.ACCENT if n == 0 else UITheme.TEXT, 700)
		name_l.custom_minimum_size = Vector2(190, 0)
		h.add_child(name_l)
		var info_v := VBoxContainer.new()
		info_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(info_v)
		var main := "Empty"
		var sub := ""
		match st:
			"ok":
				main = str(info["label"])
				sub = "Saved " + str(info["saved_at"]).replace("T", " ")
			"recovered":
				main = str(info["label"])
				sub = "Recovered from the backup copy (the newer file was damaged) · " + str(info["saved_at"]).replace("T", " ")
			"corrupt":
				main = "Damaged save — cannot be loaded"
				sub = str(info["label"])
		var ml := UITheme.label(main, 20, UITheme.TEXT if st != "empty" else UITheme.TEXT_DIM, 600)
		ml.clip_text = true
		ml.custom_minimum_size = Vector2(560, 0)
		info_v.add_child(ml)
		var sl := UITheme.caption(sub, 14, UITheme.WARN if st in ["recovered", "corrupt"] else UITheme.TEXT_DIM)
		info_v.add_child(sl)
		if allow_load and st in ["ok", "recovered"]:
			var lb := UITheme.button("LOAD", func() -> void: load_requested.emit(n), 150, true)
			h.add_child(lb)
			if _first == null:
				_first = lb
		if allow_save and n > 0:
			var sb := UITheme.button("SAVE HERE", func() -> void: save_requested.emit(n), 190)
			h.add_child(sb)
			if _first == null:
				_first = sb
		if st != "empty":
			var del := UITheme.button("CONFIRM" if _armed_delete == n else "DELETE", func() -> void: _delete(n), 160)
			h.add_child(del)
		_rows.add_child(row)


func _delete(n: int) -> void:
	if _armed_delete != n:
		_armed_delete = n
		_status.text = "Press CONFIRM to delete %s permanently." % ("the autosave" if n == 0 else "slot %d" % n)
		_refresh()
		return
	_armed_delete = -1
	if DebugCapture.bot:
		_status.text = "Automated run: nothing deleted."
		return
	SaveStore.remove(SaveStore.slot_name(kind, n))
	_status.text = "Deleted."
	_refresh()
