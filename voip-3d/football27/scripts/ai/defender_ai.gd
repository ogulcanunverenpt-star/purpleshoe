class_name DefenderAI
extends PlayerController
## Outfield defender: stays goal-side of the ball carrier, closes down, jockeys
## at tackling distance and times standing tackles (more likely when the
## attacker's touch is heavy). Wins loose balls and clears them.

var aggression := 0.6
## 0 rash .. 1 only well-judged tackles (never from behind).
var judgement := 0.75
var _tackle_cd := 0.0
var _engage := 0.0
var home := Vector3.ZERO


func update(p: FootballPlayer, ctx: SimContext, dt: float) -> void:
	_tackle_cd = maxf(0.0, _tackle_cd - dt)
	look_at_ball(p, ctx)
	var holder := ctx.possession.holder
	var own_side := -ctx.attack_side(p.team_id)
	var own_goal := FieldDims.goal_centre(own_side)

	if holder == p:
		if not p.is_busy() and p.buffered_kick == null:
			var away := Vector3(-own_side, 0, -signf(p.position.z) * 0.4).normalized()
			p.request_kick(KickRequest.make(KickRequest.Kind.CLEARANCE, 0.8, away))
		p.move_intent = Vector3.ZERO
		return

	if holder != null and holder.team_id != p.team_id:
		var to_goal := own_goal - holder.position
		to_goal.y = 0.0
		# Stand off beyond the dribbler's touch; tighter when he is slow.
		var jockey := holder.position + to_goal.normalized() * (2.6 + holder.velocity.length() * 0.25)
		var dist := (holder.position - p.position).length()
		p.has_look_target = true
		p.look_target = holder.position
		var b := ctx.ball.state.position
		if _engage > 0.0:
			# Committed: step in toward the ball and tackle once in reach.
			_engage -= dt
			steer_to(p, Vector3(b.x, 0, b.z), 0.1, 99.0)
			var to_ball := Vector2(b.x - p.position.x, b.z - p.position.z).length()
			if to_ball < 1.35 and not p.is_busy():
				p.start_tackle()
				_engage = 0.0
				_tackle_cd = 1.3
			return
		steer_to(p, jockey, 0.25, 4.5)
		if dist < 3.6 and _tackle_cd <= 0.0 and not p.is_busy():
			var cp := holder.control_point()
			var loose := Vector2(b.x - cp.x, b.z - cp.z).length()
			# A heavy touch (well beyond normal close control) invites the challenge.
			var rate := aggression * 0.7 + (2.5 if loose > 1.3 else 0.0)
			# Coming from behind the carrier: a good defender does not dive in.
			var hv := holder.velocity
			hv.y = 0.0
			var behind := hv.length() > 1.5 and (p.position - holder.position).normalized().dot(hv.normalized()) < -0.4
			if behind and ctx.rng.randf() < judgement:
				rate = 0.0
			if ctx.rng.randf() < rate * dt:
				_engage = 0.7
		return

	if ctx.ball.held_by == null and holder == null:
		var ic: Array = ctx.intercept_for(p)
		steer_to(p, ic[0], 0.15, 3.0)
		return

	# Our team has it (or keeper holds it): drop back to a covering position.
	var cover := home if home != Vector3.ZERO else own_goal + Vector3(-own_side * 18.0, 0, 0)
	steer_to(p, cover, 1.0, 12.0)
