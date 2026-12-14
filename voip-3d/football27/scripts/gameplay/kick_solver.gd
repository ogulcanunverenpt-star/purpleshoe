class_name KickSolver
extends RefCounted
## Inverse trajectory solvers. Given a desired outcome (arrive at a point with a
## given pace, land at a point, pass through a point in the goal) they return
## the launch velocity + spin, using the real BallPhysics model so that what the
## solver predicts is what the live ball does.

const SOLVER_DT := 1.0 / 60.0


class Result:
	extends RefCounted
	var velocity := Vector3.ZERO
	var spin := Vector3.ZERO


static func _horizontal(v: Vector3) -> Vector3:
	return Vector3(v.x, 0.0, v.z)


## Rolling pass from `from` that still has `arrive_speed` when it reaches `to`.
static func ground_pass(from: Vector3, to: Vector3, arrive_speed: float) -> Result:
	var r := Result.new()
	var d := _horizontal(to - from)
	var dist := d.length()
	var dir := d / dist if dist > 1e-4 else Vector3(1, 0, 0)
	var speed := BallPhysics.ground_speed_for_distance(maxf(dist, 0.1), maxf(arrive_speed, 0.0))
	r.velocity = dir * speed
	r.spin = BallPhysics.rolling_spin(r.velocity)
	return r


## Lofted ball launched at `angle` (radians) whose first bounce is at `to`.
static func lofted(from: Vector3, to: Vector3, angle: float, backspin: float = 8.0) -> Result:
	var d := _horizontal(to - from)
	var dist := maxf(d.length(), 1.0)
	var dir := d / dist if d.length() > 1e-4 else Vector3(1, 0, 0)
	var speed := sqrt(BallPhysics.GRAVITY * dist / maxf(sin(2.0 * angle), 0.2))
	var r := Result.new()
	r.spin = dir.cross(Vector3.UP) * backspin
	for i in 5:
		r.velocity = dir * (speed * cos(angle)) + Vector3.UP * (speed * sin(angle))
		var landed := _first_landing_distance(from, r.velocity, r.spin, dir)
		if landed <= 0.01:
			break
		var ratio := dist / landed
		speed *= sqrt(clampf(ratio, 0.5, 2.0))
		if absf(ratio - 1.0) < 0.01:
			break
	r.velocity = dir * (speed * cos(angle)) + Vector3.UP * (speed * sin(angle))
	return r


static func _first_landing_distance(from: Vector3, vel: Vector3, spin: Vector3, dir: Vector3) -> float:
	var s := BallState.new()
	s.set_state(Vector3(from.x, maxf(from.y, BallPhysics.RADIUS), from.z), vel, spin)
	for i in int(8.0 / SOLVER_DT):
		var prev := s.position
		var flags := BallPhysics.step(s, SOLVER_DT)
		if flags & BallPhysics.HIT_GROUND or (i > 3 and BallPhysics.is_on_ground(s)):
			# Interpolate back to the exact touchdown point along this step.
			var dy := prev.y - s.position.y
			var f := clampf((prev.y - BallPhysics.RADIUS) / dy, 0.0, 1.0) if dy > 1e-5 else 1.0
			return _horizontal(prev.lerp(s.position, f) - from).dot(dir)
	return _horizontal(s.position - from).dot(dir)


## Struck ball with `speed` that passes through `target` (e.g. a point on the goal
## line), including drag and the Magnus curve from the given spin components.
## side_spin: rad/s about +Y (positive curls to the ball's left).
## top_spin: rad/s of topspin (positive dips, negative floats).
static func driven(from: Vector3, target: Vector3, speed: float, side_spin: float, top_spin: float) -> Result:
	var d := _horizontal(target - from)
	var dist := maxf(d.length(), 0.5)
	var base_dir := d / dist if d.length() > 1e-4 else Vector3(1, 0, 0)
	var h := target.y - maxf(from.y, BallPhysics.RADIUS)
	var g := BallPhysics.GRAVITY
	var v2 := speed * speed
	var disc := v2 * v2 - g * (g * dist * dist + 2.0 * h * v2)
	var pitch := 0.0
	if disc >= 0.0:
		pitch = atan((v2 - sqrt(disc)) / (g * dist))
	else:
		pitch = PI * 0.25
	# First guess for the curl: aim off by the expected Magnus bend.
	var yaw := 0.0
	var est_t := dist / maxf(speed * 0.85, 1.0)
	var bend := 0.5 * BallPhysics.MAGNUS_K * side_spin * speed * 0.8 * est_t * est_t
	# Positive side spin bends left, and positive yaw also turns left, so aim right.
	yaw = clampf(-bend / dist, -0.5, 0.5)
	# 2-D Newton iteration on (yaw, pitch) with a finite-difference Jacobian.
	var best_err := INF
	var best := Vector2(yaw, pitch)
	var x := Vector2(yaw, pitch)
	for i in 6:
		var e0 := _shot_error(from, target, base_dir, speed, side_spin, top_spin, x)
		var err_len := e0.length()
		if err_len < best_err:
			best_err = err_len
			best = x
		if err_len < 0.02:
			break
		var fd := 0.004
		var ey := _shot_error(from, target, base_dir, speed, side_spin, top_spin, x + Vector2(fd, 0))
		var ep := _shot_error(from, target, base_dir, speed, side_spin, top_spin, x + Vector2(0, fd))
		var j := Transform2D((ey - e0) / fd, (ep - e0) / fd, Vector2.ZERO)
		if absf(j.determinant()) < 1e-6:
			break
		var dx := j.affine_inverse().basis_xform(-e0)
		x += dx.limit_length(0.3)
	return _shot_result(base_dir, speed, side_spin, top_spin, best)


static func _shot_result(base_dir: Vector3, speed: float, side_spin: float, top_spin: float, x: Vector2) -> Result:
	var r := Result.new()
	var hdir := base_dir.rotated(Vector3.UP, x.x)
	r.velocity = hdir * (speed * cos(x.y)) + Vector3.UP * (speed * sin(x.y))
	r.spin = Vector3.UP * side_spin + Vector3.UP.cross(hdir) * top_spin
	return r


## (lateral, vertical) miss of the solved shot at the target plane.
static func _shot_error(from: Vector3, target: Vector3, base_dir: Vector3, speed: float, side_spin: float, top_spin: float, x: Vector2) -> Vector2:
	var r := _shot_result(base_dir, speed, side_spin, top_spin, x)
	var hit := _crossing(from, r.velocity, r.spin, target, base_dir, true)
	if hit.size() == 3:
		# Landed short of the plane: continuous "too low" error that keeps
		# growing with the shortfall so Newton still has a gradient.
		var land: Vector3 = hit[0]
		var short := (target - land).dot(base_dir)
		var lat := (land - target).dot(base_dir.cross(Vector3.UP))
		return Vector2(lat, BallPhysics.RADIUS - target.y - short * 0.25)
	if hit.is_empty():
		return Vector2(0.0, -10.0)
	var cross: Vector3 = hit[0]
	var lateral_axis := base_dir.cross(Vector3.UP)
	return Vector2((cross - target).dot(lateral_axis), cross.y - target.y)


## Simulates until the ball crosses the vertical plane through `target`
## perpendicular to `axis`. Returns [crossing_point, time] or [] if never.
## With stop_on_ground, a ball launched into the air that lands first returns
## [landing_point, time, "short"].
static func _crossing(from: Vector3, vel: Vector3, spin: Vector3, target: Vector3, axis: Vector3, stop_on_ground: bool = false) -> Array:
	var s := BallState.new()
	s.set_state(Vector3(from.x, maxf(from.y, BallPhysics.RADIUS), from.z), vel, spin)
	var prev := s.position
	var t := 0.0
	var airborne := not BallPhysics.is_on_ground(s)
	for i in int(4.0 / SOLVER_DT):
		prev = s.position
		var flags := BallPhysics.step(s, SOLVER_DT)
		t += SOLVER_DT
		if stop_on_ground and airborne and (flags & BallPhysics.HIT_GROUND or BallPhysics.is_on_ground(s)):
			if (s.position - target).dot(axis) < 0.0:
				return [s.position, t, "short"]
		var a := (prev - target).dot(axis)
		var b := (s.position - target).dot(axis)
		if a < 0.0 and b >= 0.0:
			var f := a / (a - b)
			return [prev.lerp(s.position, f), t - SOLVER_DT * (1.0 - f)]
		if s.velocity.length() < 0.5:
			break
	return []


## Rotates the launch velocity by Gaussian yaw / pitch errors (radians).
static func apply_error(r: Result, sigma_yaw: float, sigma_pitch: float, rng: RandomNumberGenerator, pitch_bias: float = 0.0) -> void:
	var v := r.velocity
	var speed := v.length()
	if speed < 1e-4:
		return
	var yaw_err := rng.randfn(0.0, sigma_yaw)
	var pitch_err := rng.randfn(0.0, sigma_pitch) + pitch_bias
	v = v.rotated(Vector3.UP, yaw_err)
	var h := _horizontal(v)
	if h.length() > 1e-4:
		var axis := h.normalized().cross(Vector3.UP)
		v = v.rotated(axis, pitch_err)  # rotation about the right axis: positive lifts the ball
	r.velocity = v
	if r.spin.length() > 0.0:
		r.spin = r.spin.rotated(Vector3.UP, yaw_err)
