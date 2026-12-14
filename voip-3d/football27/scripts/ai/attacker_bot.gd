class_name AttackerBot
extends PlayerController
## Simple autonomous striker. Used to soak-test the gameplay loop headless
## (--bot) and as the opposition carrier in future modes: chase loose balls,
## dribble at goal, beat a defender with a knock-on, shoot from range.

var _shoot_range := 20.0


func update(p: FootballPlayer, ctx: SimContext, _dt: float) -> void:
	look_at_ball(p, ctx)
	var side := ctx.attack_side(p.team_id)
	var goal := FieldDims.goal_centre(side)
	if p.has_ball():
		var to_goal := goal - p.position
		to_goal.y = 0.0
		var dist := to_goal.length()
		var dir := to_goal / maxf(dist, 0.01)
		# Drift away from the nearest opponent.
		for q in ctx.opponents_of(p):
			var away := p.position - q.position
			away.y = 0.0
			var d := away.length()
			if d < 4.0 and q.role != FootballPlayer.Role.GOALKEEPER:
				dir = (dir + away.normalized() * (4.0 - d) * 0.25).normalized()
		p.move_intent = dir
		p.sprint_intent = dist > 28.0
		if p.is_busy() or p.buffered_kick != null:
			return
		if dist < _shoot_range and ctx.possession.holder_time > 0.35:
			var kind := KickRequest.Kind.SHOT if ctx.rng.randf() < 0.75 else KickRequest.Kind.FINESSE_SHOT
			p.request_kick(KickRequest.make(kind, ctx.rng.randf_range(0.5, 0.9), Vector3.ZERO))
			_shoot_range = ctx.rng.randf_range(14.0, 24.0)
		elif ctx.nearest_opponent_distance(p) < 3.0 and ctx.rng.randf() < 0.004:  # ~0.5 per second at 120 Hz
			p.request_kick(KickRequest.make(KickRequest.Kind.KNOCK_ON, 0.5, dir))
		return
	if ctx.ball.held_by != null:
		steer_to(p, Vector3(side * 25.0, 0, 0), 1.0, 10.0)
		return
	var ic: Array = ctx.intercept_for(p)
	steer_to(p, ic[0], 0.1, 3.0)
