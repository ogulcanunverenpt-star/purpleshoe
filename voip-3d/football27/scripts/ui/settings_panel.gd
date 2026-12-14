class_name SettingsPanel
extends Control
## Full-screen tabbed settings. Every control writes GameSettings, applies at
## once and is saved to user://settings.cfg. Used by the main menu and the
## pause menu (same class).

signal closed

const TABS := [
	["display", "DISPLAY & GRAPHICS"],
	["audio", "AUDIO"],
	["camera", "CAMERA"],
	["gameplay", "GAMEPLAY"],
	["controls", "CONTROLS"],
	["gamepad", "GAMEPAD"],
	["access", "ACCESSIBILITY"],
]

var _tab := "display"
var _tab_buttons := {}
var _rows: VBoxContainer
var _page_title: Label
var _page_scroll: ScrollContainer
var _bindings: KeyBindingsPanel
var _main: Control
var _first_row: Control
var gs: Node


func _ready() -> void:
	gs = get_node("/root/GameSettings")
	theme = UITheme.get_theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var back := ColorRect.new()
	back.color = Color(UITheme.BG, 0.94)
	back.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(back)
	_main = MarginContainer.new()
	_main.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right"]:
		_main.add_theme_constant_override("margin_" + side, 96)
	_main.add_theme_constant_override("margin_top", 56)
	_main.add_theme_constant_override("margin_bottom", 40)
	add_child(_main)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 24)
	_main.add_child(v)
	v.add_child(UITheme.screen_title("Settings", "Options"))
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 40)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(body)
	var tabs := VBoxContainer.new()
	tabs.add_theme_constant_override("separation", 6)
	tabs.custom_minimum_size = Vector2(360, 0)
	body.add_child(tabs)
	for t in TABS:
		var b := Button.new()
		b.text = t[1]
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size = Vector2(360, 58)
		b.add_theme_font_size_override("font_size", 24)
		var id: String = t[0]
		b.pressed.connect(func() -> void:
			UITheme._click()
			_show_tab(id, true))
		b.focus_entered.connect(func() -> void: _show_tab(id, false))
		tabs.add_child(b)
		_tab_buttons[id] = b
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(panel)
	var pv := VBoxContainer.new()
	pv.add_theme_constant_override("separation", 12)
	panel.add_child(pv)
	_page_title = UITheme.display("", 36, UITheme.ACCENT, 700)
	pv.add_child(_page_title)
	_page_scroll = ScrollContainer.new()
	_page_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_page_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	pv.add_child(_page_scroll)
	_rows = VBoxContainer.new()
	_rows.add_theme_constant_override("separation", 6)
	_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_page_scroll.add_child(_rows)
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 24)
	v.add_child(foot)
	foot.add_child(UITheme.button("BACK", func() -> void: closed.emit(), 220))
	var hints := UITheme.hint_bar([["↑↓", "Choose"], ["←→", "Change"], ["ESC", "Back"]])
	hints.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hints.alignment = BoxContainer.ALIGNMENT_END
	foot.add_child(hints)
	var note := UITheme.label("Changes apply instantly and are saved automatically.", 17, UITheme.TEXT_DIM)
	foot.add_child(note)
	foot.move_child(note, 1)
	_bindings = KeyBindingsPanel.new()
	_bindings.visible = false
	_bindings.set_anchors_preset(Control.PRESET_CENTER)
	_bindings.closed.connect(func() -> void:
		_bindings.visible = false
		_main.visible = true
		_show_tab("controls", true))
	var cc := CenterContainer.new()
	cc.set_anchors_preset(Control.PRESET_FULL_RECT)
	cc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(cc)
	cc.add_child(_bindings)
	_show_tab("display", false)


func focus_first() -> void:
	(_tab_buttons[_tab] as Button).grab_focus()


func open_tab(id: String) -> void:
	_show_tab(id, false)
	(_tab_buttons[id] as Button).grab_focus()


func open_bindings() -> void:
	_main.visible = false
	_bindings.visible = true
	_bindings.focus_first()


func is_listening() -> bool:
	return _bindings.visible and _bindings.is_listening()


## Esc handling for the host: closes the bindings editor first.
func back() -> void:
	if _bindings.visible:
		_bindings.closed.emit()
	else:
		closed.emit()


func _show_tab(id: String, focus_rows: bool) -> void:
	_tab = id
	for k in _tab_buttons:
		var b: Button = _tab_buttons[k]
		b.add_theme_color_override("font_color", UITheme.ACCENT if k == id else UITheme.TEXT)
	for c in _rows.get_children():
		c.queue_free()
	_first_row = null
	for t in TABS:
		if t[0] == id:
			_page_title.text = t[1]
	match id:
		"display": _page_display()
		"audio": _page_audio()
		"camera": _page_camera()
		"gameplay": _page_gameplay()
		"controls": _page_controls()
		"gamepad": _page_gamepad()
		"access": _page_access()
	if focus_rows and _first_row != null:
		_first_row.grab_focus()


# ------------------------------------------------------------------ rows
func _row(title: String, desc: String, ctl: Control) -> void:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 24)
	var bg := PanelContainer.new()
	var s := UITheme.box(Color(1, 1, 1, 0.025), 4)
	s.content_margin_top = 8
	s.content_margin_bottom = 8
	bg.add_theme_stylebox_override("panel", s)
	bg.add_child(h)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 0)
	h.add_child(v)
	v.add_child(UITheme.display(title, 26, UITheme.TEXT, 600))
	if desc != "":
		var d := UITheme.label(desc, 16, UITheme.TEXT_DIM)
		d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(d)
	ctl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(ctl)
	_rows.add_child(bg)
	if _first_row == null and ctl.focus_mode != Control.FOCUS_NONE:
		_first_row = ctl


func _commit() -> void:
	gs.apply()
	gs.save_settings()


func _sel(title: String, desc: String, items: Array, value: int, setter: Callable) -> UISelector:
	var s := UISelector.make(items, value, 440)
	s.changed.connect(func(i: int) -> void:
		setter.call(i)
		_commit())
	_row(title, desc, s)
	return s


func _toggle(title: String, desc: String, value: bool, setter: Callable) -> UISelector:
	return _sel(title, desc, ["Off", "On"], 1 if value else 0, func(i: int) -> void: setter.call(i == 1))


func _slider(title: String, desc: String, value: float, setter: Callable) -> void:
	var h := HBoxContainer.new()
	h.custom_minimum_size = Vector2(440, 54)
	h.add_theme_constant_override("separation", 14)
	var s := HSlider.new()
	s.min_value = 0.0
	s.max_value = 1.0
	s.step = 0.05
	s.value = value
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.custom_minimum_size = Vector2(0, 30)
	var pct := UITheme.display("%d" % int(round(value * 100.0)), 28, UITheme.ACCENT, 700)
	pct.custom_minimum_size = Vector2(56, 0)
	pct.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	s.value_changed.connect(func(x: float) -> void:
		pct.text = "%d" % int(round(x * 100.0))
		setter.call(x)
		_commit())
	s.drag_ended.connect(func(_c: bool) -> void: UITheme._click())
	h.add_child(s)
	h.add_child(pct)
	s.focus_entered.connect(func() -> void: pct.add_theme_color_override("font_color", Color.WHITE))
	s.focus_exited.connect(func() -> void: pct.add_theme_color_override("font_color", UITheme.ACCENT))
	_row(title, desc, h)
	if _first_row == h:
		_first_row = s
	elif _first_row == null:
		_first_row = s


# ------------------------------------------------------------------ pages
func _page_display() -> void:
	_sel("Display mode", "Borderless uses the desktop resolution; exclusive fullscreen takes over the monitor.",
		gs.DISPLAY_MODES, gs.display_mode, func(i: int) -> void: gs.display_mode = i)
	var res := []
	for r: Vector2i in gs.RESOLUTIONS:
		res.append("%d × %d" % [r.x, r.y])
	_sel("Window resolution", "Window size in windowed mode (limited to your screen). The interface scales to any size.",
		res, gs.resolution, func(i: int) -> void: gs.resolution = i)
	_toggle("V-Sync", "Synchronise frames with the monitor to avoid tearing.", gs.vsync, func(b: bool) -> void: gs.vsync = b)
	_sel("Frame-rate limit", "Cap the frame rate (Unlimited lets V-Sync decide).",
		gs.FPS_LIMITS.map(func(f: int) -> String: return "Unlimited" if f == 0 else "%d FPS" % f), gs.fps_limit,
		func(i: int) -> void: gs.fps_limit = i)
	_sel("Graphics quality", "Low: painted crowd, no shadows · Medium: 3D crowd, shadows, glow · High: + seats, ambient occlusion, 4× MSAA · Ultra: + indirect light, longer shadows.",
		gs.QUALITY_NAMES, gs.quality, func(i: int) -> void: gs.quality = i)
	_sel("3D render scale", "Renders the 3D scene at lower resolution and upscales it with AMD FSR 1 (interface stays sharp).",
		gs.RENDER_SCALES.map(func(f: float) -> String: return "%d%%" % int(round(f * 100.0))), gs.render_scale,
		func(i: int) -> void: gs.render_scale = i)
	_sel("Player models", "Detailed: MakeHuman-based footballers. Simple: light bodies for slower PCs. Applies from the next match.",
		["Simple", "Detailed"], gs.player_models, func(i: int) -> void: gs.player_models = i)


func _page_audio() -> void:
	_slider("Master volume", "Everything.", gs.master_volume, func(x: float) -> void: gs.master_volume = x)
	_slider("Crowd", "Stadium atmosphere and chants.", gs.crowd_volume, func(x: float) -> void:
		gs.crowd_volume = x
		AudioBank.refresh_crowd_volume())
	_slider("Match effects", "Ball strikes, posts, nets, whistles and crowd reactions.", gs.effects_volume, func(x: float) -> void: gs.effects_volume = x)
	_slider("Menu sounds", "Interface clicks and highlights.", gs.menu_volume, func(x: float) -> void: gs.menu_volume = x)
	_slider("Music", "Original menu music.", gs.music_volume, func(x: float) -> void:
		gs.music_volume = x
		AudioBank.refresh_music_volume())
	_sel("Commentary", "Event-driven commentary: captions on screen, optionally read aloud by your system's text-to-speech voice (no recorded or cloned voices).",
		["Off", "Captions", "Captions + voice"], gs.commentary, func(i: int) -> void: gs.commentary = i)
	_toggle("Stadium announcer", "PA chime and announcements: line-ups, goals, substitutions, added time.", gs.announcer, func(b: bool) -> void: gs.announcer = b)


func _page_camera() -> void:
	_sel("Match camera", "Starting camera (C / Back cycles it during play). Broadcast: classic TV side view · Dynamic: closer, leans into the attack · Tele: far long-lens TV view · Wide tactical: both team shapes · Player: behind your player · Pitch-side · Aerial. Training adds a free orbit camera (right stick / right mouse drag, wheel).",
		gs.CAMERA_NAMES.slice(0, gs.CAMERA_NAMES.size() - 1), gs.camera_mode, func(i: int) -> void: gs.camera_mode = i)
	_slider("Camera height", "Raises or lowers every gameplay camera.", gs.camera_height, func(v: float) -> void: gs.camera_height = v)
	_slider("Camera distance", "Moves every gameplay camera nearer or further (and widens the lens).", gs.camera_distance, func(v: float) -> void: gs.camera_distance = v)
	_toggle("Camera shake", "Shake on goals and woodwork.", gs.camera_shake, func(b: bool) -> void: gs.camera_shake = b)
	_toggle("Stadium intro", "Fly-over of the stadium before kick-off.", gs.show_intro, func(b: bool) -> void: gs.show_intro = b)
	_toggle("Match cut-scenes", "Tunnel walk-out, line-ups, goal celebrations, half-time / full-time shots and player of the match.", gs.cutscenes, func(b: bool) -> void: gs.cutscenes = b)
	_toggle("Instant goal replays", "Replay every goal from three angles with slow motion (any button skips).", gs.instant_replays, func(b: bool) -> void: gs.instant_replays = b)
	_toggle("Save highlights", "Keep each match's highlights for the Replay Theatre (newest 20 matches).", gs.save_highlights, func(b: bool) -> void: gs.save_highlights = b)


func _page_gameplay() -> void:
	_sel("Default difficulty", "How well the computer reads the game. Never changes speed or accuracy.", gs.DIFFICULTY_NAMES, gs.difficulty, func(i: int) -> void: gs.difficulty = i)
	_sel("Match length", "Real minutes for a full match (the clock always shows 90).",
		gs.MATCH_LENGTHS.map(func(m: int) -> String: return "%d minutes" % m), gs.match_length, func(i: int) -> void: gs.match_length = i)
	_toggle("Auto-switch to receiver", "Control passes to the team-mate who receives the ball.", gs.auto_switch, func(b: bool) -> void: gs.auto_switch = b)
	_toggle("On-screen controls panel", "Show the controls list during play (H / D-pad down toggles it).", gs.show_help, func(b: bool) -> void: gs.show_help = b)


func _page_controls() -> void:
	var b := UITheme.button("CUSTOMISE BINDINGS", open_bindings, 440)
	_row("Key & button bindings", "Rebind every action for keyboard and gamepad. Conflicts are swapped automatically.", b)
	var ref := UITheme.label(gs.help_lines(true), 17, UITheme.TEXT)
	ref.add_theme_font_override("font", UITheme.mono())
	var pc := PanelContainer.new()
	pc.add_theme_stylebox_override("panel", UITheme.box(Color(0, 0, 0, 0.25), 4))
	pc.add_child(ref)
	_rows.add_child(UITheme.caption("Current bindings", 16, UITheme.ACCENT))
	_rows.add_child(pc)
	var tips := UITheme.label("Hold a kick button to charge power; release to strike. Aim with the movement direction. " +
		"Near a dropping ball any kick button heads or volleys it. Lob from wide in the final third = cross. " +
		"Without the ball: Shoot = standing tackle, Lob = slide tackle.", 16, UITheme.TEXT_DIM)
	tips.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_rows.add_child(tips)


func _page_gamepad() -> void:
	var pads := Input.get_connected_joypads()
	var status := "No gamepad connected." if pads.is_empty() else "Connected: %s" % Input.get_joy_name(pads[0])
	_sel("Button prompts", "Names shown for pad buttons in menus and the controls list.", gs.PAD_STYLES, gs.pad_style, func(i: int) -> void: gs.pad_style = i)
	_sel("Stick dead zone", "Ignore small stick movements (raise it if a worn stick drifts).",
		gs.DEADZONES.map(func(d: float) -> String: return "%d%%" % int(round(d * 100.0))), gs.pad_deadzone, func(i: int) -> void: gs.pad_deadzone = i)
	_toggle("Vibration", "Rumble on tackles, goals and the woodwork.", gs.vibration, func(b: bool) -> void:
		gs.vibration = b
		if b:
			gs.rumble(0.4, 0.6, 0.25))
	var l := UITheme.label(status + "  ·  Xbox-layout and PlayStation pads are supported through SDL mappings.", 17, UITheme.TEXT_DIM)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_rows.add_child(l)


func _page_access() -> void:
	_sel("Text & interface size", "Scales every menu and the in-game HUD.",
		gs.TEXT_SCALES.map(func(f: float) -> String: return "%d%%" % int(round(f * 100.0))), gs.text_scale, func(i: int) -> void: gs.text_scale = i)
	_toggle("Colour-blind team markers", "Radar uses blue / orange with circle / square markers instead of kit colours.", gs.colorblind, func(b: bool) -> void: gs.colorblind = b)
	_toggle("Reduce motion", "No camera shake and no sliding / zooming interface animations.", gs.reduce_motion, func(b: bool) -> void: gs.reduce_motion = b)
	_toggle("On-screen controls panel", "Keeps the controls list visible during play.", gs.show_help, func(b: bool) -> void: gs.show_help = b)
