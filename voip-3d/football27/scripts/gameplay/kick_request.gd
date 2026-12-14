class_name KickRequest
extends RefCounted
## A player's intention to strike the ball. Resolved into an actual trajectory
## by KickPlanner at the moment of foot-ball contact.

enum Kind { GROUND_PASS, THROUGH_PASS, LOB_PASS, SHOT, FINESSE_SHOT, KNOCK_ON, CLEARANCE, THROW, CHIP_SHOT, CROSS }

const NAMES := ["Pass", "Through ball", "Lofted pass", "Shot", "Finesse shot", "Knock-on", "Clearance", "Throw", "Chip shot", "Cross"]

var kind: Kind = Kind.GROUND_PASS
## 0..1
var power := 0.5
## World-space aim direction from input / AI (may be zero).
var direction := Vector3.ZERO
## Optional explicit receiver.
var target_player: Node3D = null
## Optional explicit target point.
var target_point := Vector3.ZERO
var has_target_point := false


static func make(k: Kind, pwr: float, dir: Vector3) -> KickRequest:
	var r := KickRequest.new()
	r.kind = k
	r.power = clampf(pwr, 0.0, 1.0)
	r.direction = Vector3(dir.x, 0.0, dir.z)
	if r.direction.length() > 1.0:
		r.direction = r.direction.normalized()
	return r


func with_target(p: Vector3) -> KickRequest:
	target_point = p
	has_target_point = true
	return self


func with_receiver(p: Node3D) -> KickRequest:
	target_player = p
	return self


func is_shot() -> bool:
	return kind == Kind.SHOT or kind == Kind.FINESSE_SHOT or kind == Kind.CHIP_SHOT


static func is_shot_kind(k: int) -> bool:
	return k == Kind.SHOT or k == Kind.FINESSE_SHOT or k == Kind.CHIP_SHOT


static func kind_name(k: int) -> String:
	return NAMES[k] if k >= 0 and k < NAMES.size() else "Kick"
