class_name SupportAI
extends PlayerController
## Attacking teammate: finds space to receive, intercepts passes meant for him,
## and when in possession either shoots (clear lane, in range) or plays the
## ball back to the best-placed teammate (feet or into space).

var decision_delay := 0.8
var _was_holder := false


func update(p: FootballPlayer, ctx: SimContext, _dt: float) -> void:
	look_at_ball(p, ctx)
	var holder := ctx.possession.holder
	if holder == p:
		_on_ball(p, ctx)
		return
	_was_holder = false
	var side := ctx.attack_side(p.team_id)
	if ctx.ball.held_by == null and (holder == null or holder.team_id != p.team_id):
		if _should_chase(p, ctx):
			var ic: Array = ctx.intercept_for(p)
			steer_to(p, ic[0], 0.15, 4.0)
			return
	# Support run: offer an angle ahead of / beside the ball.
	var anchor := ctx.ball.ground_position()
	var off_z := 0.0
	if absf(anchor.z) > 5.0:
		off_z = -signf(anchor.z) * 11.0
	else:
		off_z = 11.0 if p.position.z >= anchor.z else -11.0
	var target := anchor + Vector3(side * 11.0, 0, off_z)
	var max_x := FieldDims.HALF_LENGTH - 9.0
	if side * target.x > max_x:
		target.x = side * max_x
	target = FieldDims.clamp_to_pitch(target, 3.0)
	steer_to(p, target, 1.2, 9.0)


func _should_chase(p: FootballPlayer, ctx: SimContext) -> bool:
	var ball := ctx.ball
	var last := ball.last_kicker as FootballPlayer
	var v := ball.state.velocity
	v.y = 0.0
	var to_me := p.position - ball.state.position
	to_me.y = 0.0
	# A pass from a teammate heading my way is mine.
	if last != null and last.team_id == p.team_id and last != p and v.length() > 1.5:
		if v.normalized().dot(to_me.normalized()) > 0.8:
			return true
		return false
	if ctx.possession.holder == null:
		return is_first_to_ball(p, ctx)
	return false


func _on_ball(p: FootballPlayer, ctx: SimContext) -> void:
	if not _was_holder:
		_was_holder = true
		decision_delay = ctx.rng.randf_range(0.45, 1.1)
	var side := ctx.attack_side(p.team_id)
	var goal := FieldDims.goal_centre(side)
	var to_goal := goal - p.position
	to_goal.y = 0.0
	# Carry the ball forward while deciding.
	var press := ctx.nearest_opponent_distance(p)
	p.move_intent = to_goal.normalized() * (0.55 if press > 4.0 else 0.3)
	p.sprint_intent = false
	if ctx.possession.holder_time < decision_delay and press > 2.2:
		return
	if p.is_busy() or p.buffered_kick != null:
		return
	var dist := to_goal.length()
	if dist < 24.0 and lane_clear(ctx, p, p.position, goal, 1.2) and ctx.rng.randf() < 0.55:
		var req := KickRequest.make(KickRequest.Kind.SHOT if ctx.rng.randf() < 0.7 else KickRequest.Kind.FINESSE_SHOT,
			ctx.rng.randf_range(0.55, 0.85), to_goal.normalized())
		req.direction = Vector3.ZERO  # let the planner pick the bigger gap
		p.request_kick(req)
		return
	# Find the best teammate.
	var best: FootballPlayer = null
	var best_score := -INF
	for mate in ctx.teammates_of(p):
		if mate.role == FootballPlayer.Role.GOALKEEPER:
			continue
		var progress := (mate.position.x - p.position.x) * side
		var clear := 1.0 if lane_clear(ctx, p, p.position, mate.position, 1.3) else -2.0
		var score := progress * 0.08 + clear + minf(ctx.nearest_opponent_distance(mate), 8.0) * 0.1
		if score > best_score:
			best_score = score
			best = mate
	if best == null:
		return
	var run_forward := best.velocity.x * side > 2.5
	var ahead := (best.position.x - p.position.x) * side > -2.0
	var kind := KickRequest.Kind.THROUGH_PASS if run_forward and ahead else KickRequest.Kind.GROUND_PASS
	var req2 := KickRequest.make(kind, ctx.rng.randf_range(0.35, 0.6), best.position - p.position).with_receiver(best)
	p.request_kick(req2)
