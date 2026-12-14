class_name HUD
extends CanvasLayer
## In-game overlay, broadcast style:
##   top-left   scoreboard (clock, teams, score, added time) + phase strip
##              and the referee / match-event feed below it;
##   centre     big announcements (GOAL, PENALTY, ...);
##   bottom     controlled-player card (number, name, stamina), segmented
##              kick-power meter, substitution card and radar.
## Training drills use the drill card instead of the scoreboard.

const FEED_MAX := 3
const FEED_SECONDS := 4.0

var _title: Label
var _subtitle: Label
var _stats: Label
var _timer: Label
var _ann_box: Control
var _announce: Label
var _announce_sub: Label
var _announce_band: ColorRect
var _announce_tw: Tween
var _player_name: Label
var _player_num: Label
var _player_pos: Label
var _player_num_box: PanelContainer
var _stamina: ProgressBar
var _power_box: Control
var _power_cells: Array[ColorRect] = []
var _power_label: Label
var _help: PanelContainer
var _toast: Label
var _toast_tw: Tween
var minimap: Minimap
var _card: PanelContainer
var _player_card: PanelContainer
var _help_label: Label
var _score_box: Control
var _score_home: Label
var _score_away: Label
var _score_value: Label
var _clock: Label
var _added: Label
var _home_bar: ColorRect
var _away_bar: ColorRect
var _phase_box: PanelContainer
var _phase_label: Label
var _feed: VBoxContainer
var _sub_card: PanelContainer
var _sub_team: Label
var _sub_chip: ColorRect
var _sub_off: Label
var _sub_on: Label
var _sub_tw: Tween
var _cut: ColorRect
var _match_mode := false
var _root: Control
var _team_colors := [Color.WHITE, Color.WHITE]


func _ready() -> void:
	layer = 10
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.theme = UITheme.get_theme()
	add_child(_root)
	_build_drill_card()
	_build_scoreboard()
	_build_announce()
	_build_player_card()
	_build_power()
	_build_sub_card()
	# Radar (bottom-right)
	minimap = Minimap.new()
	place(minimap, Control.PRESET_BOTTOM_RIGHT, Vector2(-372, -250), Vector2(324, 210))
	minimap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(minimap)
	_build_help()
	# Toast: small feedback for the user's own actions (lower centre)
	_toast = UITheme.display("", 30, UITheme.TEXT, 700)
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	place(_toast, Control.PRESET_CENTER_BOTTOM, Vector2(-400, -250), Vector2(800, 44))
	_toast.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.75))
	_toast.add_theme_constant_override("outline_size", 8)
	_toast.modulate.a = 0.0
	_root.add_child(_toast)
	# Black flash used to hide set-piece repositioning.
	_cut = ColorRect.new()
	_cut.color = Color(UITheme.BG, 0.0)
	_cut.set_anchors_preset(Control.PRESET_FULL_RECT)
	_cut.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_cut)


## Anchors `c` to `preset` and offsets it by `offset` (relative to the anchor).
static func place(c: Control, preset: int, offset: Vector2, sz: Vector2) -> void:
	c.set_anchors_preset(preset)
	c.offset_left = offset.x
	c.offset_top = offset.y
	if sz != Vector2.ZERO:
		c.offset_right = offset.x + sz.x
		c.offset_bottom = offset.y + sz.y


static func _mono() -> Font:
	return UITheme.mono()


static func _flat(c: Color, ml := 14, mr := 14, mt := 6, mb := 6) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = c
	s.content_margin_left = ml
	s.content_margin_right = mr
	s.content_margin_top = mt
	s.content_margin_bottom = mb
	return s


# ------------------------------------------------------------------ build
func _build_drill_card() -> void:
	_card = PanelContainer.new()
	_card.position = Vector2(48, 40)
	_card.add_theme_stylebox_override("panel", _flat(Color(UITheme.BG, 0.86), 22, 26, 14, 16))
	_root.add_child(_card)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	_card.add_child(v)
	v.add_child(UITheme.caption("Training", 15, UITheme.ACCENT))
	_title = UITheme.display("TRAINING", 40, UITheme.TEXT, 700)
	v.add_child(_title)
	_subtitle = UITheme.label("", 17, UITheme.TEXT_DIM)
	v.add_child(_subtitle)
	v.add_child(UITheme.accent_bar(48, 3))
	_stats = UITheme.display("", 26, UITheme.TEXT, 600)
	v.add_child(_stats)
	# Drill timer (top-centre)
	_timer = UITheme.display("", 56, UITheme.ACCENT, 700)
	_timer.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	place(_timer, Control.PRESET_CENTER_TOP, Vector2(-140, 30), Vector2(280, 70))
	_timer.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.6))
	_timer.add_theme_constant_override("outline_size", 8)
	_root.add_child(_timer)


func _build_scoreboard() -> void:
	var v := VBoxContainer.new()
	v.position = Vector2(48, 40)
	v.add_theme_constant_override("separation", 0)
	v.visible = false
	_root.add_child(v)
	_score_box = v
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 0)
	v.add_child(h)
	var clock_box := PanelContainer.new()
	clock_box.add_theme_stylebox_override("panel", _flat(Color(0.02, 0.025, 0.03, 0.92), 16, 16, 4, 4))
	h.add_child(clock_box)
	var ch := HBoxContainer.new()
	ch.add_theme_constant_override("separation", 8)
	clock_box.add_child(ch)
	_clock = UITheme.display("00:00", 34, UITheme.TEXT, 600)
	_clock.custom_minimum_size = Vector2(96, 0)
	_clock.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ch.add_child(_clock)
	_added = UITheme.display("", 26, UITheme.BG, 700)
	var ab := _flat(UITheme.ACCENT, 8, 8, 0, 0)
	_added.add_theme_stylebox_override("normal", ab)
	_added.visible = false
	_added.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	ch.add_child(_added)
	var teams := PanelContainer.new()
	teams.add_theme_stylebox_override("panel", _flat(Color(UITheme.SURFACE, 0.94), 0, 0, 0, 0))
	h.add_child(teams)
	var th := HBoxContainer.new()
	th.add_theme_constant_override("separation", 0)
	teams.add_child(th)
	_home_bar = UITheme.color_chip(Color.WHITE, 8, 48)
	th.add_child(_home_bar)
	_score_home = UITheme.display("HOM", 34, UITheme.TEXT, 700)
	_score_home.custom_minimum_size = Vector2(96, 0)
	_score_home.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	th.add_child(_score_home)
	var sc := PanelContainer.new()
	sc.add_theme_stylebox_override("panel", _flat(UITheme.ACCENT, 16, 16, 0, 0))
	th.add_child(sc)
	_score_value = UITheme.display("0-0", 36, UITheme.BG, 800)
	_score_value.custom_minimum_size = Vector2(76, 0)
	_score_value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_score_value.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	sc.add_child(_score_value)
	_score_away = UITheme.display("AWY", 34, UITheme.TEXT, 700)
	_score_away.custom_minimum_size = Vector2(96, 0)
	_score_away.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	th.add_child(_score_away)
	_away_bar = UITheme.color_chip(Color.WHITE, 8, 48)
	th.add_child(_away_bar)
	_phase_box = PanelContainer.new()
	_phase_box.add_theme_stylebox_override("panel", _flat(Color(UITheme.ACCENT2, 0.92), 14, 14, 2, 2))
	_phase_box.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_phase_box.visible = false
	v.add_child(_phase_box)
	_phase_label = UITheme.caption("", 15, UITheme.BG)
	_phase_box.add_child(_phase_label)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 10)
	v.add_child(gap)
	_feed = VBoxContainer.new()
	_feed.add_theme_constant_override("separation", 6)
	v.add_child(_feed)


func _build_announce() -> void:
	_ann_box = Control.new()
	_ann_box.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ann_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ann_box.modulate.a = 0.0
	_root.add_child(_ann_box)
	_announce_band = ColorRect.new()
	_announce_band.color = Color(UITheme.BG, 0.78)
	place(_announce_band, Control.PRESET_CENTER_LEFT, Vector2(0, -110), Vector2.ZERO)
	_announce_band.anchor_right = 1.0
	_announce_band.offset_right = 0
	_announce_band.offset_bottom = 110
	_ann_box.add_child(_announce_band)
	var v := VBoxContainer.new()
	v.set_anchors_preset(Control.PRESET_CENTER)
	place(v, Control.PRESET_CENTER, Vector2(-700, -112), Vector2(1400, 224))
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", -10)
	_ann_box.add_child(v)
	_announce = UITheme.display("", 150, UITheme.ACCENT, 800)
	_announce.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_announce)
	_announce_sub = UITheme.display("", 34, UITheme.TEXT, 600)
	_announce_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_announce_sub)


func _build_player_card() -> void:
	var pc := PanelContainer.new()
	_player_card = pc
	place(pc, Control.PRESET_BOTTOM_LEFT, Vector2(48, -140), Vector2(430, 96))
	pc.add_theme_stylebox_override("panel", _flat(Color(UITheme.BG, 0.86), 0, 20, 0, 0))
	_root.add_child(pc)
	var ph := HBoxContainer.new()
	ph.add_theme_constant_override("separation", 16)
	pc.add_child(ph)
	_player_num_box = PanelContainer.new()
	_player_num_box.add_theme_stylebox_override("panel", _flat(UITheme.ACCENT, 10, 10, 0, 0))
	_player_num_box.custom_minimum_size = Vector2(88, 96)
	ph.add_child(_player_num_box)
	_player_num = UITheme.display("9", 56, UITheme.BG, 800)
	_player_num.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_player_num.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_player_num_box.add_child(_player_num)
	var pv := VBoxContainer.new()
	pv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pv.alignment = BoxContainer.ALIGNMENT_CENTER
	pv.add_theme_constant_override("separation", 2)
	ph.add_child(pv)
	_player_pos = UITheme.caption("", 14, UITheme.ACCENT)
	pv.add_child(_player_pos)
	_player_name = UITheme.display("Player", 30, UITheme.TEXT, 700)
	_player_name.clip_text = true
	_player_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	pv.add_child(_player_name)
	_stamina = ProgressBar.new()
	_stamina.custom_minimum_size = Vector2(280, 8)
	_stamina.show_percentage = false
	_stamina.max_value = 1.0
	_stamina.add_theme_stylebox_override("background", _flat(Color(1, 1, 1, 0.12), 0, 0, 0, 0))
	pv.add_child(_stamina)


func _build_power() -> void:
	_power_box = VBoxContainer.new()
	place(_power_box, Control.PRESET_CENTER_BOTTOM, Vector2(-250, -150), Vector2(500, 62))
	_power_box.add_theme_constant_override("separation", 6)
	_root.add_child(_power_box)
	_power_label = UITheme.caption("SHOT", 18, UITheme.TEXT)
	_power_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_power_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
	_power_label.add_theme_constant_override("outline_size", 6)
	_power_box.add_child(_power_label)
	var cells := HBoxContainer.new()
	cells.add_theme_constant_override("separation", 3)
	_power_box.add_child(cells)
	for i in 20:
		var c := ColorRect.new()
		c.custom_minimum_size = Vector2(22, 16)
		c.color = Color(0, 0, 0, 0.5)
		cells.add_child(c)
		_power_cells.append(c)
	_power_box.visible = false


func _build_sub_card() -> void:
	_sub_card = PanelContainer.new()
	place(_sub_card, Control.PRESET_BOTTOM_RIGHT, Vector2(-372, -420), Vector2(324, 150))
	_sub_card.add_theme_stylebox_override("panel", _flat(Color(UITheme.BG, 0.9), 0, 18, 0, 12))
	_sub_card.modulate.a = 0.0
	_root.add_child(_sub_card)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 14)
	_sub_card.add_child(h)
	_sub_chip = UITheme.color_chip(Color.WHITE, 8, 120)
	h.add_child(_sub_chip)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(v)
	var top := HBoxContainer.new()
	v.add_child(top)
	var cap := UITheme.caption("Substitution", 15, UITheme.ACCENT)
	cap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(cap)
	_sub_team = UITheme.caption("", 15, UITheme.TEXT_DIM)
	top.add_child(_sub_team)
	var on_row := HBoxContainer.new()
	on_row.add_theme_constant_override("separation", 8)
	v.add_child(on_row)
	on_row.add_child(UITheme.display("▲", 22, UITheme.ACCENT2, 700))
	_sub_on = UITheme.display("", 28, UITheme.TEXT, 700)
	_sub_on.clip_text = true
	on_row.add_child(_sub_on)
	var off_row := HBoxContainer.new()
	off_row.add_theme_constant_override("separation", 8)
	v.add_child(off_row)
	off_row.add_child(UITheme.display("▼", 22, UITheme.DANGER, 700))
	_sub_off = UITheme.display("", 24, UITheme.TEXT_DIM, 600)
	_sub_off.clip_text = true
	off_row.add_child(_sub_off)


func _build_help() -> void:
	_help = PanelContainer.new()
	place(_help, Control.PRESET_TOP_RIGHT, Vector2(-520, 40), Vector2(472, 0))
	_help.add_theme_stylebox_override("panel", _flat(Color(UITheme.BG, 0.72), 18, 18, 12, 14))
	_root.add_child(_help)
	var hv := VBoxContainer.new()
	hv.add_theme_constant_override("separation", 6)
	_help.add_child(hv)
	hv.add_child(UITheme.caption("Controls", 15, UITheme.ACCENT))
	_help_label = UITheme.label(_help_text(false), 14, UITheme.TEXT, 500)
	_help_label.add_theme_font_override("font", _mono())
	hv.add_child(_help_label)
	var gs := get_node_or_null("/root/GameSettings")
	_help.visible = gs == null or gs.show_help
	if gs != null:
		gs.changed.connect(func() -> void:
			_help.visible = gs.show_help
			refresh_help(_match_mode))


# ------------------------------------------------------------------ API
func _help_text(match_mode: bool) -> String:
	var gs := get_node_or_null("/root/GameSettings")
	return gs.help_lines(match_mode) if gs != null else ""


func refresh_help(match_mode: bool) -> void:
	_match_mode = match_mode
	_help_label.text = _help_text(match_mode)


## Match mode: scoreboard instead of the drill card.
func setup_match(home: String, away: String, home_color: Color, away_color: Color) -> void:
	_card.visible = false
	_score_box.visible = true
	_score_home.text = home
	_score_away.text = away
	_home_bar.color = home_color
	_away_bar.color = away_color
	_team_colors = [home_color, away_color]
	refresh_help(true)


## Instant black, then fade back in (a broadcast-style cut).
func cut_flash() -> void:
	_cut.color.a = 1.0
	var tw := create_tween()
	tw.tween_interval(0.08)
	tw.tween_property(_cut, "color:a", 0.0, 0.35)


## `clock` is MatchRules.clock_text() ("12:34" or "45+2'"); `added_board` is
## the announced stoppage (minutes) shown in the last minute of a half (0 = none).
func set_score(home: int, away: int, clock: String, phase_text: String, added_board := 0) -> void:
	_score_value.text = "%d-%d" % [home, away]
	if clock.contains("+"):
		_clock.text = clock.get_slice("+", 0) + "'"
		_added.text = "+" + clock.get_slice("+", 1).trim_suffix("'")
		_added.visible = true
	else:
		_clock.text = clock
		_added.visible = added_board > 0
		_added.text = "+%d" % added_board
	_phase_label.text = phase_text.to_upper()
	_phase_box.visible = phase_text != ""


## Matches: the controls panel shows for the first seconds, then fades out so
## it does not cover the pitch (H brings it back; the setting is unchanged).
func auto_hide_help(seconds: float) -> void:
	if not _help.visible:
		return
	get_tree().create_timer(seconds).timeout.connect(func() -> void:
		if not is_instance_valid(_help) or not _help.visible:
			return
		var tw := create_tween()
		tw.tween_property(_help, "modulate:a", 0.0, 0.6)
		tw.tween_callback(func() -> void:
			_help.visible = false
			_help.modulate.a = 1.0
			toast("H · CONTROLS", UITheme.TEXT_DIM)))


func toggle_help() -> void:
	_help.visible = not _help.visible
	var gs := get_node_or_null("/root/GameSettings")
	if gs != null:
		gs.show_help = _help.visible
		gs.save_settings()


func set_title(title: String, subtitle: String) -> void:
	_title.text = title.to_upper()
	_subtitle.text = subtitle


func set_stats(text: String) -> void:
	_stats.text = text


func set_timer(seconds: float) -> void:
	if seconds < 0.0:
		_timer.text = ""
		return
	var s := int(ceil(seconds))
	_timer.text = "%d:%02d" % [s / 60, s % 60]
	_timer.add_theme_color_override("font_color", UITheme.DANGER if seconds < 10.0 else UITheme.ACCENT)


func set_player(p: FootballPlayer) -> void:
	_player_card.visible = p != null
	if p == null:
		return
	_player_name.text = p.display_name
	_player_num.text = str(p.shirt_number)
	var tc: Color = _team_colors[p.team_id % 2] if _match_mode else UITheme.ACCENT
	_player_num_box.add_theme_stylebox_override("panel", _flat(tc, 10, 10, 0, 0))
	_player_num.add_theme_color_override("font_color", Color.WHITE if tc.get_luminance() < 0.55 else UITheme.BG)
	_player_pos.text = ("GOALKEEPER" if p.role == FootballPlayer.Role.GOALKEEPER else "STAMINA %d%%" % int(round(p.stamina * 100.0)))
	_stamina.value = p.stamina
	var col := UITheme.ACCENT if p.stamina > 0.6 else (UITheme.WARN if p.stamina > 0.35 else UITheme.DANGER)
	_stamina.add_theme_stylebox_override("fill", _flat(col, 0, 0, 0, 0))


func set_charge(kind: int, value: float, visible_now: bool) -> void:
	_power_box.visible = visible_now
	if not visible_now:
		return
	_power_label.text = KickRequest.kind_name(kind).to_upper()
	var lit := int(round(value * _power_cells.size()))
	for i in _power_cells.size():
		var t := float(i) / (_power_cells.size() - 1)
		var c := UITheme.ACCENT2.lerp(UITheme.ACCENT, clampf(t / 0.7, 0.0, 1.0))
		if t > 0.85:
			c = UITheme.DANGER
		_power_cells[i].color = c if i < lit else Color(0, 0, 0, 0.5)


func announce(text: String, sub: String = "", color: Color = UITheme.ACCENT, duration := 2.0) -> void:
	_announce.text = text
	_announce.add_theme_color_override("font_color", color)
	_announce_sub.text = sub
	if _announce_tw != null:
		_announce_tw.kill()
	_ann_box.modulate.a = 0.0
	if UITheme.reduce_motion:
		_ann_box.modulate.a = 1.0
		_announce_tw = create_tween()
		_announce_tw.tween_interval(duration + 0.3)
		_announce_tw.tween_property(_ann_box, "modulate:a", 0.0, 0.2)
		return
	_announce.pivot_offset = _announce.size * 0.5
	_announce.scale = Vector2(1.35, 1.35)
	_announce_band.scale = Vector2(1.0, 0.0)
	_announce_band.pivot_offset = Vector2(0, 110)
	_announce_tw = create_tween().set_parallel(true)
	_announce_tw.tween_property(_ann_box, "modulate:a", 1.0, 0.15)
	_announce_tw.tween_property(_announce_band, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_announce_tw.tween_property(_announce, "scale", Vector2.ONE, 0.4).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_announce_tw.chain().tween_interval(duration)
	_announce_tw.chain().tween_property(_ann_box, "modulate:a", 0.0, 0.35)


## Feedback for the user's own actions ("TACKLE WON", camera changes, ...).
var _caption: PanelContainer
var _caption_label: Label
var _caption_tag: Label
var _caption_tw: Tween


## Commentary / stadium-announcer subtitle (bottom centre, fades out).
func caption(text: String, tag := "COMMENTARY", seconds := 4.5) -> void:
	if _caption == null:
		_caption = PanelContainer.new()
		_caption.add_theme_stylebox_override("panel", UITheme.panel_box(UITheme.PANEL))
		_caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 14)
		_caption_tag = UITheme.caption("", 15, UITheme.ACCENT)
		h.add_child(_caption_tag)
		_caption_label = UITheme.label("", 23, UITheme.TEXT, 500)
		h.add_child(_caption_label)
		_caption.add_child(h)
		_caption.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
		_caption.grow_horizontal = Control.GROW_DIRECTION_BOTH
		_caption.grow_vertical = Control.GROW_DIRECTION_BEGIN
		_caption.offset_bottom = -170
		_root.add_child(_caption)
	_caption_tag.text = tag
	_caption_label.text = text
	_caption.reset_size()
	_caption.offset_left = -_caption.size.x * 0.5
	_caption.offset_right = _caption.size.x * 0.5
	_caption.modulate.a = 1.0
	_caption.visible = true
	if _caption_tw != null:
		_caption_tw.kill()
	_caption_tw = create_tween()
	_caption_tw.tween_interval(seconds)
	_caption_tw.tween_property(_caption, "modulate:a", 0.0, 0.4)


func toast(text: String, color: Color = UITheme.TEXT) -> void:
	_toast.text = text
	_toast.add_theme_color_override("font_color", color)
	if _toast_tw != null:
		_toast_tw.kill()
	_toast.modulate.a = 1.0
	_toast_tw = create_tween()
	_toast_tw.tween_interval(1.1)
	_toast_tw.tween_property(_toast, "modulate:a", 0.0, 0.4)


## Referee / match-event notification under the scoreboard (or the drill card).
## `tag` is the short coloured label (FOUL, OFFSIDE, CORNER, ...).
func event(tag: String, text: String, color: Color = UITheme.TEXT) -> void:
	if not _score_box.visible:
		toast(("%s · %s" % [tag, text]) if text != "" else tag, color)
		return
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 0)
	var tg := PanelContainer.new()
	tg.add_theme_stylebox_override("panel", _flat(color, 12, 12, 3, 3))
	var tl := UITheme.caption(tag, 15, UITheme.BG if color.get_luminance() > 0.45 else Color.WHITE)
	tg.add_child(tl)
	row.add_child(tg)
	if text != "":
		var bx := PanelContainer.new()
		bx.add_theme_stylebox_override("panel", _flat(Color(UITheme.BG, 0.86), 12, 14, 3, 3))
		bx.add_child(UITheme.display(text, 22, UITheme.TEXT, 600))
		row.add_child(bx)
	_feed.add_child(row)
	while _feed.get_child_count() > FEED_MAX:
		var old := _feed.get_child(0)
		_feed.remove_child(old)
		old.queue_free()
	if not UITheme.reduce_motion:
		row.modulate.a = 0.0
		var tw0 := row.create_tween()
		tw0.tween_property(row, "modulate:a", 1.0, 0.15)
	var tw := row.create_tween()
	tw.tween_interval(FEED_SECONDS)
	tw.tween_property(row, "modulate:a", 0.0, 0.4)
	tw.tween_callback(row.queue_free)


func substitution(team_short: String, color: Color, off_name: String, on_name: String) -> void:
	_sub_chip.color = color
	_sub_team.text = team_short
	_sub_on.text = on_name
	_sub_off.text = off_name
	if _sub_tw != null:
		_sub_tw.kill()
	_sub_tw = create_tween()
	if UITheme.reduce_motion:
		_sub_card.modulate.a = 1.0
	else:
		var end := -372.0   # base offset (a killed tween may have left it mid-slide)
		_sub_card.offset_left = end + 60
		_sub_card.modulate.a = 0.0
		_sub_tw.set_parallel(true)
		_sub_tw.tween_property(_sub_card, "modulate:a", 1.0, 0.2)
		_sub_tw.tween_property(_sub_card, "offset_left", end, 0.25).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_sub_tw.chain().tween_interval(4.5)
	_sub_tw.chain().tween_property(_sub_card, "modulate:a", 0.0, 0.4)
