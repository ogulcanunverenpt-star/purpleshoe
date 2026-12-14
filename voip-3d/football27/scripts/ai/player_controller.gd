class_name PlayerController
extends RefCounted
## Base class for anything that drives a FootballPlayer's intents
## (human input, outfield AI, goalkeeper AI, test bots).


func update(_p: FootballPlayer, _ctx: SimContext, _dt: float) -> void:
	pass


## Steering helper: sets move/sprint intents to arrive at `target`.
static func steer_to(p: FootballPlayer, target: Vector3, arrive_radius: float = 0.5, sprint_beyond: float = 8.0) -> void:
	var to := target - p.position
	to.y = 0.0
	var d := to.length()
	if d < arrive_radius:
		p.move_intent = Vector3.ZERO
		p.sprint_intent = false
		return
	var slow := clampf(d / 2.5, 0.25, 1.0)
	p.move_intent = to / d * slow
	# Tired players save their sprints for long runs.
	p.sprint_intent = d > sprint_beyond and (p.stamina > 0.3 or d > sprint_beyond * 2.5)


static func look_at_ball(p: FootballPlayer, ctx: SimContext) -> void:
	p.has_look_target = true
	p.look_target = ctx.ball.state.position


## True if no opponent outfield player blocks the straight line from->to.
static func lane_clear(ctx: SimContext, p: FootballPlayer, from: Vector3, to: Vector3, width: float = 1.4) -> bool:
	var seg := to - from
	seg.y = 0.0
	var len2 := seg.length_squared()
	if len2 < 0.01:
		return true
	for q in ctx.opponents_of(p):
		if q.role == FootballPlayer.Role.GOALKEEPER:
			continue
		var rel := q.position - from
		rel.y = 0.0
		var t := clampf(rel.dot(seg) / len2, 0.0, 1.0)
		if (rel - seg * t).length() < width:
			return false
	return true


## Returns true if `p` would reach the loose ball before any teammate.
static func is_first_to_ball(p: FootballPlayer, ctx: SimContext) -> bool:
	var mine: float = ctx.intercept_for(p)[1]
	for q in ctx.teammates_of(p):
		if q.role == FootballPlayer.Role.GOALKEEPER:
			continue
		var theirs: float = ctx.intercept_for(q)[1]
		if theirs + 0.05 < mine:
			return false
	return true
