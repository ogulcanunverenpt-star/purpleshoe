class_name PauseMenu
extends CanvasLayer
## Pauses the tree: Resume / Restart / Substitutions / Settings / Controls /
## Main menu. Optional `context` line (score / drill) shown under the title.

signal restart_requested

var restart_label := "RESTART DRILL"
## Set before adding to the tree to offer substitutions (matches only).
var subs: Substitutions = null
var subs_team := 0
## Callable returning a one-line context string (e.g. "MER 1 - 0 HAR · 63'").
var context: Callable
var _subs_panel: SubsPanel = null

var _root: Control
var _menu: Control
var _menu_list: VBoxContainer
var _context: Label
var _settings: SettingsPanel
var _resume: Button
var _center: CenterContainer


func _ready() -> void:
	layer = 50
	process_mode = Node.PROCESS_MODE_ALWAYS
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.theme = UITheme.get_theme()
	add_child(_root)
	var dim := ColorRect.new()
	dim.color = Color(UITheme.BG, 0.7)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(dim)
	# Left column, broadcast style.
	_menu = PanelContainer.new()
	var ps := UITheme.box(Color(UITheme.BG, 0.92), 0)
	ps.content_margin_left = 96
	ps.content_margin_right = 64
	ps.content_margin_top = 120
	ps.border_width_right = 1
	ps.border_color = UITheme.LINE
	_menu.add_theme_stylebox_override("panel", ps)
	_menu.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	_menu.offset_right = 640
	_root.add_child(_menu)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	_menu.add_child(v)
	v.add_child(UITheme.caption("Match paused" if subs != null else "Paused", 18, UITheme.ACCENT))
	v.add_child(UITheme.display("PAUSED", 88, UITheme.TEXT, 700))
	_context = UITheme.display("", 30, UITheme.TEXT_DIM, 600)
	v.add_child(_context)
	v.add_child(UITheme.accent_bar(72, 4))
	var sp := Control.new()
	sp.custom_minimum_size = Vector2(0, 24)
	v.add_child(sp)
	_menu_list = VBoxContainer.new()
	_menu_list.add_theme_constant_override("separation", 8)
	v.add_child(_menu_list)
	_resume = _button("RESUME", close)
	_button(restart_label, func() -> void:
		close()
		restart_requested.emit())
	if subs != null:
		_button("SUBSTITUTIONS", open_subs)
	_button("SETTINGS", _open_settings)
	_button("CONTROLS", func() -> void:
		_open_settings()
		_settings.open_tab("controls"))
	_button("MAIN MENU", func() -> void: SceneRouter.goto_menu())
	var grow := Control.new()
	grow.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(grow)
	v.add_child(UITheme.hint_bar([["ENTER", "Select"], ["ESC", "Resume"]]))
	var pad := Control.new()
	pad.custom_minimum_size = Vector2(0, 40)
	v.add_child(pad)
	_settings = SettingsPanel.new()
	_settings.visible = false
	_settings.closed.connect(func() -> void:
		_settings.visible = false
		_menu.visible = true
		_resume.grab_focus())
	_root.add_child(_settings)
	_center = CenterContainer.new()
	_center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_center)
	if subs != null:
		_subs_panel = SubsPanel.new()
		_subs_panel.subs = subs
		_subs_panel.team = subs_team
		_subs_panel.visible = false
		_subs_panel.closed.connect(func() -> void:
			_subs_panel.visible = false
			_menu.visible = true
			_resume.grab_focus())
		_center.add_child(_subs_panel)
	visible = false


func _button(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size = Vector2(440, 62)
	b.add_theme_font_size_override("font_size", 30)
	b.pressed.connect(func() -> void:
		UITheme._click()
		cb.call())
	b.mouse_entered.connect(func() -> void: UITheme._hover())
	_menu_list.add_child(b)
	return b


func _open_settings() -> void:
	_menu.visible = false
	_settings.visible = true
	_settings.focus_first()


func open_subs() -> void:
	if _subs_panel == null:
		return
	_menu.visible = false
	_subs_panel.visible = true
	_subs_panel.refresh()
	_subs_panel.focus_first()


func open() -> void:
	visible = true
	_menu.visible = true
	_settings.visible = false
	if _subs_panel != null:
		_subs_panel.visible = false
	_context.text = context.call() if context.is_valid() else ""
	get_tree().paused = true
	_resume.grab_focus()
	UITheme.reveal(_menu_list, Vector2(-24, 0), 0.2)


func close() -> void:
	visible = false
	get_tree().paused = false


func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("pause"):
		if _settings.visible:
			if not _settings.is_listening():
				_settings.back()
		elif _subs_panel != null and _subs_panel.visible:
			_subs_panel.closed.emit()
		else:
			close()
		get_viewport().set_input_as_handled()
