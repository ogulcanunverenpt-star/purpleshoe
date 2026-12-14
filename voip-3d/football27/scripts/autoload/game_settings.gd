extends Node
## Persistent user settings (user://settings.cfg), input map and records.
## apply() pushes display / audio settings to the engine; scenes listen to
## `changed` for graphics quality and camera preferences.

signal changed

const PATH := "user://settings.cfg"
const QUALITY_NAMES := ["Low", "Medium", "High", "Ultra"]
## AI difficulty = decision quality (see AIProfile), never physical advantages.
const DIFFICULTY_NAMES := ["Beginner", "Amateur", "Professional", "World Class", "Legendary"]
## Order matches CameraRig.Mode; "Free" is offered in training only.
const CAMERA_NAMES := ["Broadcast", "Dynamic", "Tele", "Wide tactical", "Player", "Pitch-side", "Aerial", "Free (training)"]
## Real minutes per match (two halves); the clock always shows 90 minutes.
const MATCH_LENGTHS := [4, 6, 10, 16, 20, 30, 90]
const DISPLAY_MODES := ["Windowed", "Borderless fullscreen", "Exclusive fullscreen"]
const RESOLUTIONS := [Vector2i(1280, 720), Vector2i(1600, 900), Vector2i(1920, 1080), Vector2i(2560, 1440)]
const RENDER_SCALES := [0.5, 0.67, 0.77, 1.0]
const FPS_LIMITS := [0, 30, 60, 120, 144]
const TEXT_SCALES := [1.0, 1.12, 1.25]
const PAD_STYLES := ["Xbox", "PlayStation"]
const DEADZONES := [0.1, 0.15, 0.2, 0.25, 0.3]

## Button-prompt naming for pads (0 Xbox, 1 PlayStation); static so pad_name() can use it.
static var pad_style := 0

var fullscreen := false       # derived from display_mode (kept for older code)
var display_mode := 0
var resolution := 1            # index into RESOLUTIONS (windowed mode)
var render_scale := 3          # index into RENDER_SCALES
var fps_limit := 0             # index into FPS_LIMITS
var vsync := true
var quality := 2
## 1 = rigged MakeHuman-based footballers, 0 = light primitive bodies.
var player_models := 1
var camera_mode := 0
## Camera height / distance 0..1 (0.5 = default framing), all modes.
var camera_height := 0.5
var camera_distance := 0.5
var master_volume := 0.8
var crowd_volume := 0.6
var effects_volume := 0.9
var menu_volume := 0.7
var music_volume := 0.5
var camera_shake := true
var pad_deadzone := 2          # index into DEADZONES
var vibration := true
var text_scale := 0            # index into TEXT_SCALES
var colorblind := false        # blue / orange team markers with shapes
var reduce_motion := false
var difficulty := 2
var show_help := true
var best_shooting := 0
var best_one_v_one := 0
## Newer drills: key -> best value (0 = none yet). LOWER_IS_BETTER keys are times
## in tenths of a second.
var records := {"passing": 0, "dribbling": 0, "freekick": 0, "penalty": 0}
const LOWER_IS_BETTER := ["dribbling"]
var match_length := 2          # index into MATCH_LENGTHS
var auto_switch := true
var stadium := 0               # index into StadiumStyle.IDS
var time_of_day := 0           # index into Atmosphere.TIMES
var weather := 0               # index into Atmosphere.WEATHERS
var show_intro := true
## Presentation: instant goal replays, auto-saved highlights, cut-scenes,
## commentary (0 off, 1 captions, 2 captions + system voice), PA announcer.
var instant_replays := true
var save_highlights := true
var cutscenes := true
var commentary := 1
var announcer := true
## Per-action binding overrides: action -> {"key": physical keycode, "joy": encoded pad input}
var bindings := {}


func _ready() -> void:
	setup_input_map()
	load_settings()
	apply()


## Training-drill keeper: scales his reaction / dive commitment (not his reach).
func keeper_skill_scale() -> float:
	return [0.75, 0.88, 1.0, 1.1, 1.2][clampi(difficulty, 0, 4)]


func defender_aggression() -> float:
	return [0.3, 0.45, 0.6, 0.75, 0.9][clampi(difficulty, 0, 4)]


func half_real_seconds() -> float:
	return MATCH_LENGTHS[clampi(match_length, 0, MATCH_LENGTHS.size() - 1)] * 30.0


func load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PATH) != OK:
		return
	fullscreen = cfg.get_value("display", "fullscreen", fullscreen)
	display_mode = int(cfg.get_value("display", "mode", 1 if fullscreen else 0))
	resolution = int(cfg.get_value("display", "resolution", resolution))
	render_scale = int(cfg.get_value("display", "render_scale", render_scale))
	fps_limit = int(cfg.get_value("display", "fps_limit", fps_limit))
	effects_volume = float(cfg.get_value("audio", "effects", effects_volume))
	menu_volume = float(cfg.get_value("audio", "menu", menu_volume))
	music_volume = float(cfg.get_value("audio", "music", music_volume))
	camera_shake = bool(cfg.get_value("gameplay", "camera_shake", camera_shake))
	pad_deadzone = int(cfg.get_value("input", "pad_deadzone", pad_deadzone))
	vibration = bool(cfg.get_value("input", "vibration", vibration))
	pad_style = int(cfg.get_value("input", "pad_style", pad_style))
	text_scale = int(cfg.get_value("access", "text_scale", text_scale))
	colorblind = bool(cfg.get_value("access", "colorblind", colorblind))
	reduce_motion = bool(cfg.get_value("access", "reduce_motion", reduce_motion))
	vsync = cfg.get_value("display", "vsync", vsync)
	quality = cfg.get_value("display", "quality", quality)
	player_models = cfg.get_value("display", "player_models", player_models)
	camera_mode = int(cfg.get_value("gameplay", "camera_mode", camera_mode))
	if not cfg.has_section_key("gameplay", "camera_height"):
		# Settings from before the camera rework: 4 modes and a 3-step zoom.
		camera_mode = [0, 4, 5, 6][clampi(camera_mode, 0, 3)]
		camera_distance = [0.2, 0.5, 0.85][clampi(int(cfg.get_value("gameplay", "camera_zoom", 1)), 0, 2)]
	camera_height = clampf(float(cfg.get_value("gameplay", "camera_height", camera_height)), 0.0, 1.0)
	camera_distance = clampf(float(cfg.get_value("gameplay", "camera_distance", camera_distance)), 0.0, 1.0)
	camera_mode = clampi(camera_mode, 0, CAMERA_NAMES.size() - 2)
	if cfg.has_section_key("gameplay", "difficulty_level"):
		difficulty = clampi(int(cfg.get_value("gameplay", "difficulty_level", difficulty)), 0, 4)
	elif cfg.has_section_key("gameplay", "difficulty"):
		# Settings from before the five-level scale (Amateur / Professional / World Class).
		difficulty = clampi(int(cfg.get_value("gameplay", "difficulty", 1)) + 1, 0, 4)
	show_help = cfg.get_value("gameplay", "show_help", show_help)
	master_volume = cfg.get_value("audio", "master", master_volume)
	crowd_volume = cfg.get_value("audio", "crowd", crowd_volume)
	best_shooting = cfg.get_value("records", "shooting", best_shooting)
	best_one_v_one = cfg.get_value("records", "one_v_one", best_one_v_one)
	for k in records:
		records[k] = int(cfg.get_value("records", k, 0))
	match_length = cfg.get_value("gameplay", "match_length", match_length)
	auto_switch = cfg.get_value("gameplay", "auto_switch", auto_switch)
	stadium = cfg.get_value("match", "stadium", stadium)
	time_of_day = cfg.get_value("match", "time_of_day", time_of_day)
	weather = cfg.get_value("match", "weather", weather)
	show_intro = cfg.get_value("match", "show_intro", show_intro)
	instant_replays = bool(cfg.get_value("match", "instant_replays", instant_replays))
	save_highlights = bool(cfg.get_value("match", "save_highlights", save_highlights))
	cutscenes = bool(cfg.get_value("match", "cutscenes", cutscenes))
	commentary = clampi(int(cfg.get_value("audio", "commentary", commentary)), 0, 2)
	announcer = bool(cfg.get_value("audio", "announcer", announcer))
	bindings = cfg.get_value("input", "bindings", {})
	if typeof(bindings) != TYPE_DICTIONARY:
		bindings = {}
	rebuild_input_map()


func save_settings() -> void:
	# Automated runs (bot / background tests / benchmarks) never write the player's settings.
	var dc := get_node_or_null("/root/DebugCapture")
	if (dc != null and (dc.bot or dc.args.has("benchmark"))) or OS.get_cmdline_user_args().has("--background"):
		return
	var cfg := ConfigFile.new()
	cfg.set_value("display", "fullscreen", display_mode > 0)
	cfg.set_value("display", "mode", display_mode)
	cfg.set_value("display", "resolution", resolution)
	cfg.set_value("display", "render_scale", render_scale)
	cfg.set_value("display", "fps_limit", fps_limit)
	cfg.set_value("audio", "effects", effects_volume)
	cfg.set_value("audio", "menu", menu_volume)
	cfg.set_value("audio", "music", music_volume)
	cfg.set_value("gameplay", "camera_shake", camera_shake)
	cfg.set_value("input", "pad_deadzone", pad_deadzone)
	cfg.set_value("input", "vibration", vibration)
	cfg.set_value("input", "pad_style", pad_style)
	cfg.set_value("access", "text_scale", text_scale)
	cfg.set_value("access", "colorblind", colorblind)
	cfg.set_value("access", "reduce_motion", reduce_motion)
	cfg.set_value("display", "vsync", vsync)
	cfg.set_value("display", "quality", quality)
	cfg.set_value("display", "player_models", player_models)
	cfg.set_value("gameplay", "camera_mode", camera_mode)
	cfg.set_value("gameplay", "camera_height", camera_height)
	cfg.set_value("gameplay", "camera_distance", camera_distance)
	cfg.set_value("gameplay", "difficulty_level", difficulty)
	cfg.set_value("gameplay", "show_help", show_help)
	cfg.set_value("audio", "master", master_volume)
	cfg.set_value("audio", "crowd", crowd_volume)
	cfg.set_value("records", "shooting", best_shooting)
	cfg.set_value("records", "one_v_one", best_one_v_one)
	for k in records:
		cfg.set_value("records", k, records[k])
	cfg.set_value("gameplay", "match_length", match_length)
	cfg.set_value("gameplay", "auto_switch", auto_switch)
	cfg.set_value("match", "stadium", stadium)
	cfg.set_value("match", "time_of_day", time_of_day)
	cfg.set_value("match", "weather", weather)
	cfg.set_value("match", "show_intro", show_intro)
	cfg.set_value("match", "instant_replays", instant_replays)
	cfg.set_value("match", "save_highlights", save_highlights)
	cfg.set_value("match", "cutscenes", cutscenes)
	cfg.set_value("audio", "commentary", commentary)
	cfg.set_value("audio", "announcer", announcer)
	cfg.set_value("input", "bindings", bindings)
	var err := cfg.save(PATH)
	if err != OK:
		push_error("Could not save settings: %s" % error_string(err))


func apply() -> void:
	display_mode = clampi(display_mode, 0, DISPLAY_MODES.size() - 1)
	fullscreen = display_mode > 0
	var dc := get_node_or_null("/root/DebugCapture")
	# Automated captures size the window themselves (--resolution); leave it alone.
	var managed_window: bool = DisplayServer.get_name() != "headless" and not (dc != null and dc.args.has("capture")) \
		and not OS.get_cmdline_user_args().has("--background")   # automated runs park the window off-screen
	if managed_window:
		var want: int = [DisplayServer.WINDOW_MODE_WINDOWED, DisplayServer.WINDOW_MODE_FULLSCREEN,
			DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN][display_mode]
		var cur := DisplayServer.window_get_mode()
		if int(cur) != want and not (want == DisplayServer.WINDOW_MODE_WINDOWED and cur == DisplayServer.WINDOW_MODE_MAXIMIZED):
			DisplayServer.window_set_mode(want as DisplayServer.WindowMode)
		if display_mode == 0:
			var r: Vector2i = RESOLUTIONS[clampi(resolution, 0, RESOLUTIONS.size() - 1)]
			var screen := DisplayServer.screen_get_usable_rect()
			r = Vector2i(mini(r.x, screen.size.x), mini(r.y, screen.size.y))
			if DisplayServer.window_get_size() != r:
				DisplayServer.window_set_size(r)
				DisplayServer.window_set_position(screen.position + (screen.size - r) / 2)
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if vsync else DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = FPS_LIMITS[clampi(fps_limit, 0, FPS_LIMITS.size() - 1)]
	var vp := get_viewport()
	if vp != null:
		vp.msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X][clampi(quality, 0, 3)]
		vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if quality <= 2 else Viewport.SCREEN_SPACE_AA_DISABLED
		var rs: float = RENDER_SCALES[clampi(render_scale, 0, RENDER_SCALES.size() - 1)]
		vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR if rs < 0.99 else Viewport.SCALING_3D_MODE_BILINEAR
		vp.scaling_3d_scale = rs
	# SSAO: half-resolution, low quality on High (≈5 ms → ≈1.5 ms at 1080p on
	# the reference Arc iGPU); full quality only on Ultra.
	RenderingServer.environment_set_ssao_quality(
		RenderingServer.ENV_SSAO_QUALITY_HIGH if quality >= 3 else RenderingServer.ENV_SSAO_QUALITY_LOW,
		quality < 3, 0.5, 2 if quality >= 3 else 1, 50.0, 300.0)
	RenderingServer.environment_set_ssil_quality(RenderingServer.ENV_SSIL_QUALITY_MEDIUM, true, 0.5, 2, 50.0, 300.0)
	var root := get_tree().root if is_inside_tree() else null
	if root != null:
		root.content_scale_factor = TEXT_SCALES[clampi(text_scale, 0, TEXT_SCALES.size() - 1)]
	UITheme.reduce_motion = reduce_motion
	for a in ["move_up", "move_down", "move_left", "move_right"]:
		if InputMap.has_action(a):
			InputMap.action_set_deadzone(a, DEADZONES[clampi(pad_deadzone, 0, DEADZONES.size() - 1)])
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(master_volume, 0.0001)))
	changed.emit()


## Gamepad rumble (only when enabled and a pad is connected).
func rumble(weak: float, strong: float, seconds: float) -> void:
	if vibration and not Input.get_connected_joypads().is_empty():
		Input.start_joy_vibration(Input.get_connected_joypads()[0], weak, strong, seconds)


## Team marker colours: team colours normally, blue / orange in colour-blind mode.
func marker_colors(a: Color, b: Color) -> Array:
	return [Color(0.2, 0.55, 1.0), Color(1.0, 0.6, 0.1)] if colorblind else [a, b]


func set_record(key: String, value: int) -> bool:
	var dc := get_node_or_null("/root/DebugCapture")
	if dc != null and dc.bot:
		return false  # automated test runs never touch the player's records
	var improved := false
	if key == "shooting" and value > best_shooting:
		best_shooting = value
		improved = true
	elif key == "one_v_one" and value > best_one_v_one:
		best_one_v_one = value
		improved = true
	elif records.has(key):
		var old := int(records[key])
		if old == 0 or (value < old if key in LOWER_IS_BETTER else value > old):
			records[key] = value
			improved = true
	if improved:
		save_settings()
	return improved


# ------------------------------------------------------------------ input map
## Rebindable actions: [action, label, default key, alt key, default pad input].
## Pad inputs are encoded: 0..99 = JoyButton index, 100 + axis*2 (+1 for
## positive direction) = an axis half (sticks / triggers), -1 = none.
const ACTIONS := [
	["move_up", "Move up", KEY_W, KEY_UP, 100 + JOY_AXIS_LEFT_Y * 2],
	["move_down", "Move down", KEY_S, KEY_DOWN, 101 + JOY_AXIS_LEFT_Y * 2],
	["move_left", "Move left", KEY_A, KEY_LEFT, 100 + JOY_AXIS_LEFT_X * 2],
	["move_right", "Move right", KEY_D, KEY_RIGHT, 101 + JOY_AXIS_LEFT_X * 2],
	["sprint", "Sprint", KEY_SHIFT, 0, 101 + JOY_AXIS_TRIGGER_RIGHT * 2],
	["walk", "Walk / jockey", KEY_CTRL, 0, JOY_BUTTON_LEFT_STICK],
	["pass", "Short pass", KEY_J, 0, JOY_BUTTON_A],
	["shoot", "Shoot / tackle", KEY_K, 0, JOY_BUTTON_B],
	["through_pass", "Through ball", KEY_L, 0, JOY_BUTTON_Y],
	["lob_pass", "Lob / cross / slide", KEY_I, 0, JOY_BUTTON_X],
	["finesse_shot", "Finesse shot", KEY_U, 0, JOY_BUTTON_RIGHT_SHOULDER],
	["chip_shot", "Chip shot", KEY_O, 0, JOY_BUTTON_RIGHT_STICK],
	["knock_on", "Knock-on", KEY_SPACE, 0, 101 + JOY_AXIS_TRIGGER_LEFT * 2],
	["tackle", "Standing tackle", KEY_E, 0, -1],
	["slide_tackle", "Slide tackle", KEY_C, 0, -1],
	["switch_player", "Switch player", KEY_Q, 0, JOY_BUTTON_LEFT_SHOULDER],
	["camera_toggle", "Camera", KEY_V, 0, JOY_BUTTON_BACK],
	["reset_ball", "Reset ball (training)", KEY_R, 0, JOY_BUTTON_DPAD_UP],
	["toggle_help", "Controls panel", KEY_H, 0, JOY_BUTTON_DPAD_DOWN],
	["pause", "Pause", KEY_ESCAPE, KEY_P, JOY_BUTTON_START],
]


func _key(code: int) -> InputEventKey:
	var e := InputEventKey.new()
	e.physical_keycode = code as Key
	return e


static func pad_event(code: int) -> InputEvent:
	if code < 0:
		return null
	if code < 100:
		var b := InputEventJoypadButton.new()
		b.button_index = code as JoyButton
		return b
	var m := InputEventJoypadMotion.new()
	m.axis = ((code - 100) / 2) as JoyAxis
	m.axis_value = 1.0 if (code - 100) % 2 == 1 else -1.0
	return m


## Encodes a pad event (button or axis half) or returns -1.
static func encode_pad(e: InputEvent) -> int:
	if e is InputEventJoypadButton:
		return (e as InputEventJoypadButton).button_index
	if e is InputEventJoypadMotion:
		var m := e as InputEventJoypadMotion
		if absf(m.axis_value) < 0.5:
			return -1
		return 100 + m.axis * 2 + (1 if m.axis_value > 0.0 else 0)
	return -1


static func pad_name(code: int) -> String:
	if code < 0:
		return "—"
	if code < 100:
		if pad_style == 1:
			var ps := {JOY_BUTTON_A: "Cross", JOY_BUTTON_B: "Circle", JOY_BUTTON_X: "Square", JOY_BUTTON_Y: "Triangle",
				JOY_BUTTON_LEFT_SHOULDER: "L1", JOY_BUTTON_RIGHT_SHOULDER: "R1", JOY_BUTTON_BACK: "Share",
				JOY_BUTTON_START: "Options", JOY_BUTTON_LEFT_STICK: "L3", JOY_BUTTON_RIGHT_STICK: "R3"}
			if ps.has(code):
				return ps[code]
		var names := {JOY_BUTTON_A: "A", JOY_BUTTON_B: "B", JOY_BUTTON_X: "X", JOY_BUTTON_Y: "Y",
			JOY_BUTTON_LEFT_SHOULDER: "LB", JOY_BUTTON_RIGHT_SHOULDER: "RB", JOY_BUTTON_BACK: "Back",
			JOY_BUTTON_START: "Start", JOY_BUTTON_LEFT_STICK: "LS click", JOY_BUTTON_RIGHT_STICK: "RS click",
			JOY_BUTTON_DPAD_UP: "D-pad up", JOY_BUTTON_DPAD_DOWN: "D-pad down", JOY_BUTTON_DPAD_LEFT: "D-pad left",
			JOY_BUTTON_DPAD_RIGHT: "D-pad right", JOY_BUTTON_GUIDE: "Guide"}
		return names.get(code, "Button %d" % code)
	var axis := (code - 100) / 2
	var pos := (code - 100) % 2 == 1
	match axis:
		JOY_AXIS_LEFT_X:
			return "Left stick " + ("right" if pos else "left")
		JOY_AXIS_LEFT_Y:
			return "Left stick " + ("down" if pos else "up")
		JOY_AXIS_RIGHT_X:
			return "Right stick " + ("right" if pos else "left")
		JOY_AXIS_RIGHT_Y:
			return "Right stick " + ("down" if pos else "up")
		JOY_AXIS_TRIGGER_LEFT:
			return "L2" if pad_style == 1 else "LT"
		JOY_AXIS_TRIGGER_RIGHT:
			return "R2" if pad_style == 1 else "RT"
	return "Axis %d" % axis


func default_binding(action: String) -> Dictionary:
	for a in ACTIONS:
		if a[0] == action:
			return {"key": a[2], "joy": a[4]}
	return {"key": 0, "joy": -1}


func binding(action: String) -> Dictionary:
	var d := default_binding(action)
	if bindings.has(action):
		var o: Dictionary = bindings[action]
		d["key"] = int(o.get("key", d["key"]))
		d["joy"] = int(o.get("joy", d["joy"]))
	return d


## Sets the primary key or pad input of an action. If another action already
## uses that input, the two swap so no input ends up bound twice.
func set_binding(action: String, field: String, value: int) -> void:
	var mine := binding(action)
	var old: int = mine[field]
	for a in ACTIONS:
		var other: String = a[0]
		if other == action:
			continue
		var ob := binding(other)
		var conflict := int(ob[field]) == value and (value > 0 if field == "key" else value >= 0)
		if conflict:
			ob[field] = old
			bindings[other] = ob
	mine[field] = value
	bindings[action] = mine
	rebuild_input_map()


func reset_bindings() -> void:
	bindings = {}
	rebuild_input_map()


func key_name(code: int) -> String:
	if code <= 0:
		return "—"
	return OS.get_keycode_string(code as Key)


func rebuild_input_map() -> void:
	for a in ACTIONS:
		var action: String = a[0]
		var dz := 0.2 if action.begins_with("move_") else 0.3
		if InputMap.has_action(action):
			InputMap.action_erase_events(action)
		else:
			InputMap.add_action(action, dz)
		var b := binding(action)
		if int(b["key"]) > 0:
			InputMap.action_add_event(action, _key(int(b["key"])))
		var alt: int = a[3]
		if alt > 0 and alt != int(b["key"]):
			InputMap.action_add_event(action, _key(alt))
		var pe := pad_event(int(b["joy"]))
		if pe != null:
			InputMap.action_add_event(action, pe)


func setup_input_map() -> void:
	rebuild_input_map()


## Controls summary generated from the live bindings.
func help_lines(match_mode: bool = false) -> String:
	var rows := []
	for a in ACTIONS:
		var action: String = a[0]
		if action in ["move_down", "move_left", "move_right"]:
			continue
		if action == "reset_ball" and match_mode:
			continue
		var b := binding(action)
		var label: String = a[1]
		var keys := key_name(int(b["key"]))
		if action == "move_up":
			label = "Move"
			keys = "%s%s%s%s" % [key_name(int(binding("move_up")["key"])), key_name(int(binding("move_left")["key"])),
				key_name(int(binding("move_down")["key"])), key_name(int(binding("move_right")["key"]))] + " / Arrows"
			rows.append("%-21s%s · Left stick" % [label.to_upper(), keys])
			continue
		rows.append("%-21s%s · %s" % [label.to_upper(), keys, pad_name(int(b["joy"]))])
	return "\n".join(rows)
