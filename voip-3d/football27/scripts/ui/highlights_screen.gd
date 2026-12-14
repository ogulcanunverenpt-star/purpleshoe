class_name HighlightsScreen
extends Control
## Replay Theatre: saved match highlights (HighlightsStore). WATCH rebuilds the
## match scene (same teams, kits, stadium and conditions) and plays the clips;
## DELETE removes the file.

signal closed

var _body: VBoxContainer
var _first: Control
static var _auto_done := false


func _ready() -> void:
	theme = UITheme.get_theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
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
	_rebuild()
	# Test hook (bot runs only): watch the newest test file once.
	if DebugCapture.bot and DebugCapture.args.has("flow-test") and not _auto_done:
		_auto_done = true
		get_tree().create_timer(1.0).timeout.connect(func() -> void:
			DebugCapture.snap("theatre_list")
			for d in HighlightsStore.list():
				if str(d["path"]).contains("f27test"):
					DebugCapture.log_event("flow: theatre watch " + str(d["path"]))
					_watch(str(d["path"]))
					return)
	elif DebugCapture.bot and DebugCapture.args.has("flow-test"):
		get_tree().create_timer(1.0).timeout.connect(func() -> void:
			DebugCapture.snap("theatre_back")
			DebugCapture.log_event("flow: back in theatre list"))


func focus_first() -> void:
	if _first != null:
		_first.grab_focus()


func back() -> void:
	closed.emit()


func _rebuild() -> void:
	for c in _body.get_children():
		c.queue_free()
	_first = null
	_body.add_child(UITheme.screen_title("REPLAY THEATRE", "Main menu"))
	_body.add_child(UITheme.caption("Highlights are saved automatically at full-time: goals, big saves, woodwork and near misses. They replay in the original stadium with the original kits (players appear as the clubs' current squads).", 18))
	var files := HighlightsStore.list()
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_body.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 10)
	scroll.add_child(list)
	if files.is_empty():
		list.add_child(UITheme.label("No saved highlights yet — play a match to the final whistle.", 24, UITheme.TEXT_DIM))
	for d in files:
		list.add_child(_row(d))
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 16)
	var back_btn := UITheme.button("BACK", back, 220)
	foot.add_child(back_btn)
	_body.add_child(foot)
	if _first == null:
		_first = back_btn
	focus_first()


func _row(d: Dictionary) -> Control:
	var pc := PanelContainer.new()
	pc.add_theme_stylebox_override("panel", UITheme.panel_box(UITheme.PANEL_LIGHT))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 22)
	pc.add_child(h)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var sc: Array = d["score"]
	v.add_child(UITheme.label("%s  %d – %d  %s" % [str(d["home"]).to_upper(), int(sc[0]), int(sc[1]), str(d["away"]).to_upper()], 28, UITheme.TEXT, 700))
	var labels: Array = d["labels"]
	var shown := ", ".join(labels.slice(0, 5)) + (" …" if labels.size() > 5 else "")
	v.add_child(UITheme.caption("%s  ·  %d clips  ·  %s" % [str(d["date"]).replace("T", " ").left(16), int(d["clips"]), shown], 16))
	h.add_child(v)
	var path := str(d["path"])
	var watch := UITheme.button("WATCH", func() -> void: _watch(path), 170, true)
	h.add_child(watch)
	h.add_child(UITheme.button("DELETE", func() -> void:
		HighlightsStore.remove(path)
		_rebuild(), 150))
	if _first == null:
		_first = watch
	return pc


func _watch(path: String) -> void:
	var d := HighlightsStore.load_file(path)
	if d.is_empty():
		return
	var cfg: Dictionary = (d["config"] as Dictionary).duplicate()
	cfg["replay_file"] = path
	SceneRouter.loading = {"title": "Replay Theatre", "caption": "%s v %s" % [d["home"], d["away"]]}
	SceneRouter.goto_match(cfg)
