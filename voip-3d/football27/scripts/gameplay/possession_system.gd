class_name PossessionSystem
extends RefCounted
## Decides who controls the ball and performs first touches and dribble touches.
## A player "has" the ball while it stays within close-control range; the ball
## is always physically simulated, so heavy touches can be lost or intercepted.

const CONTROL_RADIUS := 0.8
const CONTROL_HEIGHT := 0.95
const LOSE_RADIUS := 2.2
const STEAL_MARGIN := 0.35
## Chest / thigh control of a dropping ball.
const AERIAL_CONTROL_HEIGHT := 1.6
const AERIAL_CONTROL_RADIUS := 0.7

var ctx: SimContext
var holder: FootballPlayer = null
var last_touch: FootballPlayer = null
var holder_time := 0.0


func _init(context: SimContext) -> void:
	ctx = context


func team_in_possession() -> int:
	return holder.team_id if holder != null else -1


func update(dt: float) -> void:
	var ball := ctx.ball
	if ball.held_by != null:
		_set_holder(ball.held_by as FootballPlayer)
		holder_time += dt
		return
	var bp := ball.state.position

	if holder != null:
		var d := _dist_to_ball(holder)
		if not holder.can_control_ball() or d > LOSE_RADIUS or bp.y > 1.6:
			_set_holder(null)

	# Loose ball (or a poorly protected one) — find who gets to it.
	var best: FootballPlayer = null
	var best_d := INF
	for p: FootballPlayer in ctx.players:
		if p == holder or not p.can_control_ball():
			continue
		var d := _dist_to_ball(p)
		if p.role == FootballPlayer.Role.GOALKEEPER and p.can_use_hands(bp):
			continue  # keeper hands handled by KeeperAI (catch / parry)
		var aerial := bp.y > CONTROL_HEIGHT + BallPhysics.RADIUS
		if aerial:
			if p.is_busy() or bp.y > AERIAL_CONTROL_HEIGHT or d > AERIAL_CONTROL_RADIUS:
				continue
		elif d > CONTROL_RADIUS:
			continue
		var rel := (ball.state.velocity - p.velocity).length()
		var trap_limit := p.attributes.max_trap_speed() * (0.6 if aerial else 1.0)
		if rel > trap_limit:
			continue  # too hot to control: body collider deflects it instead
		if holder != null:
			# Interception of a loose dribble: must be clearly closer.
			# Interception only of a genuinely loose touch; otherwise it takes a tackle.
			var hd := _dist_to_ball(holder)
			if p.team_id == holder.team_id or hd < 0.9 or d > hd - STEAL_MARGIN:
				continue
		d -= PlayerAttributes.n(p.attributes.strength) * 0.1
		# Reading passes: defenders with good interceptions get to loose balls first.
		if last_touch != null and last_touch.team_id != p.team_id:
			d -= PlayerAttributes.n(p.attributes.interceptions) * 0.12
		if d < best_d:
			best_d = d
			best = p
	if best != null:
		_first_touch(best)
		_set_holder(best)

	if holder != null:
		holder_time += dt
		_dribble(holder, dt)


func _dist_to_ball(p: FootballPlayer) -> float:
	var b := ctx.ball.state.position
	var f := p.control_point()
	return Vector2(b.x - f.x, b.z - f.z).length()


func _set_holder(p: FootballPlayer) -> void:
	if p == holder:
		return
	var old := holder
	holder = p
	holder_time = 0.0
	if p != null:
		last_touch = p
		p.touch_timer = 0.0
	ctx.events.possession_changed.emit(p, old)


func force_holder(p: FootballPlayer) -> void:
	_set_holder(p)


func _first_touch(p: FootballPlayer) -> void:
	var ball := ctx.ball
	var v := ball.state.velocity
	var rel := v - p.velocity
	var skill := PlayerAttributes.n(p.attributes.ball_control)
	var difficulty := clampf(rel.length() / p.attributes.max_trap_speed(), 0.0, 1.0)
	var err := (1.0 - skill) * difficulty * 3.5 + difficulty * 0.4
	var aerial := ball.state.position.y > CONTROL_HEIGHT + BallPhysics.RADIUS
	if aerial:
		err *= 1.4  # chest / thigh cushion is harder than a foot trap
	var fwd := p.facing
	if p.move_intent.length() > 0.2:
		fwd = p.move_intent.normalized()
	var push := p.velocity + fwd * (0.8 + p.velocity.length() * 0.15)
	var noise := Vector3(ctx.rng.randfn(0.0, err), 0.0, ctx.rng.randfn(0.0, err))
	var out := push + noise
	out.y = minf(v.y, 0.0) * 0.15
	if aerial:
		out = p.velocity * 0.9 + fwd * 0.6 + noise * 0.7
		out.y = -1.5  # cushioned down to the feet
	ball.nudge(out, BallPhysics.rolling_spin(Vector3(out.x, 0, out.z)))
	ctx.events.first_touch.emit(p, 1.0 - clampf(err / 3.0, 0.0, 1.0))


func _dribble(p: FootballPlayer, dt: float) -> void:
	if p.is_busy():
		return
	var ball := ctx.ball
	var bs := ball.state
	if bs.position.y > BallPhysics.RADIUS + 0.25:
		return  # wait for it to drop
	p.touch_timer -= dt
	var speed := p.velocity.length()
	var fwd := p.facing
	var skill := PlayerAttributes.n(p.attributes.dribbling)
	var sprint := p.is_sprinting()
	var lead := 0.5 + speed * 0.11 * (1.35 if sprint else 1.0) * (1.25 - skill * 0.4)
	var target := p.position + fwd * lead
	var to_ball := bs.position - p.position
	to_ball.y = 0.0
	var along := to_ball.dot(fwd)
	var lateral := (to_ball - fwd * along).length()

	if speed < 0.7:
		# Close control while standing / shuffling: keep the ball glued in front.
		var pull := (target - bs.position)
		pull.y = 0.0
		var v := p.velocity + pull * 5.0
		v = v.limit_length(4.0)
		ball.nudge(v, BallPhysics.rolling_spin(v))
		return

	# Only touch the ball when it is actually at the player's feet.
	var cp := p.control_point()
	var at_feet := Vector2(bs.position.x - cp.x, bs.position.z - cp.z).length() < 1.0
	if at_feet and p.touch_timer <= 0.0 and (along < lead * 0.75 or lateral > 0.32 + (1.0 - skill) * 0.15):
		var touch_speed := speed + (0.6 + speed * (0.12 if sprint else 0.07)) * (1.15 - skill * 0.3)
		var correction := (target - bs.position)
		correction.y = 0.0
		var dir := (fwd * 1.0 + correction * 0.6).normalized()
		var wobble := (1.0 - skill) * (0.35 if sprint else 0.15)
		dir = dir.rotated(Vector3.UP, ctx.rng.randfn(0.0, wobble * 0.25))
		var v2 := dir * touch_speed
		ball.nudge(v2, BallPhysics.rolling_spin(v2))
		p.touch_timer = lerpf(0.30, 0.20, skill) * (0.85 if sprint else 1.0)
		p.on_dribble_touch()
