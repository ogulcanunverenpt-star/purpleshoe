class_name FootballPlayer
extends Node3D
## A footballer: kinematic locomotion with attribute-driven acceleration, top
## speed, turning and stamina; action state machine (kick wind-up / contact,
## standing / slide tackle, header, goalkeeper dive, hold, throw, stumble).
## Decision making lives in a PlayerController; presentation in PlayerModel.

enum Role { OUTFIELD, GOALKEEPER }
enum Action { NONE, KICK, TACKLE, DIVE, GETUP, STUMBLE, THROW, SLIDE, HEADER }

const KICK_REACH := 1.3
const KICK_REACH_HOLDER := 2.1
const BUFFER_TIME := 0.45
const AERIAL_BUFFER_TIME := 0.9
const WALK_SPEED := 1.9
## Distance from the body centre to the ball at the moment of a planted-foot strike.
const STRIKE_OFFSET := 0.55
const HEAD_HEIGHT := 1.72
const SLIDE_TIME := 0.62

var role: Role = Role.OUTFIELD
var team_id := 0
var attributes := PlayerAttributes.new()
var display_name := "Player"
## Database identity (empty for generated test players).
var player_id := ""
var appearance := {}
var height_scale := 1.0          # body height / 1.80 m: model size and head height
var body_mass_index := 23.0
var set_piece_roles := PackedStringArray()   # "captain", "penalty", "free_kick", "corner"
var shirt_number := 9
var kit_primary := Color(0.85, 0.1, 0.15)
var kit_shorts := Color.WHITE
var kit_socks := Color(0.85, 0.1, 0.15)
var skin_tone := Color(0.78, 0.58, 0.44)
var hair_color := Color(0.12, 0.08, 0.05)
## Full kit description (TeamData.kit()) for the rigged character model.
var kit_def := {}
## Visual model: rigged MakeHuman-based footballers (AvatarModel) or the light
## primitive PlayerModel. Unit tests leave this false (no GLB loading).
static var use_avatars := false

var ctx: SimContext = null
var controller: PlayerController = null
var is_human := false

# --- kinematics
var velocity := Vector3.ZERO
var facing := Vector3(1, 0, 0)
var stamina := 1.0
## Match-long fatigue ceiling (MatchRules lowers it with minutes played) and
## the game time the player came on.
var max_stamina := 1.0
var on_since := 0.0
var body_radius := 0.38
var body_segment: BallWorld.Segment

# --- intents (written by the controller every tick)
var move_intent := Vector3.ZERO
var sprint_intent := false
var walk_intent := false
## Set-piece taker / restricted player: may turn and kick but not move.
var hold_position := false
var look_target := Vector3.ZERO
var has_look_target := false

# --- action state
var action: Action = Action.NONE
var action_time := 0.0
var action_duration := 0.0
var kick_req: KickRequest = null
var kick_contact_time := 0.1
var kick_done := false
var buffered_kick: KickRequest = null
var buffer_left := 0.0
var kick_ignore_time := 0.0   # just kicked / stunned: cannot control the ball
var touch_timer := 0.0
var dive_from := Vector3.ZERO
var dive_to := Vector3.ZERO
var dive_height := 0.0
var dive_side := 1.0
var tackle_resolved := false
var distance_run := 0.0
var slide_dir := Vector3.ZERO
var slide_resolved := false
var jump_offset := 0.0       # current header jump height (model + head position)
# Match bookkeeping
var formation_slot := -1
## AI debug info (written by controllers; drawn by AIDebugOverlay).
var ai_state := ""
var ai_target := Vector3.ZERO
var ai_note := ""
var yellow_cards := 0
var sent_off := false
## Target written by MatchRules during dead-ball situations.
var set_piece_target := Vector3.ZERO
var has_set_piece_target := false

var model: PlayerModel = null   # PlayerModel or its rigged subclass AvatarModel


func _init() -> void:
	body_segment = BallWorld.Segment.new(Vector3.ZERO, Vector3.UP, 0.24, 0.3, 0.55, BallPhysics.HIT_PLAYER)
	body_segment.owner = self


func _ready() -> void:
	_make_model()


func _make_model() -> void:
	model = AvatarModel.new() if use_avatars else PlayerModel.new()
	model.name = "Model"
	add_child(model)
	model.build(self)


## Rebuilds the visual model (after a substitution changed who this is).
func rebuild_model() -> void:
	if model != null:
		remove_child(model)
		model.queue_free()
		model = null
	if is_inside_tree():
		_make_model()


func setup(p_role: Role, p_team: int, attrs: PlayerAttributes, p_name: String, number: int) -> void:
	role = p_role
	team_id = p_team
	attributes = attrs
	display_name = p_name
	shirt_number = number


# ---------------------------------------------------------------- queries
func control_point() -> Vector3:
	return position + facing * 0.45


func can_control_ball() -> bool:
	return kick_ignore_time <= 0.0 and action != Action.DIVE and action != Action.GETUP \
		and action != Action.STUMBLE and action != Action.THROW and action != Action.SLIDE \
		and action != Action.HEADER


func is_busy() -> bool:
	return action != Action.NONE


func is_diving() -> bool:
	return action == Action.DIVE or action == Action.GETUP


func is_grounded_action() -> bool:
	return action == Action.SLIDE or action == Action.DIVE or action == Action.GETUP


func head_position() -> Vector3:
	return position + facing * 0.08 + Vector3(0, HEAD_HEIGHT * height_scale + jump_offset, 0)


func is_sprinting() -> bool:
	return sprint_intent and velocity.length() > attributes.jog_speed() * 0.95


func has_ball() -> bool:
	return ctx != null and ctx.possession.holder == self


func is_holding_ball_in_hands() -> bool:
	return ctx != null and ctx.ball.held_by == self


## Goalkeepers may handle the ball inside their own penalty area.
func can_use_hands(ball_pos: Vector3) -> bool:
	if role != Role.GOALKEEPER or ctx == null:
		return false
	if back_pass_restricted():
		return false
	var own_goal := -ctx.attack_side(team_id)
	return FieldDims.is_inside_penalty_area(Vector3(ball_pos.x, 0, ball_pos.z), own_goal)


## Law 12 back-pass: a ball deliberately kicked (or thrown in) to the keeper by
## a team-mate, untouched since, must be played with the feet.
func back_pass_restricted() -> bool:
	if ctx == null or ctx.ball == null or not ctx.ball.foot_pass:
		return false
	var k := ctx.ball.last_kicker as FootballPlayer
	return k != null and k != self and k.team_id == team_id and ctx.possession.last_touch == k


func get_hold_point() -> Vector3:
	return position + facing * 0.32 + Vector3(0, 1.05, 0)


## Approximate positions of both hands (for goalkeeper catches).
func hand_position() -> Vector3:
	if action == Action.DIVE or action == Action.GETUP:
		var t := clampf(action_time / maxf(action_duration, 0.01), 0.0, 1.0)
		var lateral := (dive_to - dive_from)
		lateral.y = 0.0
		var side_dir := lateral.normalized() if lateral.length() > 0.1 else facing.cross(Vector3.UP) * dive_side
		var h := lerpf(1.6, dive_height, t)
		return position + side_dir * 0.75 + Vector3(0, h, 0)
	return position + facing * 0.35 + Vector3(0, 1.2, 0)


# ---------------------------------------------------------------- commands
func request_kick(req: KickRequest) -> void:
	buffered_kick = req
	var aerial := ctx != null and ctx.ball.held_by == null and ctx.ball.state.position.y > 1.0
	buffer_left = AERIAL_BUFFER_TIME if aerial else BUFFER_TIME
	_try_start_buffered_kick()


func start_tackle() -> void:
	if is_busy() or kick_ignore_time > 0.0:
		return
	action = Action.TACKLE
	action_time = 0.0
	action_duration = 0.45
	tackle_resolved = false


## Slide tackle along the facing direction. Wins the ball if the sliding foot
## reaches it first; taking the opponent's legs first is a foul.
func start_slide() -> void:
	if is_busy() or kick_ignore_time > 0.0 or is_holding_ball_in_hands() or hold_position:
		return
	action = Action.SLIDE
	action_time = 0.0
	action_duration = SLIDE_TIME
	slide_resolved = false
	var spd := velocity.length()
	slide_dir = facing
	velocity = slide_dir * clampf(spd + 1.8, 5.0, 9.5)


func start_dive(target: Vector3, duration: float) -> void:
	if action == Action.DIVE:
		return
	action = Action.DIVE
	action_time = 0.0
	action_duration = maxf(duration, 0.2)
	dive_from = position
	var lateral := target - position
	lateral.y = 0.0
	var max_reach := 1.6 + PlayerAttributes.n(attributes.gk_diving) * 1.3
	if lateral.length() > max_reach:
		lateral = lateral.normalized() * max_reach
	dive_to = position + lateral * 0.75   # body travels, hands reach the rest
	dive_height = clampf(target.y, 0.2, 2.4)
	dive_side = signf(facing.cross(Vector3.UP).dot(lateral))
	if dive_side == 0.0:
		dive_side = 1.0


func start_throw(req: KickRequest) -> void:
	action = Action.THROW
	action_time = 0.0
	action_duration = 0.55
	kick_req = req
	kick_done = false
	kick_contact_time = 0.3


func stumble(duration: float) -> void:
	if action == Action.SLIDE or action == Action.DIVE:
		return
	action = Action.STUMBLE
	action_time = 0.0
	action_duration = duration
	kick_ignore_time = maxf(kick_ignore_time, duration)


func on_dribble_touch() -> void:
	if model != null:
		model.on_touch()


# ---------------------------------------------------------------- simulation
func integrate(dt: float) -> void:
	kick_ignore_time = maxf(0.0, kick_ignore_time - dt)
	if buffer_left > 0.0:
		buffer_left -= dt
		if buffer_left <= 0.0:
			buffered_kick = null
	if action != Action.NONE:
		action_time += dt
		_update_action(dt)
	if action == Action.NONE and buffered_kick != null:
		_try_start_buffered_kick()

	if action == Action.DIVE:
		var t := clampf(action_time / action_duration, 0.0, 1.0)
		var e := 1.0 - pow(1.0 - t, 2.2)
		var np := dive_from.lerp(dive_to, e)
		velocity = (np - position) / maxf(dt, 1e-4)
		position = np
		return
	if action == Action.GETUP:
		velocity = velocity.move_toward(Vector3.ZERO, 20.0 * dt)
		position += velocity * dt
		_clamp_to_arena()
		return
	if action == Action.SLIDE:
		velocity = velocity.move_toward(Vector3.ZERO, 9.0 * dt)
		position += velocity * dt
		_clamp_to_arena()
		distance_run += velocity.length() * dt
		return

	var a := attributes
	var top := a.sprint_speed() if sprint_intent else a.jog_speed()
	if walk_intent and not sprint_intent:
		top = WALK_SPEED
	# Fatigue: tired players are slower and accelerate less.
	var fatigue := clampf(stamina / 0.35, 0.0, 1.0)
	if sprint_intent:
		top *= lerpf(0.82, 1.0, fatigue)
	else:
		top *= lerpf(0.92, 1.0, fatigue)
	if has_ball():
		top *= 0.93
	match action:
		Action.KICK, Action.TACKLE:
			top *= 0.45
		Action.STUMBLE:
			top *= 0.15
		Action.THROW, Action.HEADER:
			top = 0.0 if action == Action.THROW else top * 0.5
	if hold_position:
		top = 0.0
	if is_holding_ball_in_hands():
		top = minf(top, a.jog_speed() * 0.6)
	var intent := move_intent.limit_length(1.0)
	intent.y = 0.0
	# Dribble assist: chase our own touch when the ball has run ahead of the feet.
	if has_ball() and not is_busy():
		var to_ball := ctx.ball.state.position - control_point()
		to_ball.y = 0.0
		if to_ball.length() > 0.8:
			var want := intent.length()
			var chase := to_ball.normalized()
			intent = (intent * 0.35 + chase * maxf(want, 0.6)).limit_length(maxf(want, 0.6))
			# Run onto the touch: it must not roll away faster than we can follow.
			var bspeed := Vector2(ctx.ball.state.velocity.x, ctx.ball.state.velocity.z).length()
			top = maxf(top, minf(a.sprint_speed() * 0.93, bspeed + 1.5))
			intent = intent.normalized()
	var desired := intent * top
	var accel := a.accel_rate() * lerpf(0.8, 1.0, fatigue)
	# Planted-foot strike: step in so the kicking foot actually meets the ball.
	if action == Action.KICK and not kick_done and ctx != null and ctx.ball.held_by == null:
		var to_b := ctx.ball.state.position - position
		to_b.y = 0.0
		var dist_b := to_b.length()
		var remaining := maxf(kick_contact_time - action_time, dt)
		if dist_b > STRIKE_OFFSET:
			var need := (dist_b - STRIKE_OFFSET) / remaining
			desired = to_b / dist_b * minf(need, a.sprint_speed())
			accel = 40.0
	if desired.length() < velocity.length() - 0.05:
		accel = 11.0
	# Sharp turns at speed: plant and re-accelerate (momentum).
	if velocity.length() > 3.0 and desired.length() > 0.5:
		var turn := velocity.angle_to(desired)
		if turn > 1.0:
			accel = lerpf(accel, 13.0, 0.5)
	velocity += (desired - velocity).limit_length(accel * dt)
	velocity.y = 0.0
	position += velocity * dt
	position.y = 0.0
	distance_run += velocity.length() * dt
	_clamp_to_arena()

	# Stamina
	var spd := velocity.length()
	if sprint_intent and spd > a.jog_speed():
		stamina -= dt * 0.05 * (1.45 - PlayerAttributes.n(a.stamina) * 0.7)
	else:
		stamina += dt * (0.035 if spd < a.jog_speed() * 0.7 else 0.015)
	stamina = clampf(stamina, 0.0, max_stamina)

	_update_facing(dt)


func _clamp_to_arena() -> void:
	var lim_x := FieldDims.HALF_LENGTH + FieldDims.BOARD_OFFSET - 0.6
	var lim_z := FieldDims.HALF_WIDTH + FieldDims.BOARD_OFFSET - 0.6
	position.x = clampf(position.x, -lim_x, lim_x)
	position.z = clampf(position.z, -lim_z, lim_z)
	position.y = 0.0


func _update_facing(dt: float) -> void:
	var spd := velocity.length()
	var want := facing
	if has_look_target and (spd < 3.2 or action != Action.NONE):
		var to := look_target - position
		to.y = 0.0
		if to.length() > 0.05:
			want = to.normalized()
	elif spd > 0.35:
		want = velocity / spd
	elif move_intent.length() > 0.2:
		want = Vector3(move_intent.x, 0, move_intent.z).normalized()
	if action == Action.KICK and kick_req != null and not kick_done:
		var bdir := ctx.ball.state.position - position if ctx != null else Vector3.ZERO
		bdir.y = 0.0
		if bdir.length() > 0.1:
			want = bdir.normalized()
	var rate := lerpf(14.0, 6.0, clampf(spd / 9.0, 0.0, 1.0)) * attributes.turn_factor()
	if has_ball():
		rate *= 0.85
	var ang := facing.signed_angle_to(want, Vector3.UP)
	var stp := clampf(ang, -rate * dt, rate * dt)
	facing = facing.rotated(Vector3.UP, stp).normalized()
	rotation.y = atan2(facing.x, facing.z)


func _try_start_buffered_kick() -> void:
	if buffered_kick == null or ctx == null or is_busy() or kick_ignore_time > 0.0:
		return
	if is_holding_ball_in_hands():
		start_throw(buffered_kick)
		buffered_kick = null
		return
	if _header_possible():
		action = Action.HEADER
		action_time = 0.0
		action_duration = 0.62
		kick_req = buffered_kick
		kick_done = false
		buffered_kick = null
		return
	if _ball_in_reach(0.35):
		action = Action.KICK
		action_time = 0.0
		kick_req = buffered_kick
		kick_done = false
		kick_contact_time = 0.08 + 0.07 * kick_req.power
		action_duration = kick_contact_time + 0.28
		buffered_kick = null


## Ball high enough for a header and close enough to reach with a jump.
func _header_possible() -> bool:
	if ctx == null or ctx.ball.held_by != null or role == Role.GOALKEEPER and can_use_hands(ctx.ball.state.position):
		return false
	var b := ctx.ball.state.position
	var v := ctx.ball.state.velocity
	# Where will the ball be in ~0.25 s (time to leave the ground)?
	var lead := b + v * 0.25
	var horiz := Vector2(lead.x - position.x, lead.z - position.z).length()
	return b.y > 1.2 and lead.y > 1.0 and lead.y < HEAD_HEIGHT + 0.75 and horiz < 1.6


func _ball_in_reach(extra: float = 0.0) -> bool:
	if ctx == null:
		return false
	var b := ctx.ball.state.position
	if ctx.ball.held_by != null:
		return false
	var cp := control_point()
	var d := Vector2(b.x - cp.x, b.z - cp.z).length()
	var reach := KICK_REACH_HOLDER if has_ball() else KICK_REACH
	return d <= reach + extra and b.y <= 1.35


func _update_action(dt: float) -> void:
	match action:
		Action.KICK:
			if not kick_done and action_time >= kick_contact_time:
				kick_done = true
				if _ball_in_reach(0.15):
					_execute_kick(kick_req)
			if action_time >= action_duration:
				action = Action.NONE
		Action.THROW:
			if not kick_done and action_time >= kick_contact_time:
				kick_done = true
				if is_holding_ball_in_hands():
					_execute_kick(kick_req)
			if action_time >= action_duration:
				action = Action.NONE
		Action.HEADER:
			# Jump: 0.62 s air time, peak ~0.25-0.55 m depending on heading ability.
			var peak := attributes.jump_peak()
			jump_offset = peak * sin(clampf(action_time / 0.5, 0.0, 1.0) * PI)
			if not kick_done and ctx.ball.held_by == null:
				var hp := head_position()
				if ctx.ball.state.position.distance_to(hp) < 0.45 + BallPhysics.RADIUS:
					kick_done = true
					ctx.events.header.emit(self)
					_execute_kick(kick_req)
			if action_time >= action_duration:
				jump_offset = 0.0
				action = Action.NONE
		Action.SLIDE:
			if not slide_resolved:
				_resolve_slide()
			if action_time >= action_duration:
				action = Action.GETUP
				action_time = 0.0
				action_duration = 0.55
				slide_resolved = true
		Action.TACKLE:
			if not tackle_resolved and action_time >= 0.14:
				tackle_resolved = true
				_resolve_tackle()
			if action_time >= action_duration:
				action = Action.NONE
		Action.DIVE:
			if action_time >= action_duration:
				action = Action.GETUP
				action_time = 0.0
				action_duration = 0.7
		Action.GETUP, Action.STUMBLE:
			if action_time >= action_duration:
				action = Action.NONE


func _execute_kick(req: KickRequest) -> void:
	var res := KickPlanner.plan(self, req, ctx)
	ctx.pass_receiver = req.target_player
	var was_holder := has_ball()
	ctx.ball.kick(res.velocity, res.spin, self)
	ctx.ball.foot_pass = action != Action.HEADER and req.kind in [KickRequest.Kind.GROUND_PASS, KickRequest.Kind.THROUGH_PASS,
		KickRequest.Kind.LOB_PASS, KickRequest.Kind.CROSS, KickRequest.Kind.CLEARANCE, KickRequest.Kind.KNOCK_ON, KickRequest.Kind.THROW]
	kick_ignore_time = 0.9 if action == Action.THROW else (0.35 if action == Action.HEADER else 0.28)
	if was_holder or ctx.possession.holder == self:
		ctx.possession.force_holder(null)
	ctx.possession.last_touch = self
	ctx.events.kicked.emit(self, req.kind, req.power)


func _resolve_tackle() -> void:
	var holder := ctx.possession.holder
	var b := ctx.ball.state.position
	var to_ball := b - position
	to_ball.y = 0.0
	var dist := to_ball.length()
	var in_front := dist < 0.1 or facing.dot(to_ball / maxf(dist, 0.01)) > 0.15
	if dist > 1.7 or not in_front or b.y > 0.9:
		ctx.events.tackle.emit(self, holder, false)
		_maybe_foul_on(holder, 0.35)
		stumble(0.5)
		return
	var chance := 0.75
	if holder != null and holder.team_id != team_id:
		var hd := Vector2(b.x - holder.control_point().x, b.z - holder.control_point().z).length()
		chance = 0.4 + (attributes.tackling - holder.attributes.dribbling) / 200.0 + maxf(0.0, hd - 0.8) * 0.4
		# Tackling from behind the carrier rarely wins the ball cleanly.
		if holder.facing.dot((position - holder.position).normalized()) < -0.3:
			chance -= 0.2
		chance -= (holder.attributes.strength - attributes.strength) / 400.0
		chance -= (holder.attributes.balance - 60) / 400.0
	chance = clampf(chance, 0.12, 0.95)
	if ctx.rng.randf() < chance:
		var poke := facing * 4.5 + facing.cross(Vector3.UP) * ctx.rng.randfn(0.0, 1.5)
		ctx.ball.nudge(poke, BallPhysics.rolling_spin(poke))
		if holder != null and holder != self:
			holder.stumble(0.45)
			ctx.possession.force_holder(null)
		ctx.events.tackle.emit(self, holder, true)
	else:
		ctx.events.tackle.emit(self, holder, false)
		_maybe_foul_on(holder, 0.25)
		stumble(0.6)


## A missed standing tackle that catches the carrier is a foul (more likely and
## more serious from behind).
func _maybe_foul_on(victim: FootballPlayer, base_chance: float) -> void:
	if victim == null or victim.team_id == team_id:
		return
	var d := victim.position - position
	d.y = 0.0
	if d.length() > 1.25:
		return
	var from_behind := victim.facing.dot(-d.normalized()) < -0.3
	var chance := base_chance + (0.35 if from_behind else 0.0) - PlayerAttributes.n(attributes.tackling) * 0.2
	if ctx.rng.randf() < chance:
		var severity := 1 if from_behind and ctx.rng.randf() < 0.5 else 0
		victim.stumble(0.8)
		ctx.events.foul.emit(self, victim, severity)


func _resolve_slide() -> void:
	var foot := position + slide_dir * 0.85
	var b := ctx.ball.state.position
	var ball_d := Vector2(b.x - foot.x, b.z - foot.z).length()
	if ctx.ball.held_by == null and b.y < 0.6 and ball_d < 0.75:
		slide_resolved = true
		var holder := ctx.possession.holder
		var poke := slide_dir * ctx.rng.randf_range(5.0, 9.0) + slide_dir.cross(Vector3.UP) * ctx.rng.randfn(0.0, 2.0)
		ctx.ball.nudge(poke, BallPhysics.rolling_spin(poke))
		ctx.possession.last_touch = self
		if holder != null and holder != self:
			ctx.possession.force_holder(null)
			holder.stumble(0.7)
		ctx.events.slide_tackle.emit(self, true)
		ctx.events.tackle.emit(self, holder, true)
		return
	# Legs before ball: foul on any opponent caught by the slide.
	for q in ctx.opponents_of(self):
		if q.is_grounded_action():
			continue
		var d := Vector2(q.position.x - foot.x, q.position.z - foot.z).length()
		if d < 0.7:
			slide_resolved = true
			var from_behind := q.facing.dot(slide_dir) > 0.5
			var speed := velocity.length()
			var severity := 0
			if from_behind:
				severity = 2 if speed > 8.0 and ctx.rng.randf() < 0.35 else 1
			elif speed > 7.5 and ctx.rng.randf() < 0.4:
				severity = 1
			q.stumble(1.1)
			if ctx.possession.holder == q:
				ctx.possession.force_holder(null)
			ctx.events.slide_tackle.emit(self, false)
			ctx.events.foul.emit(self, q, severity)
			return


func post_ball_update(dt: float) -> void:
	if model != null:
		model.animate(dt, self)
