class_name Ball
extends Node3D
## Scene representation of the match ball. Physics is advanced explicitly by the
## simulation (see SimContext.tick) so the update order is deterministic.

signal contact(flags: int, speed: float)

const SUBSTEPS := 3

var state := BallState.new()
var world: BallWorld = null
## Goalkeeper currently holding the ball in his hands, or null.
var held_by: Node3D = null
## Increments every time the ball is struck; predictors use it to invalidate caches.
var kick_serial := 0
var last_kicker: Node3D = null
## True while the last strike was a deliberate kick (or throw-in) by a player's
## foot — the back-pass rule then stops his own keeper handling it.
var foot_pass := false

var _visual: Node3D
var _mesh: MeshInstance3D
var _contact_cooldown := 0.0


func _ready() -> void:
	_visual = Node3D.new()
	_visual.name = "Visual"
	add_child(_visual)
	_mesh = MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = BallPhysics.RADIUS
	sphere.height = BallPhysics.RADIUS * 2.0
	sphere.radial_segments = 48
	sphere.rings = 24
	_mesh.mesh = sphere
	var mat := ShaderMaterial.new()
	mat.shader = load("res://football27/shaders/ball.gdshader")
	_mesh.material_override = mat
	_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	_visual.add_child(_mesh)
	position = state.position


func simulate(dt: float) -> void:
	_contact_cooldown = maxf(0.0, _contact_cooldown - dt)
	if held_by != null and held_by.has_method("get_hold_point"):
		state.position = held_by.get_hold_point()
		state.velocity = held_by.get("velocity")
		state.spin = Vector3.ZERO
	else:
		var sub := dt / SUBSTEPS
		var flags := 0
		for i in SUBSTEPS:
			flags |= BallPhysics.step(state, sub, world)
		if flags != 0:
			var speed := state.velocity.length()
			if _contact_cooldown <= 0.0 or (flags & (BallPhysics.HIT_POST | BallPhysics.HIT_NET)) != 0:
				contact.emit(flags, speed)
				_contact_cooldown = 0.08
	position = state.position
	_spin_visual(dt)


func _spin_visual(dt: float) -> void:
	if _visual == null:
		return
	var w := state.spin
	var ang := w.length() * dt
	if ang > 1e-5:
		_visual.basis = (Basis(w.normalized(), ang) * _visual.basis).orthonormalized()


## Strikes the ball. Releases it from a goalkeeper's hands if needed.
func kick(vel: Vector3, ang: Vector3, by: Node3D) -> void:
	held_by = null
	state.velocity = vel
	state.spin = ang
	if state.position.y < BallPhysics.RADIUS:
		state.position.y = BallPhysics.RADIUS
	last_kicker = by
	foot_pass = false
	kick_serial += 1


## Sets velocity without counting as a kick (dribble touches, traps).
func nudge(vel: Vector3, ang: Vector3) -> void:
	state.velocity = vel
	state.spin = ang


func place(pos: Vector3) -> void:
	held_by = null
	state.set_state(Vector3(pos.x, maxf(pos.y, BallPhysics.RADIUS), pos.z))
	last_kicker = null
	kick_serial += 1
	position = state.position
	reset_physics_interpolation()


func is_loose() -> bool:
	return held_by == null


func ground_position() -> Vector3:
	return Vector3(state.position.x, 0.0, state.position.z)
