class_name KeyBindingsPanel
extends PanelContainer
## Rebinding screen: every action shows its keyboard key and gamepad input;
## click one, then press the new key / button / stick direction / trigger.
## An input already used by another action is swapped onto that action.
## Changes are applied to the InputMap and saved immediately.

signal closed

var _rows := {}         # action -> [key_button, pad_button]
var _listen_action := ""
var _listen_field := ""
var _hint: Label
var _first: Button


func _ready() -> void:
	theme = UITheme.get_theme()
	add_theme_stylebox_override("panel", UITheme.box(UITheme.PANEL, 16, 1, Color(1, 1, 1, 0.08)))
	custom_minimum_size = Vector2(900, 0)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	add_child(v)
	var title := UITheme.label("CUSTOMISE CONTROLS", 38, UITheme.TEXT, 900)
	title.add_theme_font_override("font", UITheme.display_font())
	v.add_child(title)
	_hint = UITheme.label("Select an input, then press the new key or gamepad button. Esc cancels.", 17, UITheme.TEXT_DIM)
	v.add_child(_hint)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(860, 560)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(scroll)
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 18)
	grid.add_theme_constant_override("v_separation", 6)
	scroll.add_child(grid)
	for head in ["ACTION", "KEYBOARD", "GAMEPAD"]:
		grid.add_child(UITheme.label(head, 15, UITheme.ACCENT, 800))
	for a in GameSettings.ACTIONS:
		var action: String = a[0]
		var l := UITheme.label(a[1], 20, UITheme.TEXT, 600)
		l.custom_minimum_size = Vector2(330, 0)
		grid.add_child(l)
		var kb := Button.new()
		kb.custom_minimum_size = Vector2(240, 42)
		kb.pressed.connect(_listen.bind(action, "key"))
		grid.add_child(kb)
		var pb := Button.new()
		pb.custom_minimum_size = Vector2(240, 42)
		pb.pressed.connect(_listen.bind(action, "joy"))
		grid.add_child(pb)
		_rows[action] = [kb, pb]
		if _first == null:
			_first = kb
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	v.add_child(h)
	var reset := Button.new()
	reset.text = "RESET DEFAULTS"
	reset.custom_minimum_size = Vector2(240, 52)
	reset.pressed.connect(func() -> void:
		GameSettings.reset_bindings()
		GameSettings.save_settings()
		GameSettings.changed.emit()
		_refresh())
	h.add_child(reset)
	var back := Button.new()
	back.text = "BACK"
	back.custom_minimum_size = Vector2(220, 52)
	back.pressed.connect(func() -> void:
		_listen_action = ""
		AudioBank.play("ui_click", -6.0)
		closed.emit())
	h.add_child(back)
	_refresh()


func focus_first() -> void:
	if _first != null:
		_first.grab_focus()


func is_listening() -> bool:
	return _listen_action != ""


func _refresh() -> void:
	for action: String in _rows:
		var b := GameSettings.binding(action)
		var btns: Array = _rows[action]
		(btns[0] as Button).text = GameSettings.key_name(int(b["key"]))
		(btns[1] as Button).text = GameSettings.pad_name(int(b["joy"]))
	_hint.text = "Select an input, then press the new key or gamepad button. Esc cancels."


func _listen(action: String, field: String) -> void:
	_listen_action = action
	_listen_field = field
	var btns: Array = _rows[action]
	var b: Button = btns[0] if field == "key" else btns[1]
	b.text = "Press a key…" if field == "key" else "Press a button…"
	_hint.text = "Waiting for input for \"%s\" (Esc cancels)" % action.replace("_", " ")
	AudioBank.play("ui_click", -8.0)


func _input(event: InputEvent) -> void:
	if _listen_action == "" or not visible:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var k := event as InputEventKey
		if k.physical_keycode == KEY_ESCAPE:
			_stop()
		elif _listen_field == "key":
			GameSettings.set_binding(_listen_action, "key", k.physical_keycode)
			_stop()
		get_viewport().set_input_as_handled()
		return
	if _listen_field == "joy":
		var code := -1
		if event is InputEventJoypadButton and event.pressed:
			code = GameSettings.encode_pad(event)
		elif event is InputEventJoypadMotion and absf((event as InputEventJoypadMotion).axis_value) > 0.7:
			code = GameSettings.encode_pad(event)
		if code >= 0:
			GameSettings.set_binding(_listen_action, "joy", code)
			_stop()
			get_viewport().set_input_as_handled()
	elif event is InputEventJoypadButton or event is InputEventMouseButton:
		get_viewport().set_input_as_handled()


func _stop() -> void:
	_listen_action = ""
	GameSettings.save_settings()
	GameSettings.changed.emit()
	_refresh()
