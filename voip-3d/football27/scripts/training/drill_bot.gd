class_name DrillBot
extends PlayerController
## Automated player for the newer training drills (bot runs only): collects
## the ball, then either dribbles through `waypoints`, passes towards
## `aim_point` or shoots with `aim_dir`. The session sets the fields.

enum Mode { PASS, DRIBBLE, SHOOT }

var mode := Mode.SHOOT
var aim_point := Vector3.ZERO
var aim_dir := Vector3.ZERO
var waypoints: Array = []
var power := 0.7
var hold := 0.4               # seconds on the ball before kicking
var enabled := true
var chase := true             # false: wait at `spot` until the ball arrives
var spot := Vector3.ZERO


func update(p: FootballPlayer, ctx: SimContext, _dt: float) -> void:
	look_at_ball(p, ctx)
	if not enabled:
		p.move_intent = Vector3.ZERO
		return
	if not p.has_ball():
		if not chase:
			steer_to(p, spot, 0.4, 6.0)
			return
		if ctx.ball.held_by != null or ctx.ball.state.velocity.length() > 9.0:
			p.move_intent = Vector3.ZERO
			return
		var ic: Array = ctx.intercept_for(p)
		steer_to(p, ic[0], 0.1, 3.0)
		return
	match mode:
		Mode.DRIBBLE:
			if waypoints.is_empty():
				p.move_intent = Vector3.ZERO
				return
			p.has_look_target = false   # face where we are going, not the ball
			var to: Vector3 = waypoints[0] - p.position
			to.y = 0.0
			p.move_intent = to.normalized() if to.length() > 0.1 else Vector3.ZERO
			p.sprint_intent = false
			# Slower (half stick) through sharp turns for close control.
			if p.move_intent != Vector3.ZERO and p.facing.angle_to(p.move_intent) > 0.5:
				p.move_intent *= 0.5
		_:
			var dir := (aim_point - p.position) if mode == Mode.PASS else aim_dir
			dir.y = 0.0
			p.move_intent = Vector3.ZERO
			if p.is_busy() or p.buffered_kick != null or ctx.possession.holder_time < hold:
				return
			var kind := KickRequest.Kind.GROUND_PASS if mode == Mode.PASS else KickRequest.Kind.SHOT
			p.request_kick(KickRequest.make(kind, power, dir.normalized()))
