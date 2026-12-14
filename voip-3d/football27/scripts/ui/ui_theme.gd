class_name UITheme
extends RefCounted
## FOOTBALL 27 design system.
##   Colour: charcoal surfaces, electric-lime primary accent, emerald secondary.
##   Type:   Bahnschrift condensed (display / numbers), Segoe UI (body) — both
##           ship with Windows, so no font licence is needed.
##   Shape:  4 px radii, skewed "broadcast" accents, 1 px hairlines.
##   Motion: 120–250 ms ease-out; everything respects `reduce_motion`.
## Spacing scale (px at 1920×1080): 4, 8, 12, 16, 24, 32, 48, 64.

const BG := Color(0.051, 0.059, 0.071)            # #0D0F12
const SURFACE := Color(0.082, 0.094, 0.11)        # #15181C
const PANEL := Color(0.07, 0.08, 0.095, 0.93)
const PANEL_LIGHT := Color(0.125, 0.14, 0.16, 0.97)
const LINE := Color(1, 1, 1, 0.08)
const ACCENT := Color(0.659, 0.333, 0.969)        # purple #A855F7
const ACCENT2 := Color(0.753, 0.518, 0.988)       # lilac #C084FC
const TEXT := Color(0.949, 0.957, 0.965)
const TEXT_DIM := Color(0.56, 0.6, 0.64)
const DANGER := Color(1.0, 0.3, 0.37)
const WARN := Color(1.0, 0.82, 0.25)

const SP := [4, 8, 12, 16, 24, 32, 48, 64]

## Accessibility: when true, UI tweens complete instantly and camera shake is off.
static var reduce_motion := false

static var _theme: Theme
## Fonts are cached: every new SystemFont re-resolves the Windows font and
## starts an empty glyph cache (a half-time screen once stalled ~130 ms).
## Returned fonts are shared — do not modify them.
static var _fonts := {}


static func font(weight: int = 400, italic := false) -> Font:
	var key := "body%d%s" % [weight, italic]
	if _fonts.has(key):
		return _fonts[key]
	var f := SystemFont.new()
	f.font_names = PackedStringArray(["Segoe UI", "Bahnschrift", "Arial", "sans-serif"])
	f.font_weight = weight
	f.font_italic = italic
	f.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
	_fonts[key] = f
	return f


## Condensed sports display face (titles, scores, numbers, big buttons).
static func display_font(weight: int = 700) -> Font:
	var key := "disp%d" % weight
	if _fonts.has(key):
		return _fonts[key]
	var f := SystemFont.new()
	f.font_names = PackedStringArray(["Bahnschrift", "Segoe UI", "Arial Narrow", "sans-serif"])
	f.font_weight = weight
	f.font_stretch = 75
	f.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
	_fonts[key] = f
	return f


## Letter-spaced small caps style for captions and section labels.
static func caption_font() -> Font:
	if _fonts.has("caption"):
		return _fonts["caption"]
	var fv := FontVariation.new()
	fv.base_font = display_font(600)
	fv.spacing_glyph = 2
	_fonts["caption"] = fv
	return fv


static func mono() -> Font:
	if _fonts.has("mono"):
		return _fonts["mono"]
	var f := SystemFont.new()
	f.font_names = PackedStringArray(["Cascadia Mono", "Consolas", "monospace"])
	_fonts["mono"] = f
	return f


static func box(c: Color, radius := 4, border := 0, border_color := Color.TRANSPARENT) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = c
	s.set_corner_radius_all(radius)
	s.set_border_width_all(border)
	s.border_color = border_color
	s.content_margin_left = 18
	s.content_margin_right = 18
	s.content_margin_top = 10
	s.content_margin_bottom = 10
	s.anti_aliasing = true
	return s


## Panel surface: charcoal, hairline border, soft shadow.
static func panel_box(c: Color = PANEL) -> StyleBoxFlat:
	var s := box(c, 6, 1, LINE)
	s.content_margin_left = 28
	s.content_margin_right = 28
	s.content_margin_top = 22
	s.content_margin_bottom = 22
	s.shadow_color = Color(0, 0, 0, 0.35)
	s.shadow_size = 18
	return s


## Skewed parallelogram (broadcast graphics look).
static func skew_box(c: Color, skew := 0.22) -> StyleBoxFlat:
	var s := box(c, 2)
	s.skew = Vector2(skew, 0)
	s.content_margin_left = 26
	s.content_margin_right = 26
	return s


static func get_theme() -> Theme:
	if _theme != null:
		return _theme
	var t := Theme.new()
	t.default_font = font(500)
	t.default_font_size = 22
	t.set_color("font_color", "Label", TEXT)
	# Buttons: dark surface, lime edge on hover, lime fill when pressed, lime ring on focus.
	var normal := box(Color(1, 1, 1, 0.045), 4, 1, Color(1, 1, 1, 0.07))
	var hover := box(Color(1, 1, 1, 0.09), 4, 1, Color(1, 1, 1, 0.12))
	hover.border_width_left = 4
	hover.border_color = ACCENT
	var pressed := box(ACCENT, 4)
	var disabled := box(Color(1, 1, 1, 0.02), 4, 1, Color(1, 1, 1, 0.04))
	var focus := box(Color(0, 0, 0, 0), 4, 2, ACCENT)
	focus.expand_margin_left = 2
	focus.expand_margin_right = 2
	focus.expand_margin_top = 2
	focus.expand_margin_bottom = 2
	for cls in ["Button", "OptionButton", "CheckButton", "MenuButton"]:
		t.set_stylebox("normal", cls, normal)
		t.set_stylebox("hover", cls, hover)
		t.set_stylebox("pressed", cls, pressed)
		t.set_stylebox("hover_pressed", cls, pressed)
		t.set_stylebox("disabled", cls, disabled)
		t.set_stylebox("focus", cls, focus)
		t.set_color("font_color", cls, TEXT)
		t.set_color("font_hover_color", cls, Color.WHITE)
		t.set_color("font_pressed_color", cls, BG)
		t.set_color("font_hover_pressed_color", cls, BG)
		t.set_color("font_focus_color", cls, Color.WHITE)
		t.set_color("font_disabled_color", cls, Color(TEXT_DIM, 0.6))
		t.set_font_size("font_size", cls, 22)
		t.set_font("font", cls, display_font(600))
	t.set_font_size("font_size", "Button", 24)
	t.set_stylebox("panel", "PanelContainer", panel_box())
	t.set_stylebox("panel", "Panel", panel_box())
	# Text input
	var le := box(Color(0, 0, 0, 0.35), 4, 1, Color(1, 1, 1, 0.1))
	t.set_stylebox("normal", "LineEdit", le)
	t.set_stylebox("focus", "LineEdit", box(Color(0, 0, 0, 0.35), 4, 2, ACCENT))
	t.set_color("font_color", "LineEdit", TEXT)
	t.set_color("caret_color", "LineEdit", ACCENT)
	# Lists
	t.set_stylebox("panel", "ItemList", box(Color(0, 0, 0, 0.3), 4, 1, LINE))
	t.set_stylebox("focus", "ItemList", box(Color(0, 0, 0, 0), 4, 2, ACCENT))
	t.set_stylebox("selected", "ItemList", box(Color(ACCENT, 0.18), 2))
	t.set_stylebox("selected_focus", "ItemList", box(Color(ACCENT, 0.26), 2))
	t.set_stylebox("hovered", "ItemList", box(Color(1, 1, 1, 0.06), 2))
	t.set_stylebox("cursor", "ItemList", box(Color(0, 0, 0, 0), 2, 1, Color(ACCENT, 0.6)))
	t.set_stylebox("cursor_unfocused", "ItemList", StyleBoxEmpty.new())
	t.set_color("font_color", "ItemList", TEXT)
	t.set_color("font_selected_color", "ItemList", Color.WHITE)
	t.set_color("guide_color", "ItemList", Color(1, 1, 1, 0.04))
	# Sliders
	var track := box(Color(1, 1, 1, 0.12), 3)
	track.content_margin_top = 3
	track.content_margin_bottom = 3
	var fill := box(ACCENT, 3)
	fill.content_margin_top = 3
	fill.content_margin_bottom = 3
	t.set_stylebox("slider", "HSlider", track)
	t.set_stylebox("grabber_area", "HSlider", fill)
	t.set_stylebox("grabber_area_highlight", "HSlider", fill)
	t.set_icon("grabber", "HSlider", _dot_icon(ACCENT, 18))
	t.set_icon("grabber_highlight", "HSlider", _dot_icon(Color.WHITE, 20))
	# Popup menus (OptionButton dropdowns)
	t.set_stylebox("panel", "PopupMenu", box(PANEL_LIGHT, 4, 1, LINE))
	t.set_color("font_color", "PopupMenu", TEXT)
	t.set_color("font_hover_color", "PopupMenu", BG)
	t.set_stylebox("hover", "PopupMenu", box(ACCENT, 2))
	t.set_font_size("font_size", "PopupMenu", 20)
	t.set_font("font", "PopupMenu", font(600))
	# Progress bars
	t.set_stylebox("background", "ProgressBar", box(Color(1, 1, 1, 0.1), 2))
	t.set_stylebox("fill", "ProgressBar", box(ACCENT, 2))
	# Scrollbars
	var sb := box(Color(1, 1, 1, 0.04), 3)
	sb.content_margin_left = 4
	sb.content_margin_right = 4
	t.set_stylebox("scroll", "VScrollBar", sb)
	t.set_stylebox("grabber", "VScrollBar", box(Color(1, 1, 1, 0.22), 3))
	t.set_stylebox("grabber_highlight", "VScrollBar", box(ACCENT, 3))
	t.set_stylebox("grabber_pressed", "VScrollBar", box(ACCENT, 3))
	# Tooltips
	t.set_stylebox("panel", "TooltipPanel", box(PANEL_LIGHT, 4, 1, LINE))
	_theme = t
	return t


static func _dot_icon(c: Color, d: int) -> ImageTexture:
	var img := Image.create(d, d, false, Image.FORMAT_RGBA8)
	var r := d * 0.5
	for y in d:
		for x in d:
			var dist := Vector2(x + 0.5 - r, y + 0.5 - r).length()
			img.set_pixel(x, y, Color(c, clampf(r - dist, 0.0, 1.0)))
	return ImageTexture.create_from_image(img)


static func label(text: String, size := 22, color := TEXT, weight := 500) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if weight != 500:
		l.add_theme_font_override("font", font(weight))
	return l


## Condensed display text (titles, numbers).
static func display(text: String, size := 48, color := TEXT, weight := 700) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_font_override("font", display_font(weight))
	return l


## Letter-spaced section caption.
static func caption(text: String, size := 16, color := TEXT_DIM) -> Label:
	var l := Label.new()
	l.text = text.to_upper()
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_font_override("font", caption_font())
	return l


static func accent_bar(w := 56.0, h := 4.0, c: Color = ACCENT) -> ColorRect:
	var r := ColorRect.new()
	r.color = c
	r.custom_minimum_size = Vector2(w, h)
	r.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	return r


## Standard screen title block: caption breadcrumb, big title, lime bar.
static func screen_title(title: String, crumb := "") -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	if crumb != "":
		v.add_child(caption(crumb, 16, ACCENT))
	v.add_child(display(title.to_upper(), 64, TEXT, 700))
	v.add_child(accent_bar(72, 4))
	return v


static func button(text: String, cb: Callable, w := 240.0, primary := false) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(w, 54)
	if primary:
		b.add_theme_stylebox_override("normal", skew_box(ACCENT, 0.18))
		b.add_theme_stylebox_override("hover", skew_box(ACCENT.lightened(0.25), 0.18))
		b.add_theme_stylebox_override("focus", _skew_focus())
		b.add_theme_color_override("font_color", BG)
		b.add_theme_color_override("font_hover_color", BG)
		b.add_theme_color_override("font_focus_color", BG)
		b.add_theme_font_override("font", display_font(700))
		b.add_theme_font_size_override("font_size", 28)
	b.pressed.connect(func() -> void:
		_click()
		cb.call())
	b.mouse_entered.connect(func() -> void: _hover())
	return b


static func _skew_focus() -> StyleBoxFlat:
	var s := skew_box(Color(0, 0, 0, 0), 0.18)
	s.set_border_width_all(3)
	s.border_color = Color.WHITE
	s.expand_margin_left = 3
	s.expand_margin_right = 3
	s.expand_margin_top = 3
	s.expand_margin_bottom = 3
	return s


static func _click() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var ab := tree.root.get_node_or_null("AudioBank") if tree != null else null
	if ab != null:
		ab.play("ui_click", -5.0)


static func _hover() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var ab := tree.root.get_node_or_null("AudioBank") if tree != null else null
	if ab != null:
		ab.play("ui_hover", -16.0)


## Bottom controller-hint bar: [["ENTER", "Select"], ["ESC", "Back"]].
static func hint_bar(hints: Array) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 28)
	for pair in hints:
		var item := HBoxContainer.new()
		item.add_theme_constant_override("separation", 10)
		var key := Label.new()
		key.text = str(pair[0])
		key.add_theme_font_override("font", display_font(700))
		key.add_theme_font_size_override("font_size", 16)
		key.add_theme_color_override("font_color", BG)
		var kb := box(Color(TEXT, 0.88), 3)
		kb.content_margin_left = 8
		kb.content_margin_right = 8
		kb.content_margin_top = 1
		kb.content_margin_bottom = 1
		key.add_theme_stylebox_override("normal", kb)
		item.add_child(key)
		item.add_child(label(str(pair[1]), 18, TEXT_DIM, 600))
		h.add_child(item)
	return h


## Fades and slides a control in (instant with reduce_motion).
static func reveal(c: CanvasItem, from := Vector2(0, 18), dur := 0.22, delay := 0.0) -> void:
	if reduce_motion or not c.is_inside_tree():
		c.modulate.a = 1.0
		return
	var ctl := c as Control
	# A reveal still running: stop it and put the control back where it belongs.
	if c.has_meta("_reveal_tw"):
		var old: Tween = c.get_meta("_reveal_tw")
		if old != null and old.is_valid():
			old.kill()
		if ctl != null and c.has_meta("_reveal_end"):
			ctl.position = c.get_meta("_reveal_end")
	c.modulate.a = 0.0
	var tw := c.create_tween().set_parallel(true).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tw.tween_property(c, "modulate:a", 1.0, dur).set_delay(delay)
	# Inside a container the position belongs to the container's layout:
	# fade only (sliding `position` would fight the layout).
	# Stretched controls (anchors spread) would freeze their current size into
	# the offsets if `position` were tweened before the first layout.
	if ctl != null and (ctl.get_parent() is Container or ctl.anchor_left != ctl.anchor_right or ctl.anchor_top != ctl.anchor_bottom):
		return
	if ctl != null and from != Vector2.ZERO:
		var end := ctl.position
		c.set_meta("_reveal_end", end)
		ctl.position = end + from
		tw.tween_property(ctl, "position", end, dur).set_delay(delay)
	c.set_meta("_reveal_tw", tw)


## Team colour chip used in scoreboards, lists and cards.
static func color_chip(c: Color, w := 8.0, h := 28.0) -> ColorRect:
	var r := ColorRect.new()
	r.color = c
	r.custom_minimum_size = Vector2(w, h)
	return r


## Horizontal two-sided comparison bar (post-match stats).
static func compare_row(name: String, a_text: String, b_text: String, a: float, b: float, ca: Color, cb: Color, width := 760.0) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	var top := HBoxContainer.new()
	v.add_child(top)
	var la := display(a_text, 30, TEXT, 700)
	la.custom_minimum_size = Vector2(120, 0)
	top.add_child(la)
	var ln := caption(name, 17, TEXT_DIM)
	ln.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ln.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(ln)
	var lb := display(b_text, 30, TEXT, 700)
	lb.custom_minimum_size = Vector2(120, 0)
	lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	top.add_child(lb)
	var bars := HBoxContainer.new()
	bars.add_theme_constant_override("separation", 6)
	bars.custom_minimum_size = Vector2(width, 8)
	v.add_child(bars)
	var tot := a + b
	var fa := 0.5 if tot <= 0.0 else a / tot
	var left := ColorRect.new()
	left.color = ca if a >= b else Color(ca, 0.45)
	left.custom_minimum_size = Vector2(0, 8)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = maxf(fa, 0.02)
	bars.add_child(left)
	var right := ColorRect.new()
	right.color = cb if b >= a else Color(cb, 0.45)
	right.custom_minimum_size = Vector2(0, 8)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.size_flags_stretch_ratio = maxf(1.0 - fa, 0.02)
	bars.add_child(right)
	return v


## Readable team colour on charcoal (very dark kits are lifted).
static func team_tint(c: Color) -> Color:
	return c.lightened(0.35) if c.get_luminance() < 0.18 else c
