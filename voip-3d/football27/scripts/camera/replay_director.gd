class_name ReplayDirector
extends Node
## Plays recorded ReplayRecorder clips back in the live scene. The simulation
## is paused (the match session stops ticking while `active`); this node
## applies interpolated frames to the ball and players, runs their animation
## and directs the camera through several angles with slow motion
## (Engine.time_scale). The live state is snapshotted first and restored
## exactly afterwards. Any button skips (instant replays: the whole replay;
## highlight reels: the current clip, Esc / Start ends the reel).
##
## Segment = {clip: Array[PackedFloat32Array], t0, t1, speed, angle, label,
##            focus (player index or -1), goal_side (+1 / -1 / 0), title}

signal finished

const ANGLE_NAMES := {"broadcast": "MAIN CAMERA", "behind_goal": "BEHIND THE GOAL", "player": "PLAYER CAM",
	"high": "REVERSE ANGLE", "tele": "TELE CAMERA"}

var camera: CameraRig
var players: Array = []
var ball: Ball
var segments: Array = []
var active := false
## true: a skip ends everything (instant replay); false: skips one clip (reels).
var skip_all := true

var _seg := -1
var _t := 0.0
var _live := PackedFloat32Array()
var _live_kicks: Array = []
var _live_emotes: Array = []
var _cam_pos := Vector3.ZERO
var _cam_look := Vector3.ZERO
var _snap := true
var _layer: CanvasLayer
var _badge_angle: Label
var _badge_speed: Label
var _title: Label
var _flash: ColorRect
var _bars: Array[ColorRect] = []
var _input_grace := 0.0


func play(segs: Array, title := "REPLAY") -> void:
	if segs.is_empty():
		finished.emit()
		return
	segments = segs
	active = true
	_live = ReplayRecorder.capture(0.0, players, ball)
	_live_kicks.clear()
	_live_emotes.clear()
	for p: FootballPlayer in players:
		_live_kicks.append(p.kick_req)
		var am := p.model as AvatarModel
		_live_emotes.append(am.emote_state() if am != null else [])
		if am != null:
			am.emote("", 0.0)
	camera.cinematic = true
	_build_ui(title)
	_input_grace = 0.25
	_start_segment(0)


func skip() -> void:
	if not active:
		return
	if skip_all:
		_finish()
		return
	# Reels: jump to the first segment of the next clip.
	var clip: Array = segments[_seg]["clip"]
	var i := _seg + 1
	while i < segments.size() and is_same(segments[i]["clip"], clip):
		i += 1
	_start_segment(i)


func stop() -> void:
	if active:
		_finish()


func _start_segment(i: int) -> void:
	if i >= segments.size():
		_finish()
		return
	_seg = i
	var s: Dictionary = segments[i]
	_t = float(s["t0"])
	Engine.time_scale = clampf(float(s.get("speed", 1.0)), 0.1, 2.0)
	_snap = true
	if _badge_angle != null:
		_badge_angle.text = str(s.get("label", ANGLE_NAMES.get(str(s.get("angle", "broadcast")), "REPLAY")))
		var sp := float(s.get("speed", 1.0))
		_badge_speed.text = "SLOW MOTION  ×%.2f" % sp if sp < 0.99 else "REAL TIME"
		_title.text = str(s.get("title", ""))
		_flash.color.a = 0.9
		var tw := _flash.create_tween()
		tw.tween_property(_flash, "color:a", 0.0, 0.18)
	_apply_frame(0.0)


func _finish() -> void:
	active = false
	Engine.time_scale = 1.0
	ReplayRecorder.apply(_live, players, ball)
	for i in players.size():
		var p: FootballPlayer = players[i]
		p.kick_req = _live_kicks[i]
		p.reset_physics_interpolation()
		var am := p.model as AvatarModel
		var es: Array = _live_emotes[i]
		if am != null and es.size() == 2:
			am.emote(str(es[0]), float(es[1]))
	ball.reset_physics_interpolation()
	if _layer != null:
		_layer.queue_free()
		_layer = null
	camera.resume(true)
	finished.emit()


func _exit_tree() -> void:
	if active:
		Engine.time_scale = 1.0


func _unhandled_input(e: InputEvent) -> void:
	if not active or _input_grace > 0.0:
		return
	var pressed: bool = (e is InputEventKey and e.pressed and not e.echo) or (e is InputEventJoypadButton and e.pressed) \
		or (e is InputEventMouseButton and e.pressed)
	if not pressed:
		return
	get_viewport().set_input_as_handled()
	if not skip_all and e.is_action_pressed("pause"):
		_finish()
	else:
		skip()


func _physics_process(dt: float) -> void:
	if not active:
		return
	_input_grace = maxf(0.0, _input_grace - dt / maxf(Engine.time_scale, 0.1))
	_t += dt
	var s: Dictionary = segments[_seg]
	if _t > float(s["t1"]):
		_start_segment(_seg + 1)
		return
	_apply_frame(dt)


func _apply_frame(dt: float) -> void:
	var s: Dictionary = segments[_seg]
	var f := ReplayRecorder.sample(s["clip"], _t)
	if f.is_empty():
		return
	ReplayRecorder.apply(f, players, ball)
	for p: FootballPlayer in players:
		if p.model != null and p.visible:
			p.model.animate(maxf(dt, 1.0 / 120.0), p)
	if _snap:
		for p: FootballPlayer in players:
			p.reset_physics_interpolation()
		ball.reset_physics_interpolation()
	_direct(s, f, dt)


## Camera for the current angle (smoothed; snaps on a cut).
func _direct(s: Dictionary, f: PackedFloat32Array, dt: float) -> void:
	var bp := ReplayRecorder.ball_pos(f)
	var g := float(s.get("goal_side", 0.0))
	if g == 0.0:
		g = 1.0 if bp.x >= 0.0 else -1.0
	var pos: Vector3
	var look: Vector3
	var fv := 34.0
	match str(s.get("angle", "broadcast")):
		"behind_goal":
			pos = Vector3(g * (FieldDims.HALF_LENGTH + 7.5), 2.8, clampf(bp.z * 0.3, -7.0, 7.0))
			look = Vector3(bp.x, maxf(bp.y * 0.7, 0.6), bp.z)
			fv = 40.0
		"player":
			var fi := int(s.get("focus", -1))
			var pp := ReplayRecorder.player_pos(f, fi) if fi >= 0 else bp
			pos = pp + Vector3(-g * 4.0, 1.6, 5.2)
			look = pp.lerp(bp, 0.3) + Vector3(0, 1.1, 0)
			fv = 34.0
		"high":
			pos = Vector3(bp.x - g * 20.0, 24.0, clampf(bp.z - 16.0, -FieldDims.HALF_WIDTH - 6.0, FieldDims.HALF_WIDTH))
			look = Vector3(bp.x, 0.0, bp.z)
			fv = 42.0
		"tele":
			var fr := CameraRig.frame(CameraRig.Mode.TELE, Vector3(bp.x, 0, bp.z), bp, Vector3(f[4], f[5], f[6]), 12.0, 0.5, 0.3, int(g),
				Vector3.ZERO, camera.gantry_tele, camera.gantry_wide)
			pos = fr["pos"]
			look = fr["look"]
			fv = fr["fov"]
		_:
			var fr2 := CameraRig.frame(CameraRig.Mode.BROADCAST, Vector3(bp.x, 0, bp.z), bp, Vector3(f[4], f[5], f[6]), 8.0, 0.5, 0.35, int(g))
			pos = fr2["pos"]
			look = fr2["look"]
			fv = fr2["fov"]
	if _snap:
		_cam_pos = pos
		_cam_look = look
		_snap = false
	else:
		var k := 1.0 - exp(-5.0 * dt)
		_cam_pos = _cam_pos.lerp(pos, k)
		_cam_look = _cam_look.lerp(look, 1.0 - exp(-8.0 * dt))
	camera.place(_cam_pos, _cam_look, fv)


func _build_ui(title: String) -> void:
	_layer = CanvasLayer.new()
	_layer.layer = 35
	add_child(_layer)
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(root)
	for top in [true, false]:
		var bar := ColorRect.new()
		bar.color = Color(0, 0, 0, 0.92)
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if top:
			bar.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
		else:
			bar.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
		bar.custom_minimum_size = Vector2(0, 74)
		bar.offset_bottom = 74 if top else 0
		bar.offset_top = 0 if top else -74
		root.add_child(bar)
		_bars.append(bar)
	var badge := PanelContainer.new()
	badge.add_theme_stylebox_override("panel", UITheme.skew_box(UITheme.ACCENT))
	badge.position = Vector2(64, 104)
	var bl := UITheme.display(title, 34, UITheme.BG)
	badge.add_child(bl)
	root.add_child(badge)
	var info := PanelContainer.new()
	info.add_theme_stylebox_override("panel", UITheme.panel_box(UITheme.PANEL))
	info.position = Vector2(64, 160)
	var iv := VBoxContainer.new()
	iv.add_theme_constant_override("separation", 0)
	_badge_angle = UITheme.label("", 22, UITheme.TEXT, 700)
	iv.add_child(_badge_angle)
	_badge_speed = UITheme.caption("", 18, UITheme.ACCENT)
	iv.add_child(_badge_speed)
	info.add_child(iv)
	root.add_child(info)
	_title = UITheme.label("", 24, UITheme.TEXT, 600)
	_title.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_title.offset_top = -62
	_title.offset_bottom = -20
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(_title)
	var hint := UITheme.caption("ANY BUTTON  ·  " + ("Skip replay" if skip_all else "Next clip   ·   ESC  End"), 16, UITheme.TEXT_DIM)
	hint.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	hint.offset_left = -420
	hint.offset_right = -48
	hint.offset_top = 26
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	root.add_child(hint)
	_flash = ColorRect.new()
	_flash.color = Color(1, 1, 1, 0)
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_flash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(_flash)


## The standard instant replay of a goal at time tg (three angles).
static func goal_segments(clip: Array, tg: float, scorer_index: int, goal_side: float, title: String) -> Array:
	return [
		{"clip": clip, "t0": tg - 5.0, "t1": tg + 0.9, "speed": 1.0, "angle": "broadcast", "goal_side": goal_side, "title": title},
		{"clip": clip, "t0": tg - 2.2, "t1": tg + 0.7, "speed": 0.35, "angle": "behind_goal", "goal_side": goal_side, "title": title},
		{"clip": clip, "t0": tg - 1.4, "t1": tg + 0.5, "speed": 0.5, "angle": "player" if scorer_index >= 0 else "high",
			"focus": scorer_index, "goal_side": goal_side, "title": title},
	]


## Highlight reel: each clip from the main camera; goals add a slow-motion angle.
static func reel_segments(clips: Array) -> Array:
	var out := []
	for c: Dictionary in clips:
		var fr: Array = c["frames"]
		if fr.is_empty():
			continue
		var t := float(c["time"])
		var g := 1.0 if ReplayRecorder.ball_pos(fr[fr.size() - 1]).x >= 0.0 else -1.0
		var title := "%d'  %s" % [int(c["minute"]), str(c["label"])]
		var t0 := maxf(t - 5.0, ReplayRecorder.frame_time(fr[0]))
		out.append({"clip": fr, "t0": t0, "t1": t + 1.2, "speed": 1.0, "angle": "broadcast", "goal_side": g, "title": title})
		if str(c["kind"]) == "goal":
			out.append({"clip": fr, "t0": t - 1.8, "t1": t + 0.6, "speed": 0.4, "angle": "behind_goal", "goal_side": g, "title": title})
	return out
