class_name BallPhysics
extends RefCounted
## Deterministic football flight / bounce / roll model.
##
## Pure static functions over BallState, with no scene-tree dependencies, so the
## live ball, AI trajectory prediction, kick solvers and unit tests all run the
## exact same physics.
##
## Model summary
##  * Air: gravity + quadratic drag with a smooth "drag crisis" (Cd 0.40 -> 0.23
##    between 9 and 14 m/s) + Magnus lift  a = K (w x v), capped at Cl = 0.35.
##  * Bounce: speed-dependent restitution on grass and Coulomb friction impulse
##    that couples linear and angular velocity (thin spherical shell, I = 2/3 m r^2).
##  * Ground: sliding friction until the contact point stops slipping, then a
##    pure-rolling regime with rolling resistance (effective inertia factor 0.6).

const RADIUS := 0.11
const MASS := 0.43
const GRAVITY := 9.81
const AIR_DENSITY := 1.225
const CROSS_AREA := PI * RADIUS * RADIUS
## 0.5 * rho * A / m  — multiply by Cd and v^2 for drag deceleration.
const DRAG_BASE := 0.5 * AIR_DENSITY * CROSS_AREA / MASS
## 0.5 * rho * A * r / m — Magnus acceleration per (rad/s * m/s).
const MAGNUS_K := 0.5 * AIR_DENSITY * CROSS_AREA * RADIUS / MASS
const MAX_LIFT_COEFF := 0.35
const SPIN_DECAY_AIR := 0.12          # 1/s
const SPIN_DECAY_GROUND_YAW := 4.0    # 1/s, side spin dies quickly on grass

const GROUND_EPS := 0.002
const ROLL_VY_THRESHOLD := 0.45       # below this impact speed the ball settles
const RESTITUTION_MAX := 0.72
const RESTITUTION_MIN := 0.45
const BOUNCE_FRICTION := 0.55
const SLIDE_FRICTION := 0.40
const SLIDE_THRESHOLD := 0.25         # m/s of contact slip that counts as sliding
const ROLL_RESISTANCE := 1.6          # m/s^2 before the rolling inertia factor
## Fraction of a centre-of-mass force that decelerates a rolling thin shell:
## m / (m + I/r^2) = 1 / (1 + 2/3) = 0.6
const ROLLING_INERTIA := 0.6
## Fraction of contact slip removed by a friction impulse that achieves rolling.
const SHELL_ROLL_FRACTION := 0.4

# Contact flags returned by step()
const HIT_GROUND := 1
const HIT_POST := 2
const HIT_NET := 4
const HIT_BOARD := 8
const HIT_PLAYER := 16


static func drag_coefficient(speed: float) -> float:
	return lerpf(0.40, 0.23, smoothstep(9.0, 14.0, speed))


static func drag_decel(speed: float) -> float:
	return DRAG_BASE * drag_coefficient(speed) * speed * speed


static func rolling_spin(horizontal_velocity: Vector3) -> Vector3:
	return Vector3.UP.cross(horizontal_velocity) / RADIUS


static func is_on_ground(s: BallState) -> bool:
	return s.position.y <= RADIUS + GROUND_EPS and s.velocity.y <= ROLL_VY_THRESHOLD


## Advances the state by dt seconds. Returns a bitmask of HIT_* flags.
static func step(s: BallState, dt: float, world: BallWorld = null) -> int:
	var flags := 0
	var prev := s.position
	if is_on_ground(s):
		_step_ground(s, dt)
	else:
		_step_air(s, dt)
	s.position += s.velocity * dt

	if s.position.y < RADIUS:
		s.position.y = RADIUS
		if s.velocity.y < -ROLL_VY_THRESHOLD:
			_bounce(s)
			flags |= HIT_GROUND
		else:
			s.velocity.y = 0.0

	if world != null:
		flags |= world.collide(s, prev)
	return flags


static func _step_air(s: BallState, dt: float) -> void:
	var v := s.velocity
	var speed := v.length()
	var acc := Vector3(0.0, -GRAVITY, 0.0)
	if speed > 1e-4:
		acc -= v * (DRAG_BASE * drag_coefficient(speed) * speed)
		var magnus := s.spin.cross(v) * MAGNUS_K
		var cap := DRAG_BASE * MAX_LIFT_COEFF * speed * speed
		var mag_len := magnus.length()
		if mag_len > cap:
			magnus *= cap / mag_len
		acc += magnus
	s.velocity = v + acc * dt
	s.spin *= exp(-SPIN_DECAY_AIR * dt)


static func _step_ground(s: BallState, dt: float) -> void:
	var vt := Vector3(s.velocity.x, 0.0, s.velocity.z)
	var slip := vt + s.spin.cross(Vector3(0.0, -RADIUS, 0.0))
	slip.y = 0.0
	var slip_len := slip.length()
	if slip_len > SLIDE_THRESHOLD:
		# Sliding: full air drag on the centre of mass + kinetic friction exchange.
		var sp := vt.length()
		if sp > 1e-4:
			vt -= vt * (DRAG_BASE * drag_coefficient(sp) * sp * dt)
		var dv_mag := minf(SLIDE_FRICTION * GRAVITY * dt, slip_len * SHELL_ROLL_FRACTION)
		var dv := -slip / slip_len * dv_mag
		vt += dv
		s.spin += Vector3.DOWN.cross(dv) * (1.5 / RADIUS)
	else:
		# Pure rolling constraint.
		var sp := vt.length()
		if sp > 1e-5:
			var dec := ROLLING_INERTIA * (ROLL_RESISTANCE + drag_decel(sp)) * dt
			var new_sp := maxf(0.0, sp - dec)
			vt = vt * (new_sp / sp)
		else:
			vt = Vector3.ZERO
		var yaw := s.spin.y * exp(-SPIN_DECAY_GROUND_YAW * dt)
		s.spin = rolling_spin(vt)
		s.spin.y = yaw
	s.velocity = vt


static func _bounce(s: BallState) -> void:
	var vn := s.velocity.y
	var impact := -vn
	var e := clampf(RESTITUTION_MAX - 0.012 * impact, RESTITUTION_MIN, RESTITUTION_MAX)
	var vt := Vector3(s.velocity.x, 0.0, s.velocity.z)
	var slip := vt + s.spin.cross(Vector3(0.0, -RADIUS, 0.0))
	slip.y = 0.0
	var slip_len := slip.length()
	if slip_len > 1e-4:
		var dv_mag := minf(BOUNCE_FRICTION * (1.0 + e) * impact, slip_len * SHELL_ROLL_FRACTION)
		var dv := -slip / slip_len * dv_mag
		vt += dv
		s.spin += Vector3.DOWN.cross(dv) * (1.5 / RADIUS)
	s.velocity = Vector3(vt.x, impact * e, vt.z)


## Runs the model forward and returns sampled positions (sample every `dt`).
static func predict(start: BallState, duration: float, dt: float, world: BallWorld = null) -> PackedVector3Array:
	var s := start.copy()
	var out := PackedVector3Array()
	var steps := int(ceil(duration / dt))
	out.resize(steps + 1)
	out[0] = s.position
	for i in steps:
		step(s, dt, world)
		out[i + 1] = s.position
	return out


## 1-D rolling model identical to the pure-rolling branch of step().
## Returns the distance travelled while the speed decays from v0 to v_end.
static func roll_distance(v0: float, v_end: float = 0.0, dt: float = 1.0 / 120.0) -> float:
	var v := v0
	var dist := 0.0
	var guard := 0
	while v > v_end and guard < 20000:
		var nv := maxf(0.0, v - ROLLING_INERTIA * (ROLL_RESISTANCE + drag_decel(v)) * dt)
		dist += nv * dt
		v = nv
		guard += 1
	return dist


## Launch speed for a rolling pass so the ball still has `v_end` m/s after `distance` metres.
static func ground_speed_for_distance(distance: float, v_end: float) -> float:
	var lo := v_end
	var hi := 45.0
	for i in 24:
		var mid := (lo + hi) * 0.5
		if roll_distance(mid, v_end) < distance:
			lo = mid
		else:
			hi = mid
	return (lo + hi) * 0.5
