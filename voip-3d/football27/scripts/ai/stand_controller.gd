class_name StandController
extends PlayerController
## Walks to a spot and waits there watching the ball (shoot-out line-ups,
## drill extras). Never plays the ball.

var spot := Vector3.ZERO
var has_spot := false


static func at(point: Vector3) -> StandController:
	var c := StandController.new()
	c.spot = point
	c.has_spot = true
	return c


func update(p: FootballPlayer, ctx: SimContext, _dt: float) -> void:
	look_at_ball(p, ctx)
	p.walk_intent = true
	if has_spot:
		steer_to(p, spot, 0.3, 99.0)
	else:
		p.move_intent = Vector3.ZERO
		p.sprint_intent = false
