class_name CameraRig
extends Camera3D
## Gameplay camera. Modes:
##  * BROADCAST  elevated side-on TV camera panning with play.
##  * DYNAMIC    lower and closer; leans towards the attacking goal and zooms
##               in on close control, out when the ball travels fast.
##  * TELE       far away, high, long lens (tight field of view): flat TV look.
##  * WIDE       wide tactical view: most of the pitch and both team shapes.
##  * PLAYER     behind the controlled player, facing the attacking goal.
##  * PITCH      low touchline tracking camera.
##  * AERIAL     high "blimp" view.
##  * FREE       training only: orbit the focus with the right stick / right
##               mouse drag, wheel to zoom.
## Framing is ball- and player-aware: the target blends ball, controlled
## player and look-ahead, and the shot widens when ball and player separate
## or the ball moves fast. `height` / `distance` (0..1) scale every mode.
## `cinematic` hands the camera to a director (intro, replays, cut-scenes);
## `fixed_pose` pins it for inspection captures.

enum Mode { BROADCAST, DYNAMIC, TELE, WIDE, PLAYER, PITCH, AERIAL, FREE }
const MODE_IDS := ["broadcast", "dynamic", "tele", "wide", "player", "pitch", "aerial", "free"]

var mode: Mode = Mode.BROADCAST
var height := 0.5            # 0 low .. 1 high
var distance := 0.5          # 0 near .. 1 far
var allow_free := false      # FREE mode is offered in training only
var ball: Ball
var focus_player: Node3D
var attack_side := 1
var shake := 0.0
var cinematic := false
var fixed_pose := false
## Free-camera orbit (radians / metres), driven by input in FREE mode.
var free_yaw := 0.6
var free_pitch := 0.45
var free_radius := 16.0
## Camera gantries (world z, height) for the far cameras; the match sets them
## from the stadium so the camera sits in open air inside the stand.
var gantry_tele := Vector2(FieldDims.HALF_WIDTH + 60.0, 32.0)
var gantry_wide := Vector2(FieldDims.HALF_WIDTH + 34.0, 40.0)

var _focus := Vector3.ZERO
var _spread := 0.0
var _initialised := false
var _drag := false


func _ready() -> void:
	near = 0.1
	far = 4000.0
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	var gs := get_node_or_null("/root/GameSettings")
	if gs != null:
		_read_settings(gs)
		gs.changed.connect(func() -> void: _read_settings(gs))


func _read_settings(gs: Node) -> void:
	mode = clampi(gs.camera_mode, 0, Mode.size() - 1) as Mode
	if mode == Mode.FREE and not allow_free:
		mode = Mode.BROADCAST
	height = gs.camera_height
	distance = gs.camera_distance


func modes_available() -> Array:
	var out := []
	for m in Mode.size():
		if m != Mode.FREE or allow_free:
			out.append(m)
	return out


func toggle_mode() -> void:
	var av := modes_available()
	mode = av[(av.find(int(mode)) + 1) % av.size()] as Mode
	var gs := get_node_or_null("/root/GameSettings")
	if gs != null and mode != Mode.FREE:
		gs.camera_mode = mode
		gs.save_settings()


func add_shake(amount: float) -> void:
	var gs := get_node_or_null("/root/GameSettings")
	if gs != null and (not gs.camera_shake or gs.reduce_motion):
		return
	shake = maxf(shake, amount)


func _unhandled_input(e: InputEvent) -> void:
	if mode != Mode.FREE or cinematic:
		return
	if e is InputEventMouseButton:
		var mb := e as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			_drag = mb.pressed
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			free_radius = maxf(4.0, free_radius * 0.9)
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			free_radius = minf(70.0, free_radius * 1.1)
	elif e is InputEventMouseMotion and _drag:
		var mm := e as InputEventMouseMotion
		free_yaw -= mm.relative.x * 0.006
		free_pitch = clampf(free_pitch + mm.relative.y * 0.004, 0.05, 1.45)


## Pure framing maths (unit-tested): desired camera position, look point and
## field of view for `m` given the smoothed focus, the controlled player's
## position, the ball velocity and the framing spread (m).
static func frame(m: int, focus: Vector3, ppos: Vector3, ball_vel: Vector3, spread: float, h: float, d: float,
		side: int, free := Vector3(0.6, 0.45, 16.0), tele := Vector2(94.0, 32.0), wide := Vector2(68.0, 40.0)) -> Dictionary:
	var hk := lerpf(0.75, 1.3, h)     # height scale
	var dk := lerpf(0.75, 1.3, d)     # distance scale
	var widen := clampf(spread / 30.0, 0.0, 1.0)
	var pos: Vector3
	var look: Vector3
	var f := 30.0
	match m:
		Mode.BROADCAST:
			var cx := clampf(focus.x * 0.9, -FieldDims.HALF_LENGTH + 8.0, FieldDims.HALF_LENGTH - 8.0)
			pos = Vector3(cx, 17.0 * hk, FieldDims.HALF_WIDTH + 9.0 * dk + focus.z * 0.25)
			look = Vector3(focus.x, 0.0, focus.z * 0.85)
			f = lerpf(26.0, 36.0, widen) * lerpf(0.9, 1.15, d)
		Mode.DYNAMIC:
			# Lean the camera towards the attacking goal; speed widens the shot.
			var speed := Vector2(ball_vel.x, ball_vel.z).length()
			var lean := float(side) * 9.0
			var near_k := clampf(1.0 - speed / 18.0, 0.0, 1.0) * (1.0 - widen)
			pos = Vector3(focus.x - lean, lerpf(16.0, 11.0, near_k) * hk, focus.z + lerpf(30.0, 21.0, near_k) * dk)
			pos.z = clampf(pos.z, FieldDims.HALF_WIDTH + 2.5, FieldDims.HALF_WIDTH + 7.0)   # never inside the stand
			look = Vector3(focus.x + float(side) * 3.0, 0.6, focus.z * 0.9)
			f = lerpf(38.0, 46.0, 1.0 - near_k)
		Mode.TELE:
			# Long lens from the gantry: the lens is chosen to frame ~34 m of play.
			var tx := clampf(focus.x * 0.75, -FieldDims.HALF_LENGTH + 4.0, FieldDims.HALF_LENGTH - 4.0)
			pos = Vector3(tx, tele.y * lerpf(0.9, 1.1, h), tele.x)
			look = Vector3(focus.x, 0.0, focus.z * 0.9)
			var span := lerpf(28.0, 42.0, d) + widen * 14.0
			f = rad_to_deg(2.0 * atan(span * 0.5 / maxf(pos.distance_to(look), 1.0)))
		Mode.WIDE:
			pos = Vector3(focus.x * 0.45, wide.y * lerpf(0.9, 1.1, h), wide.x)
			look = Vector3(focus.x * 0.6, 0.0, 0.0)
			var span_w := lerpf(70.0, 95.0, d)
			f = clampf(rad_to_deg(2.0 * atan(span_w * 0.5 / maxf(pos.distance_to(look), 1.0))), 30.0, 70.0)
		Mode.PLAYER:
			var dir := Vector3(side, 0, 0)
			var dist := lerpf(8.0, 14.0, d) + widen * 6.0
			pos = ppos - dir * dist + Vector3(0, lerpf(3.5, 7.0, h) + widen * 2.0, 0)
			pos.z = lerpf(pos.z, ppos.z * 0.85, 0.3)
			look = ppos + dir * 14.0 + (focus - ppos) * 0.25
			f = 58.0
		Mode.PITCH:
			var px := clampf(focus.x * 0.92, -FieldDims.HALF_LENGTH, FieldDims.HALF_LENGTH)
			pos = Vector3(px, 1.7, FieldDims.HALF_WIDTH + 2.6)
			look = Vector3(focus.x, 0.9, focus.z * 0.9)
			f = lerpf(34.0, 56.0, d) + widen * 8.0
		Mode.AERIAL:
			var ah := lerpf(52.0, 80.0, h)
			pos = Vector3(focus.x * 0.8, ah, focus.z * 0.6 + ah * 0.55 * dk)
			look = Vector3(focus.x, 0.0, focus.z)
			f = 36.0
		_:   # FREE
			var yaw := free.x
			var pitch := free.y
			var r := free.z
			look = Vector3(ppos.x, 1.0, ppos.z)
			pos = look + Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) * r
			f = 50.0
	return {"pos": pos, "look": look, "fov": f}


func _process(dt: float) -> void:
	if ball == null or cinematic or fixed_pose:
		return
	if mode == Mode.FREE:
		var rs := Vector2.ZERO
		for pad in Input.get_connected_joypads():
			rs += Vector2(Input.get_joy_axis(pad, JOY_AXIS_RIGHT_X), Input.get_joy_axis(pad, JOY_AXIS_RIGHT_Y))
		if rs.length() > 0.2:
			free_yaw -= rs.x * dt * 2.0
			free_pitch = clampf(free_pitch + rs.y * dt * 1.2, 0.05, 1.45)
	var bpos := ball.get_global_transform_interpolated().origin
	var ppos := focus_player.get_global_transform_interpolated().origin if focus_player != null else bpos
	var vel := ball.state.velocity
	var target_focus := bpos.lerp(ppos, 0.3) + Vector3(vel.x, 0, vel.z) * 0.25
	target_focus.y = 0.0
	var spread := Vector2(bpos.x - ppos.x, bpos.z - ppos.z).length() + Vector2(vel.x, vel.z).length() * 0.6
	if not _initialised:
		_focus = target_focus
		_spread = spread
	_focus = _focus.lerp(target_focus, 1.0 - exp(-3.0 * dt))
	_spread = lerpf(_spread, spread, 1.0 - exp(-1.5 * dt))
	var fr := frame(mode, _focus, ppos, vel, _spread, height, distance, attack_side, Vector3(free_yaw, free_pitch, free_radius), gantry_tele, gantry_wide)
	var desired_pos: Vector3 = fr["pos"]
	var look: Vector3 = fr["look"]
	fov = lerpf(fov, fr["fov"], 1.0 - exp(-2.0 * dt))
	if not _initialised:
		global_position = desired_pos
		global_transform = global_transform.looking_at(look, Vector3.UP)
		fov = fr["fov"]
		_initialised = true
	var rate := 9.0 if mode == Mode.FREE else 4.0
	global_position = global_position.lerp(desired_pos, 1.0 - exp(-rate * dt))
	var t := global_transform.looking_at(look, Vector3.UP)
	global_transform.basis = global_transform.basis.slerp(t.basis, 1.0 - exp(-6.0 * dt)).orthonormalized()
	if shake > 0.0:
		shake = maxf(0.0, shake - dt * 1.5)
		h_offset = sin(Time.get_ticks_msec() * 0.05) * shake * 0.15
		v_offset = cos(Time.get_ticks_msec() * 0.043) * shake * 0.1
	else:
		h_offset = 0.0
		v_offset = 0.0


## Pins the camera (inspection captures): --cam-pos=x,y,z --cam-look=x,y,z.
func pin(pos: Vector3, look_at_point: Vector3, fov_deg := 40.0) -> void:
	fixed_pose = true
	global_position = pos
	look_at(look_at_point, Vector3.UP)
	fov = fov_deg


## Places the camera directly (directors: replays, cut-scenes).
func place(pos: Vector3, look_at_point: Vector3, fov_deg: float) -> void:
	global_position = pos
	if not pos.is_equal_approx(look_at_point):
		look_at(look_at_point, Vector3.UP)
	fov = fov_deg
	h_offset = 0.0
	v_offset = 0.0


## Snaps to the current mode's framing on the next frame (after cinematics).
func resume(snap := false) -> void:
	cinematic = false
	if snap:
		_initialised = false
