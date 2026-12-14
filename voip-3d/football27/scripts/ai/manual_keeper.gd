class_name ManualKeeperController
extends KeeperAI
## User-controlled goalkeeper for penalties (shoot-out and penalty practice).
## Choose a side with the stick (←/→, ↑ for a high dive) and press SHOOT or
## PASS to dive. Pressed before the kick = an early guess (dives the moment
## the ball is struck); pressed after = a read of the shot, but the dive
## needs time. Without a dive the keeper only saves shots at his body.
## Catch / parry uses the same handling rules as the AI keeper.

const DIVE_TIME := 0.42
const DIVE_ACTIONS := ["shoot", "pass", "finesse_shot", "lob_pass"]
const HIGH_ACTIONS := ["lob_pass", "finesse_shot"]   # dive high with these buttons

var _pressed := false
var _dived := false
var _target := Vector3.ZERO
## Input source; tests set a fixed value instead of reading the device.
var scripted := {}


## Ready for the next kick (training drills).
func reset() -> void:
	_pressed = false
	_dived = false


func update(p: FootballPlayer, ctx: SimContext, dt: float) -> void:
	var rules := ctx.rules
	var waiting := rules != null and rules.phase == MatchRules.Phase.WAIT_RESTART
	var live := rules == null or rules.is_live()
	if not waiting and not live:
		_pressed = false
		_dived = false
		super.update(p, ctx, dt)
		return
	_read_input(p, ctx)
	if waiting:
		super.update(p, ctx, dt)   # stays on his line
		return
	look_at_ball(p, ctx)
	p.move_intent = Vector3.ZERO
	if p.is_diving():
		_try_handle(p, ctx)
		_body_block(p, ctx)
		return
	if _pressed and not _dived and ctx.ball.state.velocity.length() > 2.0:
		_dived = true
		if absf(_target.z - p.position.z) > 0.4:
			p.start_dive(_target, DIVE_TIME)
			return
	_try_handle(p, ctx)


func _read_input(p: FootballPlayer, ctx: SimContext) -> void:
	if _pressed:
		return
	var v := Vector2.ZERO
	var press := false
	var high_button := false
	if not scripted.is_empty():
		v = scripted.get("stick", Vector2.ZERO)
		press = bool(scripted.get("press", false))
		high_button = bool(scripted.get("high", false))
	else:
		v = Input.get_vector("move_left", "move_right", "move_up", "move_down")
		for a: String in DIVE_ACTIONS:
			if Input.is_action_just_pressed(a):
				press = true
				high_button = high_button or a in HIGH_ACTIONS
	if not press:
		return
	# Stick in screen space -> world direction (works for the camera behind
	# the taker and for side-on cameras alike); only its Z part matters.
	var b := ctx.camera_basis
	var right := Vector3(b.x.x, 0, b.x.z)
	var fwd := Vector3(-b.z.x, 0, -b.z.z)
	if right.length() < 0.01 and fwd.length() < 0.01:
		right = Vector3(0, 0, 1)
	right = right.normalized() if right.length() > 0.01 else Vector3.ZERO
	fwd = fwd.normalized() if fwd.length() > 0.01 else Vector3.ZERO
	var world := right * v.x + fwd * (-v.y)
	var lateral := clampf(world.z, -1.0, 1.0)
	# "Up = high" only when up/down on the stick is not already sideways.
	var up_is_lateral := absf(fwd.z) > 0.6
	var high := high_button or (not up_is_lateral and v.y < -0.45)
	_pressed = true
	_target = Vector3(p.position.x, 1.75 if high else 0.45, clampf(p.position.z + lateral * 2.6, -3.5, 3.5))   # mid-corner: hands cover ~1.5–3.5 m


## A diving keeper's whole body is a barrier, not only his hands: a ball that
## passes close to the line from his hips to his hands is pushed away.
func _body_block(p: FootballPlayer, ctx: SimContext) -> void:
	var ball := ctx.ball
	if ball.held_by != null or _parry_cd > 0.0 or p.kick_ignore_time > 0.0:
		return
	if ball.last_kicker == p:
		return
	var a := p.position + Vector3(0, 0.3, 0)
	var b := p.hand_position()
	var bp := ball.state.position
	var ab := b - a
	var t := clampf((bp - a).dot(ab) / maxf(ab.length_squared(), 0.001), 0.0, 1.0)
	if bp.distance_to(a + ab * t) < 0.42:
		_punch = false
		_deflect(p, ctx)
