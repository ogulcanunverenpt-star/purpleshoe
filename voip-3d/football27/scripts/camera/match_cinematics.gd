class_name MatchCinematics
extends Node
## Match cut-scenes directed with the gameplay camera:
##  * walk_out(): teams walk out of the tunnel, line up along a line for the
##    team-sheet presentation, then close-ups of each side's key player.
##    Players are posed directly (the simulation is paused by the session);
##    their kick-off state is snapshotted and restored afterwards.
##  * celebrate(): close follow shot of the goal scorer (simulation running).
##  * break_shot(): high orbit over the stadium with a lower third (half-time
##    / full-time).
##  * potm(): player-of-the-match close-up with a rating card.
## Every sequence is skippable (any button) and calls `done` when it ends.

signal finished

var camera: CameraRig
var players: Array = []
var ball: Ball
var teams: Array = []
var stadium: StadiumBuilder
var active := false
## Players are posed by this node (walk-out); the session must not tick.
var posing := false

var _shots: Array = []
var _shot := -1
var _t := 0.0
var _done: Callable
var _live := PackedFloat32Array()
var _layer: CanvasLayer
var _root: Control
var _fade: ColorRect
var _lower: PanelContainer
var _lower_title: Label
var _lower_sub: Label
var _sheet: PanelContainer
var _grace := 0.0
var _follow: FootballPlayer = null
var _follow_left := 0.0
var _cam_pos := Vector3.ZERO
var _cam_look := Vector3.ZERO


# ------------------------------------------------------------------ public
func walk_out(stars: Array, done: Callable) -> void:
	_live = ReplayRecorder.capture(0.0, players, ball)
	posing = true
	var front := stadium.style.ring_half().y if stadium != null and stadium.style != null else FieldDims.HALF_WIDTH + 8.0
	var home := _team_players(0)
	var away := _team_players(1)
	var walk_speed := 1.55
	# Columns start inside the tunnel; keepers lead.
	var shots := []
	shots.append({"dur": 7.0, "title": "%s  v  %s" % [teams[0].team_name.to_upper(), teams[1].team_name.to_upper()],
		"sub": (teams[0].stadium_name + "  ·  " if teams[0].stadium_name != "" else "") + "The teams are walking out",
		"pose": func(t: float) -> void:
			for c in 2:
				var col: Array = home if c == 0 else away
				for i in col.size():
					var p: FootballPlayer = col[i]
					var z := -front + 1.0 - i * 1.35 + walk_speed * t
					_pose(p, Vector3(-0.85 if c == 0 else 0.85, 0.0, minf(z, -FieldDims.HALF_WIDTH + 3.0)), Vector3(0, 0, 1), walk_speed if z < -FieldDims.HALF_WIDTH + 3.0 else 0.0),
		"cam": func(t: float) -> Array:
			var lead := -front + 1.0 + walk_speed * t
			return [Vector3(2.6 - t * 0.25, 1.55, minf(lead + 7.0, -FieldDims.HALF_WIDTH + 9.0)), Vector3(0.0, 1.3, lead - 2.0), 42.0]})
	# Line-up along the halfway line, facing the broadcast side.
	var line_z := -10.0
	var lineup_pose := func(_t2: float) -> void:
		for c in 2:
			var col: Array = home if c == 0 else away
			for i in col.size():
				var x := (-1.2 - i * 1.15) if c == 0 else (1.2 + i * 1.15)
				_pose(col[i], Vector3(x, 0.0, line_z), Vector3(0, 0, 1), 0.0)
	shots.append({"dur": 5.0, "cut": true, "sheet": 0, "pose": lineup_pose, "title": teams[0].team_name.to_upper(), "sub": "Starting line-up · " + teams[0].formation_id,
		"cam": func(t: float) -> Array:
			var x := lerpf(-11.5, -3.0, t / 5.0)
			return [Vector3(x, 1.6, line_z + 5.0), Vector3(x - 1.0, 1.35, line_z), 38.0]})
	shots.append({"dur": 5.0, "sheet": 1, "pose": lineup_pose, "title": teams[1].team_name.to_upper(), "sub": "Starting line-up · " + teams[1].formation_id,
		"cam": func(t: float) -> Array:
			var x := lerpf(3.0, 11.5, t / 5.0)
			return [Vector3(x, 1.6, line_z + 5.0), Vector3(x + 1.0, 1.35, line_z), 38.0]})
	for s: Dictionary in stars:
		var sp: FootballPlayer = s["player"]
		if sp == null:
			continue
		shots.append({"dur": 3.0, "cut": true, "pose": lineup_pose, "title": "%d  %s" % [sp.shirt_number, sp.display_name.to_upper()],
			"sub": str(s.get("caption", "Key player")),
			"cam": func(t: float) -> Array:
				var head := sp.position + Vector3(0, 1.62 * sp.height_scale, 0)
				return [head + Vector3(0.35 - t * 0.12, 0.02, 2.3 - t * 0.15), head + Vector3(0, -0.04, 0), 30.0]})
	_run(shots, done)


func celebrate(scorer: FootballPlayer, secs: float) -> void:
	if scorer == null or active:
		return
	_follow = scorer
	_follow_left = secs
	camera.cinematic = true
	var p := scorer.position
	_cam_pos = p + Vector3(-4.0, 1.8, 6.5)
	_cam_look = p + Vector3(0, 1.2, 0)


func end_celebration() -> void:
	if _follow != null:
		_follow = null
		if not active:
			camera.resume(true)


func break_shot(title: String, sub: String, done: Callable) -> void:
	var outer := stadium.outer_half() if stadium != null else Vector2(90, 70)
	var top := stadium.roof_top() if stadium != null else 30.0
	var r := maxf(outer.x, outer.y) * 1.3
	_run([{"dur": 4.2, "title": title, "sub": sub, "big": true,
		"cam": func(t: float) -> Array:
			var a := deg_to_rad(110.0 + t * 7.0)
			return [Vector3(cos(a) * r, top + 34.0 - t, sin(a) * r * 0.85), Vector3(0, 0, 0), 46.0]}], done)


func potm(p: FootballPlayer, row: Dictionary, done: Callable) -> void:
	if p == null:
		done.call()
		return
	var am := p.model as AvatarModel
	if am != null:
		am.emote("fb_celebrate_point", 5.0)
	var goals := int(row.get("goals", 0))
	var sub := "%s  ·  Rating %.1f%s" % [teams[p.team_id].team_name, float(row.get("rating", 0.0)),
		("  ·  %d goal%s" % [goals, "" if goals == 1 else "s"]) if goals > 0 else ""]
	_run([{"dur": 4.0, "cut": true, "title": "PLAYER OF THE MATCH", "sub": "%s   %s" % [p.display_name.to_upper(), sub], "big": true,
		"cam": func(t: float) -> Array:
			var head := p.position + Vector3(0, 1.55 * p.height_scale, 0)
			var fwd := Vector3(p.facing.x, 0, p.facing.z).normalized() if p.facing.length() > 0.1 else Vector3(0, 0, 1)
			var side := Vector3(fwd.z, 0, -fwd.x)
			return [head + fwd * (2.6 - t * 0.2) + side * 0.6, head - Vector3(0, 0.15, 0), 32.0]}], done)


func skip() -> void:
	if active:
		_finish()


# ------------------------------------------------------------------ core
func _run(shots: Array, done: Callable) -> void:
	_follow = null
	_shots = shots
	_done = done
	active = true
	camera.cinematic = true
	_grace = 0.3
	_build_ui()
	_start(0)


func _start(i: int) -> void:
	if i >= _shots.size():
		_finish()
		return
	_shot = i
	_t = 0.0
	var s: Dictionary = _shots[i]
	_lower_title.text = str(s.get("title", ""))
	_lower_sub.text = str(s.get("sub", ""))
	_lower_title.add_theme_font_size_override("font_size", 56 if s.get("big", false) else 40)
	_lower.visible = _lower_title.text != ""
	_show_sheet(int(s.get("sheet", -1)))
	if s.get("cut", false):
		_fade.color.a = 1.0
		_fade.create_tween().tween_property(_fade, "color:a", 0.0, 0.35)
	UITheme.reveal(_lower, Vector2(-30, 0), 0.25)
	_update(0.0, true)


func _finish() -> void:
	active = false
	if posing:
		posing = false
		ReplayRecorder.apply(_live, players, ball)
		for p: FootballPlayer in players:
			p.reset_physics_interpolation()
	if _layer != null:
		_layer.queue_free()
		_layer = null
	camera.resume(true)
	finished.emit()
	if _done.is_valid():
		var d := _done
		_done = Callable()
		d.call()


func _process(dt: float) -> void:
	if active:
		return
	if _follow != null:
		_follow_left -= dt
		if _follow_left <= 0.0:
			end_celebration()
			return
		var p := _follow.get_global_transform_interpolated().origin
		var want := p + Vector3(-3.2, 1.7, 5.4)
		_cam_pos = _cam_pos.lerp(want, 1.0 - exp(-3.0 * dt))
		_cam_look = _cam_look.lerp(p + Vector3(0, 1.15, 0), 1.0 - exp(-6.0 * dt))
		camera.place(_cam_pos, _cam_look, 36.0)


func _physics_process(dt: float) -> void:
	if not active:
		return
	_grace = maxf(0.0, _grace - dt)
	_t += dt
	var s: Dictionary = _shots[_shot]
	if _t >= float(s["dur"]):
		_start(_shot + 1)
		return
	_update(dt, false)


func _update(dt: float, snap: bool) -> void:
	var s: Dictionary = _shots[_shot]
	if s.has("pose"):
		(s["pose"] as Callable).call(_t)
		for p: FootballPlayer in players:
			if p.model != null and p.visible:
				p.model.animate(maxf(dt, 1.0 / 120.0), p)
		if snap:
			for p: FootballPlayer in players:
				p.reset_physics_interpolation()
	var c: Array = (s["cam"] as Callable).call(_t)
	if snap:
		_cam_pos = c[0]
		_cam_look = c[1]
	else:
		_cam_pos = _cam_pos.lerp(c[0], 1.0 - exp(-8.0 * dt))
		_cam_look = _cam_look.lerp(c[1], 1.0 - exp(-10.0 * dt))
	camera.place(_cam_pos, _cam_look, float(c[2]))


func _unhandled_input(e: InputEvent) -> void:
	if not active or _grace > 0.0:
		return
	if (e is InputEventKey and e.pressed and not e.echo) or (e is InputEventJoypadButton and e.pressed) or (e is InputEventMouseButton and e.pressed):
		get_viewport().set_input_as_handled()
		_finish()


func _pose(p: FootballPlayer, pos: Vector3, facing: Vector3, speed: float) -> void:
	p.position = pos
	p.facing = facing
	p.rotation.y = atan2(facing.x, facing.z)
	p.velocity = facing * speed
	p.action = FootballPlayer.Action.NONE
	p.jump_offset = 0.0


func _team_players(team: int) -> Array:
	var out := []
	for p: FootballPlayer in players:
		if p.team_id == team and p.visible:
			out.append(p)
	out.sort_custom(func(a: FootballPlayer, b: FootballPlayer) -> bool:
		if (a.role == FootballPlayer.Role.GOALKEEPER) != (b.role == FootballPlayer.Role.GOALKEEPER):
			return a.role == FootballPlayer.Role.GOALKEEPER
		return a.shirt_number < b.shirt_number)
	return out


# ------------------------------------------------------------------ UI
func _build_ui() -> void:
	if _layer != null:
		_layer.queue_free()
	_layer = CanvasLayer.new()
	_layer.layer = 34
	add_child(_layer)
	_root = Control.new()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.theme = UITheme.get_theme()
	_layer.add_child(_root)
	for top in [true, false]:
		var bar := ColorRect.new()
		bar.color = Color(0, 0, 0, 0.92)
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE if top else Control.PRESET_BOTTOM_WIDE)
		bar.offset_bottom = 70 if top else 0
		bar.offset_top = 0 if top else -70
		_root.add_child(bar)
	_lower = PanelContainer.new()
	_lower.add_theme_stylebox_override("panel", UITheme.panel_box(UITheme.PANEL))
	_lower.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	_lower.offset_left = 96
	_lower.offset_top = -250
	_lower.offset_bottom = -100
	_lower.grow_vertical = Control.GROW_DIRECTION_BEGIN
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	v.add_child(UITheme.accent_bar(64, 5))
	_lower_title = UITheme.display("", 40, UITheme.TEXT)
	v.add_child(_lower_title)
	_lower_sub = UITheme.label("", 22, UITheme.ACCENT, 600)
	v.add_child(_lower_sub)
	_lower.add_child(v)
	_root.add_child(_lower)
	_sheet = PanelContainer.new()
	_sheet.add_theme_stylebox_override("panel", UITheme.panel_box(UITheme.PANEL))
	_sheet.visible = false
	_root.add_child(_sheet)
	var hint := UITheme.caption("ANY BUTTON  ·  Skip", 16, UITheme.TEXT_DIM)
	hint.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	hint.offset_left = -300
	hint.offset_right = -48
	hint.offset_top = 24
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_root.add_child(hint)
	_fade = ColorRect.new()
	_fade.color = Color(0, 0, 0, 0)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.add_child(_fade)


## Team sheet: XI with numbers, keeper first (right side for the away team).
func _show_sheet(team: int) -> void:
	for c in _sheet.get_children():
		c.queue_free()
	_sheet.visible = team >= 0
	if team < 0:
		return
	var td: TeamData = teams[team]
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	head.add_child(UITheme.color_chip(td.primary_color, 8, 34))
	head.add_child(UITheme.display(td.short_name, 34, UITheme.TEXT))
	v.add_child(head)
	for p: FootballPlayer in _team_players(team):
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 14)
		var num := UITheme.label(str(p.shirt_number), 22, UITheme.ACCENT, 700)
		num.custom_minimum_size = Vector2(36, 0)
		num.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.add_child(num)
		row.add_child(UITheme.label(p.display_name + (" (GK)" if p.role == FootballPlayer.Role.GOALKEEPER else ""), 22, UITheme.TEXT, 500))
		v.add_child(row)
	_sheet.add_child(v)
	if team == 0:
		_sheet.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
		_sheet.offset_left = -470
		_sheet.offset_right = -96
	else:
		_sheet.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
		_sheet.offset_left = -470
		_sheet.offset_right = -96
	_sheet.offset_top = -260
	_sheet.offset_bottom = 200
	UITheme.reveal(_sheet, Vector2(30, 0), 0.25)
