class_name StadiumIntro
extends Node
## Pre-match cinematic: aerial establishing orbit → crane over the main stand
## into the bowl → pitch-level dolly past the lined-up teams → rise to the
## broadcast position, where the gameplay camera takes over without a cut.
## Lower-third caption (stadium, conditions, fixture); dip-to-black on cuts.
## Any key / pad button / click skips. Shots are built from the stadium's
## size so every style frames correctly.

signal finished

var camera: Camera3D
var active := false
var shots: Array = []
var total := 0.0

var _t := 0.0
var _layer: CanvasLayer
var _fade: ColorRect
var _caption: Control


## Shot = {dur, p0, p1, l0, l1, f0, f1, cut (dip to black at the start)}.
static func build_shots(outer: Vector2, roof_top: float) -> Array:
	var r := maxf(outer.x, outer.y)
	var out: Array = []
	var h_air := roof_top * 2.0 + 70.0
	var a0 := deg_to_rad(205.0)
	var a1 := deg_to_rad(250.0)
	out.append({"dur": 4.4, "p0": Vector3(cos(a0) * r * 1.9, h_air, sin(a0) * r * 1.9), "p1": Vector3(cos(a1) * r * 1.75, h_air * 0.9, sin(a1) * r * 1.75),
		"l0": Vector3(0, 4, 0), "l1": Vector3(0, 2, 0), "f0": 42.0, "f1": 38.0, "cut": false})
	out.append({"dur": 3.8, "p0": Vector3(-r * 0.35, roof_top + 40.0, -(outer.y + 20.0)), "p1": Vector3(-8.0, roof_top - 4.0, -(FieldDims.HALF_WIDTH - 14.0)),
		"l0": Vector3(0, 0, 10), "l1": Vector3(4, 0, 18), "f0": 55.0, "f1": 50.0, "cut": true})
	out.append({"dur": 3.4, "p0": Vector3(-16.0, 1.4, 14.0), "p1": Vector3(-5.0, 1.25, 7.5),
		"l0": Vector3(4, 1.4, -2), "l1": Vector3(4, 1.2, -4), "f0": 46.0, "f1": 40.0, "cut": true})
	out.append({"dur": 2.4, "p0": Vector3(-5.0, 1.25, 7.5), "p1": Vector3(0.0, 17.0, FieldDims.HALF_WIDTH + 9.0),
		"l0": Vector3(4, 1.2, -4), "l1": Vector3(0, 0, 0), "f0": 40.0, "f1": 30.0, "cut": false})
	return out


func start(cam: Camera3D, stadium: StadiumBuilder, fixture: String) -> void:
	camera = cam
	shots = build_shots(stadium.outer_half(), stadium.roof_top())
	total = 0.0
	for s in shots:
		total += float(s["dur"])
	active = true
	_t = 0.0
	_build_ui(stadium, fixture)
	_apply(0.0)


func skip() -> void:
	if active:
		_finish()


func _finish() -> void:
	active = false
	if _layer != null:
		_layer.queue_free()
		_layer = null
	finished.emit()


func _unhandled_input(event: InputEvent) -> void:
	if not active:
		return
	if (event is InputEventKey and event.pressed and not event.echo) or (event is InputEventJoypadButton and event.pressed) or (event is InputEventMouseButton and event.pressed):
		get_viewport().set_input_as_handled()
		skip()


func _process(dt: float) -> void:
	if not active:
		return
	_t += dt
	if _t >= total:
		_finish()
		return
	_apply(_t)


## Camera pose at time t (also used by the unit test).
func pose_at(t: float) -> Dictionary:
	var acc := 0.0
	for i in shots.size():
		var s: Dictionary = shots[i]
		var d := float(s["dur"])
		if t <= acc + d or i == shots.size() - 1:
			var f := clampf((t - acc) / d, 0.0, 1.0)
			var e := f * f * (3.0 - 2.0 * f)
			if i == 0:
				e = f   # steady orbit
			var p: Vector3
			if i == 0:
				# Orbit: interpolate angle and radius, not the chord.
				var p0: Vector3 = s["p0"]
				var p1: Vector3 = s["p1"]
				var a := lerp_angle(atan2(p0.z, p0.x), atan2(p1.z, p1.x), e)
				var rr := lerpf(Vector2(p0.x, p0.z).length(), Vector2(p1.x, p1.z).length(), e)
				p = Vector3(cos(a) * rr, lerpf(p0.y, p1.y, e), sin(a) * rr)
			else:
				p = (s["p0"] as Vector3).lerp(s["p1"], e)
			return {"shot": i, "f": f, "pos": p, "look": (s["l0"] as Vector3).lerp(s["l1"], e), "fov": lerpf(s["f0"], s["f1"], e), "cut": bool(s["cut"])}
		acc += d
	return {}


func _apply(t: float) -> void:
	var pose := pose_at(t)
	if pose.is_empty() or camera == null:
		return
	camera.global_position = pose["pos"]
	camera.look_at(pose["look"], Vector3.UP)
	camera.fov = pose["fov"]
	# Dip to black around cuts (end of the previous shot / start of this one).
	var shot: int = pose["shot"]
	var f: float = pose["f"]
	var dur := float(shots[shot]["dur"])
	var black := 0.0
	if bool(pose["cut"]):
		black = maxf(black, 1.0 - clampf(f * dur / 0.35, 0.0, 1.0))
	if shot + 1 < shots.size() and bool(shots[shot + 1]["cut"]):
		black = maxf(black, clampf((f * dur - (dur - 0.3)) / 0.3, 0.0, 1.0))
	if t < 0.5:
		black = maxf(black, 1.0 - t / 0.5)
	if _fade != null:
		_fade.color.a = black
	if _caption != null:
		var a := clampf((t - 0.6) / 0.6, 0.0, 1.0) * clampf((total - 2.6 - t) / 0.6, 0.0, 1.0)
		_caption.modulate.a = a


func _build_ui(stadium: StadiumBuilder, fixture: String) -> void:
	_layer = CanvasLayer.new()
	_layer.layer = 20
	add_child(_layer)
	_fade = ColorRect.new()
	_fade.color = Color(0, 0, 0, 1)
	_fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(_fade)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UITheme.box(UITheme.PANEL, 10, 1, Color(1, 1, 1, 0.08)))
	panel.anchor_top = 1.0
	panel.anchor_bottom = 1.0
	panel.offset_left = 48
	panel.offset_top = -190
	panel.offset_bottom = -60
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	panel.add_child(v)
	var bar := ColorRect.new()
	bar.color = UITheme.ACCENT
	bar.custom_minimum_size = Vector2(80, 4)
	v.add_child(bar)
	var title := UITheme.label(stadium.style.name.to_upper(), 40, UITheme.TEXT, 900)
	title.add_theme_font_override("font", UITheme.display_font())
	v.add_child(title)
	var cond := "%s  ·  %s, %s" % [stadium.style.label, Atmosphere.TIME_NAMES[Atmosphere.TIMES.find(stadium.time_of_day)], Atmosphere.WEATHER_NAMES[Atmosphere.WEATHERS.find(stadium.weather)].to_lower()]
	v.add_child(UITheme.label(cond, 20, UITheme.TEXT_DIM, 600))
	v.add_child(UITheme.label(fixture, 24, UITheme.ACCENT, 800))
	var hint := UITheme.label("Press any key to skip", 16, UITheme.TEXT_DIM)
	hint.anchor_left = 1.0
	hint.anchor_right = 1.0
	hint.anchor_top = 1.0
	hint.anchor_bottom = 1.0
	hint.offset_left = -260
	hint.offset_top = -52
	_layer.add_child(hint)
	_caption = panel
	_caption.modulate.a = 0.0
