class_name UISelector
extends PanelContainer
## Carousel selector "‹  VALUE  ›": focusable, left / right (keys, D-pad,
## mouse arrows or wheel) cycles the options. Optional sub-line per option.

signal changed(index: int)

var options: Array = []        # display strings
var subs: Array = []           # optional second line per option
var index := 0
var wrap := true
var _value: Label
var _sub: Label
var _left: Button
var _right: Button
var _w := 420.0


static func make(items: Array, selected := 0, width := 420.0, sub_lines: Array = []) -> UISelector:
	var s := UISelector.new()
	s.options = items.duplicate()
	s.subs = sub_lines.duplicate()
	s.index = clampi(selected, 0, maxi(items.size() - 1, 0))
	s._w = width
	return s


func _ready() -> void:
	focus_mode = Control.FOCUS_ALL
	mouse_filter = Control.MOUSE_FILTER_STOP
	custom_minimum_size = Vector2(_w, 54 if subs.is_empty() else 70)
	_style(false)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 6)
	add_child(h)
	_left = _arrow("‹", -1)
	h.add_child(_left)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", -2)
	h.add_child(v)
	_value = UITheme.display("", 26, UITheme.TEXT, 600)
	_value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_value.clip_text = true
	_value.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	v.add_child(_value)
	if not subs.is_empty():
		_sub = UITheme.label("", 15, UITheme.TEXT_DIM, 500)
		_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_sub.clip_text = true
		v.add_child(_sub)
	_right = _arrow("›", 1)
	h.add_child(_right)
	focus_entered.connect(func() -> void: _style(true))
	focus_exited.connect(func() -> void: _style(false))
	mouse_entered.connect(func() -> void: UITheme._hover())
	_refresh()


func _style(focused: bool) -> void:
	var s := UITheme.box(Color(1, 1, 1, 0.07 if focused else 0.04), 4, 1, Color(1, 1, 1, 0.08))
	s.content_margin_left = 6
	s.content_margin_right = 6
	s.content_margin_top = 4
	s.content_margin_bottom = 4
	if focused:
		s.border_color = UITheme.ACCENT
		s.set_border_width_all(2)
	add_theme_stylebox_override("panel", s)


func _arrow(t: String, d: int) -> Button:
	var b := Button.new()
	b.text = t
	b.focus_mode = Control.FOCUS_NONE
	b.flat = true
	b.custom_minimum_size = Vector2(40, 40)
	b.add_theme_font_override("font", UITheme.display_font(700))
	b.add_theme_font_size_override("font_size", 34)
	b.add_theme_color_override("font_color", UITheme.ACCENT)
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.pressed.connect(func() -> void: step(d))
	return b


func set_options(items: Array, selected := -1, sub_lines: Array = []) -> void:
	options = items.duplicate()
	subs = sub_lines.duplicate() if not sub_lines.is_empty() else subs
	if selected >= 0:
		index = selected
	index = clampi(index, 0, maxi(options.size() - 1, 0))
	if is_inside_tree():
		_refresh()


func select(i: int) -> void:
	index = clampi(i, 0, maxi(options.size() - 1, 0))
	if is_inside_tree():
		_refresh()


func step(d: int) -> void:
	if options.is_empty():
		return
	var n := index + d
	if wrap:
		n = posmod(n, options.size())
	n = clampi(n, 0, options.size() - 1)
	if n == index:
		return
	index = n
	UITheme._click()
	_refresh()
	if not UITheme.reduce_motion and is_inside_tree():
		_value.modulate.a = 0.0
		_value.position.x += 14.0 * d
		var tw := create_tween().set_parallel(true).set_ease(Tween.EASE_OUT)
		tw.tween_property(_value, "modulate:a", 1.0, 0.14)
		tw.tween_property(_value, "position:x", _value.position.x - 14.0 * d, 0.14)
	changed.emit(index)


func _refresh() -> void:
	_value.text = str(options[index]) if index < options.size() else ""
	if _sub != null:
		_sub.text = str(subs[index]) if index < subs.size() else ""
	var dis := options.size() <= 1
	_left.disabled = dis
	_right.disabled = dis


func _gui_input(e: InputEvent) -> void:
	if e.is_action_pressed("ui_left"):
		step(-1)
		accept_event()
	elif e.is_action_pressed("ui_right"):
		step(1)
		accept_event()
	elif e is InputEventMouseButton and e.pressed:
		var mb := e as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			step(-1)
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			step(1)
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			grab_focus()
