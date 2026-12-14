class_name BallState
extends RefCounted
## Plain kinematic state of the ball. Shared by the live Ball node and by
## predictors / kick solvers that simulate copies of it.

var position := Vector3(0.0, 0.11, 0.0)
var velocity := Vector3.ZERO
## Angular velocity in rad/s (world space).
var spin := Vector3.ZERO
## Object that was last touched in a collision (player, post...), or null.
var last_contact: Object = null


func copy() -> BallState:
	var s := BallState.new()
	s.position = position
	s.velocity = velocity
	s.spin = spin
	return s


func set_state(pos: Vector3, vel: Vector3 = Vector3.ZERO, ang: Vector3 = Vector3.ZERO) -> void:
	position = pos
	velocity = vel
	spin = ang
