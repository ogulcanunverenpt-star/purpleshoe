extends CanvasLayer
## Scene transitions (wipe + fade), the loading screen, and parameters for
## the next scene.

const MENU := "res://football27/scenes/main_menu.tscn"
const TRAINING := "res://football27/scenes/training.tscn"
const MATCH := "res://football27/scenes/match.tscn"
const INSPECT := "res://football27/scenes/player_inspect.tscn"
const TIPS := [
	"Hold a kick button to charge power — release to strike. Over-charged shots fly high.",
	"Lob from wide in the final third and the game plays a cross into the box.",
	"Through balls lead your team-mate into space: aim them ahead of the runner.",
	"Without the ball, Shoot is a standing tackle and Lob a slide tackle — mistime it from behind and it is a foul.",
	"Players with a weak foot of 1 or 2 stars are much less accurate on their other side.",
	"Difficulty changes how well the computer reads the game — never speed or accuracy.",
	"Composure matters: a calm finisher keeps his accuracy with a defender close.",
	"Make substitutions from the pause menu; they happen at the next stoppage.",
	"Edit squads, takers and formations in TEAM MANAGEMENT — exhibition matches use them.",
	"Tired players lose sprint speed and accuracy. Watch the stamina bar.",
]

var drill_id := "free"
## Exhibition match settings: home / away club index, format, formation,
## real seconds per half, which team the user controls (-1 = watch AI vs AI).
var match_config := {"home": 0, "away": 1, "format": "11v11", "formation": "club",
	"away_formation": "club", "half_seconds": 300.0, "human_team": 0}
## Working copy of the database with pre-match line-up edits (null = shared).
var match_db: FootballDB = null
## Loading-card info for the next scene: {title, caption, crests: [a, b]}.
var loading := {}
## Overlay the main menu should open when it next loads ("tournament", ...).
var menu_open := ""
## Tournament in progress (kept in memory too, so bot runs that never save
## still return to the right table).
var tournament: Tournament = null
## Career in progress (loaded from a save slot by the career screen).
var career: Career = null
## Squad Viewer start (team index, squad index), set by the squad screen.
var inspect_club := -1
var inspect_player := -1
var _fade: ColorRect
var _card: Control
var _busy := false


func _exit_tree() -> void:
	FootballerAvatar.release_caches()


func _ready() -> void:
	layer = 100
	process_mode = Node.PROCESS_MODE_ALWAYS
	_fade = ColorRect.new()
	_fade.color = Color(UITheme.BG, 0.0)
	_fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_fade)


func goto_menu(open := "") -> void:
	menu_open = open
	match_db = null
	_go(MENU, false)


func goto_training(drill: String) -> void:
	drill_id = drill
	var names := {"free": "Training Ground", "shooting": "Shooting Challenge", "1v1": "1v1 Attack", "passing": "Passing Practice",
		"dribbling": "Dribbling Challenge", "freekick": "Free-Kick Practice", "penalty": "Penalty Practice"}
	loading = {"title": names.get(drill, "Training"), "caption": "Training"}
	_go(TRAINING, true)


func goto_inspect(club := -1, player := -1) -> void:
	inspect_club = club
	inspect_player = player
	loading = {"title": "Squad Viewer", "caption": "Team management"}
	_go(INSPECT, true)


func goto_match(config: Dictionary) -> void:
	# Per-match keys never carry over from the previous match.
	for k in ["mode", "knockout", "career", "fitness", "home_id", "away_id", "caption", "tournament_fixture"]:
		match_config.erase(k)
	for k in config:
		match_config[k] = config[k]
	if loading.is_empty():
		loading = {"title": "Match", "caption": "Kick off"}
	_go(MATCH, true)


## Loading card: shown while the next scene builds (stadium, players).
func _build_card() -> Control:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.theme = UITheme.get_theme()
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bg := ColorRect.new()
	bg.color = UITheme.BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(bg)
	# diagonal lime streaks
	var streak := Polygon2D.new()
	streak.color = Color(UITheme.ACCENT, 0.07)
	streak.polygon = PackedVector2Array([Vector2(1180, 0), Vector2(1480, 0), Vector2(900, 1600), Vector2(600, 1600)])
	root.add_child(streak)
	var streak2 := Polygon2D.new()
	streak2.color = Color(UITheme.ACCENT2, 0.05)
	streak2.polygon = PackedVector2Array([Vector2(1540, 0), Vector2(1620, 0), Vector2(1040, 1600), Vector2(960, 1600)])
	root.add_child(streak2)
	var v := VBoxContainer.new()
	v.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	v.offset_left = 96
	v.offset_top = -380
	v.offset_right = 1500
	v.add_theme_constant_override("separation", 10)
	root.add_child(v)
	v.add_child(UITheme.caption(str(loading.get("caption", "")), 18, UITheme.ACCENT))
	var crests: Array = loading.get("crests", [])
	if crests.size() == 2:
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 24)
		h.add_child(TeamCrest.make(crests[0], 92))
		var vs := UITheme.display("VS", 40, UITheme.TEXT_DIM, 700)
		vs.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(vs)
		h.add_child(TeamCrest.make(crests[1], 92))
		v.add_child(h)
	var t := UITheme.display(str(loading.get("title", "")).to_upper(), 72, UITheme.TEXT, 700)
	v.add_child(t)
	v.add_child(UITheme.accent_bar(96, 4))
	var tip := UITheme.label("TIP  ·  " + str(TIPS[randi() % TIPS.size()]), 20, UITheme.TEXT_DIM, 500)
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tip.custom_minimum_size = Vector2(1100, 0)
	v.add_child(tip)
	var load_l := UITheme.caption("Loading", 16, UITheme.TEXT)
	load_l.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	load_l.offset_left = -300
	load_l.offset_top = -96
	load_l.offset_right = -96
	load_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	root.add_child(load_l)
	var bar := ColorRect.new()
	bar.color = Color(1, 1, 1, 0.1)
	bar.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bar.offset_left = 96
	bar.offset_right = -96
	bar.offset_top = -64
	bar.offset_bottom = -60
	root.add_child(bar)
	var fill := ColorRect.new()
	fill.name = "Fill"
	fill.color = UITheme.ACCENT
	fill.size = Vector2(0, 4)
	bar.add_child(fill)
	root.set_meta("fill", fill)
	root.set_meta("bar", bar)
	return root


func _set_progress(p: float) -> void:
	if _card == null:
		return
	var bar: ColorRect = _card.get_meta("bar")
	var fill: ColorRect = _card.get_meta("fill")
	fill.size = Vector2(bar.size.x * clampf(p, 0.0, 1.0), 4)


func _go(path: String, show_card: bool) -> void:
	if _busy:
		return
	_busy = true
	_fade.mouse_filter = Control.MOUSE_FILTER_STOP
	var quick := UITheme.reduce_motion
	var tw := create_tween()
	tw.tween_property(_fade, "color:a", 1.0, 0.05 if quick else 0.22)
	await tw.finished
	if show_card:
		_card = _build_card()
		add_child(_card)
		await get_tree().process_frame
		_set_progress(0.15)
		await get_tree().process_frame   # card is on screen before the heavy build
	get_tree().paused = false
	# Threaded load of the scene resource; the scene's _ready (stadium,
	# players) then runs on the main thread behind the card.
	ResourceLoader.load_threaded_request(path)
	while true:
		var prog := []
		var st := ResourceLoader.load_threaded_get_status(path, prog)
		if st != ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			break
		_set_progress(0.15 + 0.35 * float(prog[0]) if prog.size() > 0 else 0.3)
		await get_tree().process_frame
	var packed := ResourceLoader.load_threaded_get(path) as PackedScene
	_set_progress(0.6)
	await get_tree().process_frame
	var err := get_tree().change_scene_to_packed(packed) if packed != null else ERR_CANT_OPEN
	if err != OK:
		push_error("Scene change to %s failed: %s" % [path, error_string(err)])
	await get_tree().process_frame
	_set_progress(1.0)
	await get_tree().process_frame
	if _card != null:
		var tc := create_tween()
		tc.tween_property(_card, "modulate:a", 0.0, 0.05 if quick else 0.3)
		await tc.finished
		_card.queue_free()
		_card = null
	loading = {}
	var tw2 := create_tween()
	tw2.tween_property(_fade, "color:a", 0.0, 0.05 if quick else 0.3)
	await tw2.finished
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_busy = false
