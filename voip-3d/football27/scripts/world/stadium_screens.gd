class_name StadiumScreens
extends Node
## Two off-screen canvases used by the stadium:
##  * an advert atlas (original, fictional brands; rendered once) for the
##    pitch-side LED boards and the LED ribbons on tier fronts,
##  * the live big-screen feed: score, clock, phase and full-screen messages
##    (GOAL, HALF-TIME, ...), shown on the giant screens through an LED shader.

const AD_W := 512
const AD_H := 80
## Fictional advertisers only — no real brands.
const ADS := [
	["VOLTERA ENERGY", "power your season", Color(0.02, 0.2, 0.22), Color(0.78, 1.0, 0.24), "bolt"],
	["KESTRELL AIR", "fly further", Color(0.05, 0.09, 0.28), Color(1, 1, 1), "wing"],
	["NORDVALE", "mountain spring water", Color(0.62, 0.84, 0.98), Color(0.02, 0.18, 0.4), "drop"],
	["LUMORA MOBILE", "signal everywhere", Color(0.26, 0.06, 0.42), Color(1.0, 0.82, 0.98), "ring"],
	["BRISKLEY TEA", "brewed since 1911", Color(0.45, 0.05, 0.08), Color(1.0, 0.93, 0.78), "leaf"],
	["CORVANTIS BANK", "your goals, secured", Color(0.03, 0.03, 0.04), Color(0.95, 0.78, 0.32), "diamond"],
	["FOOTBALL 27", "the beautiful game", Color(0.78, 1.0, 0.24), Color(0.04, 0.06, 0.14), "ball"],
	["RESPECT  ·  PLAY FAIR", "no to discrimination", Color(0.96, 0.96, 0.97), Color(0.05, 0.07, 0.15), "heart"],
]

var ad_viewport: SubViewport
var screen_viewport: SubViewport
var stadium_name := ""
var _home := "HOME"
var _away := "AWAY"
var _home_color := Color(0.8, 0.1, 0.15)
var _away_color := Color(0.1, 0.3, 0.85)
var _score_label: Label
var _home_label: Label
var _away_label: Label
var _clock_label: Label
var _phase_label: Label
var _msg_root: Control
var _msg_label: Label
var _msg_time := 0.0
var _msg_color := Color.WHITE
var _score_root: Control
var _home_bar: ColorRect
var _away_bar: ColorRect


func _ready() -> void:
	_ensure()


func _ensure() -> void:
	if ad_viewport != null:
		return
	_build_ads()
	_build_screen()


func ad_texture() -> Texture2D:
	_ensure()
	return ad_viewport.get_texture()


func screen_texture() -> Texture2D:
	_ensure()
	return screen_viewport.get_texture()


func setup(name_text: String, home: String, away: String, home_color: Color, away_color: Color) -> void:
	_ensure()
	stadium_name = name_text
	_home = home
	_away = away
	_home_color = home_color
	_away_color = away_color
	if _home_label != null:
		_home_label.text = home
		_away_label.text = away
		_home_bar.color = home_color
		_away_bar.color = away_color
	message("WELCOME TO\n" + name_text.to_upper(), 6.0, Color(0.78, 1.0, 0.24))


func set_score(hs: int, as_: int, clock: String, phase: String) -> void:
	if _score_label == null:
		return
	_score_label.text = "%d - %d" % [hs, as_]
	_clock_label.text = clock
	_phase_label.text = phase


func message(text: String, seconds: float, color := Color.WHITE) -> void:
	if _msg_label == null:
		return
	_msg_label.text = text
	var longest := 1
	for line in text.split("\n"):
		longest = maxi(longest, line.length())
	_msg_label.add_theme_font_size_override("font_size", clampi(int(760.0 / longest), 22, 64))
	_msg_time = seconds
	_msg_color = color


func _process(dt: float) -> void:
	if _msg_root == null:
		return
	_msg_time = maxf(0.0, _msg_time - dt)
	var on := _msg_time > 0.0
	_msg_root.visible = on
	_score_root.visible = not on
	if on:
		var flash := 0.75 + 0.25 * sin(Time.get_ticks_msec() * 0.012)
		_msg_label.add_theme_color_override("font_color", _msg_color * flash)


# ------------------------------------------------------------------ adverts
func _build_ads() -> void:
	ad_viewport = SubViewport.new()
	ad_viewport.size = Vector2i(AD_W * ADS.size(), AD_H)
	ad_viewport.transparent_bg = false
	ad_viewport.disable_3d = true
	ad_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(ad_viewport)
	var font := UITheme.display_font()
	for i in ADS.size():
		var ad: Array = ADS[i]
		var root := Control.new()
		root.position = Vector2(i * AD_W, 0)
		root.size = Vector2(AD_W, AD_H)
		ad_viewport.add_child(root)
		var bg := ColorRect.new()
		bg.color = ad[2]
		bg.size = root.size
		root.add_child(bg)
		# Soft diagonal sheen band.
		var sheen := Polygon2D.new()
		sheen.color = Color(1, 1, 1, 0.07)
		sheen.polygon = PackedVector2Array([Vector2(AD_W * 0.55, 0), Vector2(AD_W * 0.75, 0), Vector2(AD_W * 0.62, AD_H), Vector2(AD_W * 0.42, AD_H)])
		root.add_child(sheen)
		var logo := _logo(str(ad[4]), ad[3], ad[2])
		logo.position = Vector2(46, AD_H * 0.5)
		root.add_child(logo)
		var title := Label.new()
		title.text = ad[0]
		title.add_theme_font_override("font", font)
		title.add_theme_font_size_override("font_size", 40)
		title.add_theme_color_override("font_color", ad[3])
		title.position = Vector2(92, 4)
		title.size = Vector2(AD_W - 100, 48)
		root.add_child(title)
		var tag := Label.new()
		tag.text = str(ad[1]).to_upper()
		tag.add_theme_font_size_override("font_size", 17)
		tag.add_theme_color_override("font_color", (ad[3] as Color) * Color(1, 1, 1, 0.8))
		tag.position = Vector2(94, 50)
		root.add_child(tag)


func _logo(kind: String, c: Color, bg: Color) -> Node2D:
	var n := Node2D.new()
	var poly := Polygon2D.new()
	poly.color = c
	var pts := PackedVector2Array()
	match kind:
		"bolt":
			pts = PackedVector2Array([Vector2(4, -30), Vector2(-14, 4), Vector2(0, 4), Vector2(-6, 30), Vector2(16, -6), Vector2(2, -6), Vector2(10, -30)])
		"wing":
			pts = PackedVector2Array([Vector2(-26, 10), Vector2(0, -20), Vector2(26, 10), Vector2(10, 4), Vector2(0, -6), Vector2(-10, 4)])
		"drop":
			# Teardrop: apex on top, round bottom.
			pts.append(Vector2(0, -28))
			for k in 21:
				var a := deg_to_rad(-30.0 + 240.0 * k / 20.0)
				pts.append(Vector2(cos(a), sin(a)) * 16.0 + Vector2(0, 6))
		"ring":
			for k in 28:
				var a := TAU * k / 28.0
				pts.append(Vector2(cos(a), sin(a)) * 24.0)
			var hole := Polygon2D.new()
			var hp := PackedVector2Array()
			for k in 20:
				var a2 := TAU * k / 20.0
				hp.append(Vector2(cos(a2), sin(a2)) * 13.0)
			hole.polygon = hp
			hole.color = bg
			hole.z_index = 1
			n.add_child(hole)
		"leaf":
			for k in 20:
				var t := float(k) / 19.0
				pts.append(Vector2(lerpf(-22, 22, t), -sin(t * PI) * 16.0))
			for k in 20:
				var t2 := 1.0 - float(k) / 19.0
				pts.append(Vector2(lerpf(-22, 22, t2), sin(t2 * PI) * 8.0))
		"diamond":
			pts = PackedVector2Array([Vector2(0, -26), Vector2(22, 0), Vector2(0, 26), Vector2(-22, 0)])
		"ball":
			for k in 28:
				var a3 := TAU * k / 28.0
				pts.append(Vector2(cos(a3), sin(a3)) * 24.0)
		_:
			# heart
			for k in 32:
				var t3 := TAU * k / 32.0
				pts.append(Vector2(16.0 * pow(sin(t3), 3.0), -(13.0 * cos(t3) - 5.0 * cos(2.0 * t3) - 2.0 * cos(3.0 * t3) - cos(4.0 * t3))) * 1.5)
	poly.polygon = pts
	n.add_child(poly)
	if kind == "ball":
		var pent := Polygon2D.new()
		var pp := PackedVector2Array()
		for k in 5:
			var a4 := TAU * k / 5.0 - PI * 0.5
			pp.append(Vector2(cos(a4), sin(a4)) * 9.0)
		pent.polygon = pp
		pent.color = Color(0.04, 0.06, 0.14) if c.get_luminance() > 0.5 else Color(1, 1, 1)
		n.add_child(pent)
	return n


# ------------------------------------------------------------------ big screen
func _build_screen() -> void:
	screen_viewport = SubViewport.new()
	screen_viewport.size = Vector2i(480, 208)
	screen_viewport.transparent_bg = false
	screen_viewport.disable_3d = true
	screen_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(screen_viewport)
	var font := UITheme.display_font()
	var bg := ColorRect.new()
	bg.color = Color(0.03, 0.04, 0.09)
	bg.size = Vector2(480, 208)
	screen_viewport.add_child(bg)
	var stripe := ColorRect.new()
	stripe.color = Color(0.78, 1.0, 0.24)
	stripe.size = Vector2(480, 6)
	screen_viewport.add_child(stripe)

	_score_root = Control.new()
	_score_root.size = Vector2(480, 208)
	screen_viewport.add_child(_score_root)
	_home_bar = ColorRect.new()
	_home_bar.color = _home_color
	_home_bar.position = Vector2(16, 70)
	_home_bar.size = Vector2(10, 62)
	_score_root.add_child(_home_bar)
	_away_bar = ColorRect.new()
	_away_bar.color = _away_color
	_away_bar.position = Vector2(454, 70)
	_away_bar.size = Vector2(10, 62)
	_score_root.add_child(_away_bar)
	_home_label = _lbl(_home, 46, Vector2(32, 72), Vector2(130, 60), font, HORIZONTAL_ALIGNMENT_LEFT)
	_away_label = _lbl(_away, 46, Vector2(318, 72), Vector2(130, 60), font, HORIZONTAL_ALIGNMENT_RIGHT)
	_score_label = _lbl("0 - 0", 72, Vector2(140, 52), Vector2(200, 96), font, HORIZONTAL_ALIGNMENT_CENTER)
	_score_label.add_theme_color_override("font_color", Color(1, 1, 1))
	_clock_label = _lbl("00:00", 34, Vector2(140, 150), Vector2(200, 44), font, HORIZONTAL_ALIGNMENT_CENTER)
	_clock_label.add_theme_color_override("font_color", Color(0.78, 1.0, 0.24))
	_phase_label = _lbl("", 20, Vector2(20, 16), Vector2(440, 30), null, HORIZONTAL_ALIGNMENT_CENTER)
	_phase_label.add_theme_color_override("font_color", Color(0.62, 0.68, 0.8))
	for l in [_home_label, _away_label, _score_label, _clock_label, _phase_label]:
		_score_root.add_child(l)

	_msg_root = Control.new()
	_msg_root.size = Vector2(480, 208)
	_msg_root.visible = false
	screen_viewport.add_child(_msg_root)
	_msg_label = _lbl("", 52, Vector2(0, 10), Vector2(480, 190), font, HORIZONTAL_ALIGNMENT_CENTER)
	_msg_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_msg_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_msg_root.add_child(_msg_label)


func _lbl(text: String, size: int, pos: Vector2, box: Vector2, font: Font, align: HorizontalAlignment) -> Label:
	var l := Label.new()
	l.text = text
	if font != null:
		l.add_theme_font_override("font", font)
	l.add_theme_font_size_override("font_size", size)
	l.position = pos
	l.size = box
	l.horizontal_alignment = align
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return l
