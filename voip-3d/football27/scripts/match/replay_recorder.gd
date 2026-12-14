class_name ReplayRecorder
extends RefCounted
## Records the visible match state (ball + every player) at 60 Hz into a ring
## buffer, marks notable moments and keeps highlight clips. Frames are flat
## PackedFloat32Arrays so a clip is cheap to copy, save and interpolate.
## Pure data: no scene-tree or autoload references (unit-tested).
##
## Frame layout: [time, ball x, y, z, ball vx, vy, vz, held_by index]
## followed by STRIDE floats per player (see _P_* offsets).

const RATE := 60.0
const BUFFER_SECONDS := 20.0
const HEADER := 8
const STRIDE := 17
const _P_X := 0
const _P_Y := 1
const _P_Z := 2
const _P_YAW := 3
const _P_VX := 4
const _P_VZ := 5
const _P_ACTION := 6
const _P_ATIME := 7
const _P_ADUR := 8
const _P_CONTACT := 9
const _P_DSIDE := 10
const _P_DHEIGHT := 11
const _P_KKIND := 12
const _P_KPOWER := 13
const _P_VISIBLE := 14
const _P_JUMP := 15
const _P_STAMINA := 16
## Clip window around a marked moment (seconds before / after).
const CLIP_BEFORE := 6.0
const CLIP_AFTER := 1.5
const MAX_CLIPS := 16

var frames: Array[PackedFloat32Array] = []
## Saved highlight clips: {kind, label, minute, time, team, focus (player index), frames}.
var clips: Array[Dictionary] = []
var _head := 0
var _acc := 0.0
var _pending: Array[Dictionary] = []


static func capture(t: float, players: Array, ball: Ball) -> PackedFloat32Array:
	var f := PackedFloat32Array()
	f.resize(HEADER + STRIDE * players.size())
	var bp := ball.state.position
	var bv := ball.state.velocity
	f[0] = t
	f[1] = bp.x
	f[2] = bp.y
	f[3] = bp.z
	f[4] = bv.x
	f[5] = bv.y
	f[6] = bv.z
	f[7] = float(players.find(ball.held_by))
	for i in players.size():
		var p: FootballPlayer = players[i]
		var o := HEADER + i * STRIDE
		f[o + _P_X] = p.position.x
		f[o + _P_Y] = p.position.y
		f[o + _P_Z] = p.position.z
		f[o + _P_YAW] = p.rotation.y
		f[o + _P_VX] = p.velocity.x
		f[o + _P_VZ] = p.velocity.z
		f[o + _P_ACTION] = float(p.action)
		f[o + _P_ATIME] = p.action_time
		f[o + _P_ADUR] = p.action_duration
		f[o + _P_CONTACT] = p.kick_contact_time
		f[o + _P_DSIDE] = p.dive_side
		f[o + _P_DHEIGHT] = p.dive_height
		f[o + _P_KKIND] = float(p.kick_req.kind) if p.kick_req != null else -1.0
		f[o + _P_KPOWER] = p.kick_req.power if p.kick_req != null else 0.0
		f[o + _P_VISIBLE] = 1.0 if p.visible else 0.0
		f[o + _P_JUMP] = p.jump_offset
		f[o + _P_STAMINA] = p.stamina
	return f


## Linear blend of two frames: continuous values interpolate, discrete values
## (action, kick kind, held_by, visibility) come from `a`; action time only
## interpolates while the same action continues.
static func blend(a: PackedFloat32Array, b: PackedFloat32Array, k: float) -> PackedFloat32Array:
	if k <= 0.0 or a.size() != b.size():
		return a
	if k >= 1.0:
		return b
	var f := a.duplicate()
	for i in range(0, 7):
		f[i] = lerpf(a[i], b[i], k)
	var n := (a.size() - HEADER) / STRIDE
	for i in n:
		var o := HEADER + i * STRIDE
		for j in [_P_X, _P_Y, _P_Z, _P_VX, _P_VZ, _P_JUMP]:
			f[o + j] = lerpf(a[o + j], b[o + j], k)
		f[o + _P_YAW] = lerp_angle(a[o + _P_YAW], b[o + _P_YAW], k)
		if a[o + _P_ACTION] == b[o + _P_ACTION] and b[o + _P_ATIME] >= a[o + _P_ATIME]:
			f[o + _P_ATIME] = lerpf(a[o + _P_ATIME], b[o + _P_ATIME], k)
	return f


## Applies a frame to the scene (visual replay; the simulation is paused).
static func apply(f: PackedFloat32Array, players: Array, ball: Ball) -> void:
	ball.state.position = Vector3(f[1], f[2], f[3])
	ball.state.velocity = Vector3(f[4], f[5], f[6])
	ball.state.spin = Vector3.ZERO
	ball.position = ball.state.position
	var held := int(f[7])
	ball.held_by = players[held] if held >= 0 and held < players.size() else null
	var n := mini(players.size(), (f.size() - HEADER) / STRIDE)
	for i in n:
		var p: FootballPlayer = players[i]
		var o := HEADER + i * STRIDE
		p.position = Vector3(f[o + _P_X], f[o + _P_Y], f[o + _P_Z])
		p.rotation.y = f[o + _P_YAW]
		p.facing = Vector3(sin(f[o + _P_YAW]), 0.0, cos(f[o + _P_YAW]))
		p.velocity = Vector3(f[o + _P_VX], 0.0, f[o + _P_VZ])
		p.action = int(f[o + _P_ACTION]) as FootballPlayer.Action
		p.action_time = f[o + _P_ATIME]
		p.action_duration = f[o + _P_ADUR]
		p.kick_contact_time = f[o + _P_CONTACT]
		p.dive_side = f[o + _P_DSIDE]
		p.dive_height = f[o + _P_DHEIGHT]
		p.jump_offset = f[o + _P_JUMP]
		p.stamina = f[o + _P_STAMINA]
		p.visible = f[o + _P_VISIBLE] > 0.5
		var kk := int(f[o + _P_KKIND])
		if kk >= 0:
			if p.kick_req == null:
				p.kick_req = KickRequest.new()
			p.kick_req.kind = kk as KickRequest.Kind
			p.kick_req.power = f[o + _P_KPOWER]
		else:
			p.kick_req = null


static func frame_time(f: PackedFloat32Array) -> float:
	return f[0]


static func ball_pos(f: PackedFloat32Array) -> Vector3:
	return Vector3(f[1], f[2], f[3])


static func player_pos(f: PackedFloat32Array, i: int) -> Vector3:
	var o := HEADER + i * STRIDE
	return Vector3(f[o + _P_X], f[o + _P_Y], f[o + _P_Z])


## Frame of `clip` at time t (interpolated, clamped to the clip).
static func sample(clip: Array, t: float) -> PackedFloat32Array:
	if clip.is_empty():
		return PackedFloat32Array()
	var a: PackedFloat32Array = clip[0]
	if t <= a[0]:
		return a
	var lo := 0
	var hi := clip.size() - 1
	var last: PackedFloat32Array = clip[hi]
	if t >= last[0]:
		return last
	while hi - lo > 1:
		var mid := (lo + hi) >> 1
		var fm: PackedFloat32Array = clip[mid]
		if fm[0] <= t:
			lo = mid
		else:
			hi = mid
	var fa: PackedFloat32Array = clip[lo]
	var fb: PackedFloat32Array = clip[hi]
	var span := fb[0] - fa[0]
	return blend(fa, fb, (t - fa[0]) / span if span > 1e-6 else 0.0)


## Called every simulation tick; stores a frame every 1/RATE s.
func record(t: float, dt: float, players: Array, ball: Ball) -> void:
	_acc += dt
	if _acc + 1e-6 < 1.0 / RATE and not frames.is_empty():
		_resolve(t)
		return
	_acc = 0.0
	var f := capture(t, players, ball)
	var cap := int(BUFFER_SECONDS * RATE)
	if frames.size() < cap:
		frames.append(f)
	else:
		frames[_head] = f
		_head = (_head + 1) % cap
	_resolve(t)


## Buffered frames in time order.
func ordered() -> Array[PackedFloat32Array]:
	var out: Array[PackedFloat32Array] = []
	var n := frames.size()
	for i in n:
		out.append(frames[(_head + i) % n])
	return out


## Frames with t0 <= time <= t1 (time order).
func slice(t0: float, t1: float) -> Array[PackedFloat32Array]:
	var out: Array[PackedFloat32Array] = []
	for f in ordered():
		if f[0] >= t0 - 1e-4 and f[0] <= t1 + 1e-4:
			out.append(f)
	return out


func oldest_time() -> float:
	return ordered()[0][0] if not frames.is_empty() else 0.0


## Marks a highlight; the clip is cut once CLIP_AFTER seconds have been recorded.
## kind: "goal", "save", "woodwork", "chance". Goals always replace the
## weakest clip when the reel is full.
func mark(kind: String, label: String, minute: int, t: float, team := -1, focus := -1) -> void:
	_pending.append({"kind": kind, "label": label, "minute": minute, "time": t, "team": team, "focus": focus})


func _resolve(t: float) -> void:
	var i := 0
	while i < _pending.size():
		var m: Dictionary = _pending[i]
		if t >= float(m["time"]) + CLIP_AFTER:
			var c := m.duplicate()
			c["frames"] = slice(float(m["time"]) - CLIP_BEFORE, float(m["time"]) + CLIP_AFTER)
			_add_clip(c)
			_pending.remove_at(i)
		else:
			i += 1


func flush(t: float) -> void:
	for m in _pending:
		var c := m.duplicate()
		c["frames"] = slice(float(m["time"]) - CLIP_BEFORE, t)
		_add_clip(c)
	_pending.clear()


func _add_clip(c: Dictionary) -> void:
	if (c["frames"] as Array).size() < 10:
		return
	if clips.size() >= MAX_CLIPS:
		var drop := -1
		for j in clips.size():
			if str(clips[j]["kind"]) != "goal":
				drop = j
				break
		if drop < 0 and str(c["kind"]) != "goal":
			return
		clips.remove_at(maxi(drop, 0))
	clips.append(c)


# ------------------------------------------------------------------ files
## Serialises clips for a saved highlights file (user://highlights/*.f27h).
static func pack_clips(list: Array) -> Array:
	var out := []
	for c: Dictionary in list:
		var fr: Array = c["frames"]
		var flat := PackedFloat32Array()
		var width: int = (fr[0] as PackedFloat32Array).size() if not fr.is_empty() else 0
		for f: PackedFloat32Array in fr:
			flat.append_array(f)
		var d := c.duplicate()
		d["frames"] = flat
		d["width"] = width
		out.append(d)
	return out


static func unpack_clips(list: Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for d: Dictionary in list:
		var flat: PackedFloat32Array = d["frames"]
		var width := int(d.get("width", 0))
		if width <= HEADER:
			continue
		var fr: Array[PackedFloat32Array] = []
		var i := 0
		while i + width <= flat.size():
			fr.append(flat.slice(i, i + width))
			i += width
		var c := d.duplicate()
		c.erase("width")
		c["frames"] = fr
		out.append(c)
	return out
