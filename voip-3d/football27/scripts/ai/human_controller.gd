class_name HumanController
extends PlayerController
## Maps keyboard / gamepad input (camera-relative) to player intents and
## charged kicks. Exposes charge state for the HUD power bar.
##  * Kick buttons near an aerial ball become headers (the player decides when
##    the ball arrives); the lofted-pass button from a wide attacking position
##    becomes a cross.
##  * Without the ball: shoot = standing tackle, lofted pass / slide = slide tackle.
##  * In a match, during dead balls the player is positioned by `fallback` AI
##    unless he is the restart taker, who aims and kicks as normal.

const CHARGE_TIME := 0.95
const KICK_ACTIONS := {
	"pass": KickRequest.Kind.GROUND_PASS,
	"shoot": KickRequest.Kind.SHOT,
	"through_pass": KickRequest.Kind.THROUGH_PASS,
	"lob_pass": KickRequest.Kind.LOB_PASS,
	"finesse_shot": KickRequest.Kind.FINESSE_SHOT,
	"chip_shot": KickRequest.Kind.CHIP_SHOT,
}

var charging_action := ""
var charge := 0.0
var last_kind := -1
## AI used to position the player during dead-ball situations in matches.
var fallback: PlayerController = null


func is_charging() -> bool:
	return charging_action != ""


func charging_kind() -> int:
	return KICK_ACTIONS.get(charging_action, -1)


func update(p: FootballPlayer, ctx: SimContext, dt: float) -> void:
	var rules := ctx.rules
	if rules != null and not rules.is_live() and not rules.is_taker(p):
		charging_action = ""
		charge = 0.0
		if fallback != null:
			fallback.update(p, ctx, dt)
		else:
			p.move_intent = Vector3.ZERO
		return
	var v := Input.get_vector("move_left", "move_right", "move_up", "move_down")
	var b := ctx.camera_basis
	var fwd := -b.z
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length() > 0.01 else Vector3(0, 0, -1)
	var right := b.x
	right.y = 0.0
	right = right.normalized() if right.length() > 0.01 else Vector3(1, 0, 0)
	var dir := right * v.x + fwd * (-v.y)
	p.move_intent = dir.limit_length(1.0)
	p.sprint_intent = Input.is_action_pressed("sprint")
	p.walk_intent = Input.is_action_pressed("walk")
	p.has_look_target = not p.has_ball() and dir.length() < 0.2
	p.look_target = ctx.ball.state.position
	if rules != null and rules.is_taker(p) and rules.phase != MatchRules.Phase.WAIT_RESTART:
		return  # restart not ready yet

	var near_ball := p.has_ball() or p.is_holding_ball_in_hands() or _ball_coming(p, ctx)

	if charging_action == "":
		if Input.is_action_just_pressed("tackle") and not p.has_ball():
			p.start_tackle()
			return
		if Input.is_action_just_pressed("slide_tackle") and not near_ball:
			p.start_slide()
			return
		for action: String in KICK_ACTIONS:
			if Input.is_action_just_pressed(action):
				if action == "shoot" and not near_ball:
					p.start_tackle()
				elif action == "lob_pass" and not near_ball:
					p.start_slide()
				else:
					charging_action = action
					charge = 0.0
				break
	else:
		charge = minf(1.0, charge + dt / CHARGE_TIME)
		if not Input.is_action_pressed(charging_action):
			var kind: int = KICK_ACTIONS[charging_action]
			if kind == KickRequest.Kind.LOB_PASS and is_cross_position(p, ctx):
				kind = KickRequest.Kind.CROSS
			if p.is_holding_ball_in_hands() and p.role == FootballPlayer.Role.OUTFIELD:
				kind = KickRequest.Kind.THROW
			var req := KickRequest.make(kind, maxf(charge, 0.15), dir)
			last_kind = req.kind
			p.request_kick(req)
			charging_action = ""
			charge = 0.0

	if Input.is_action_just_pressed("knock_on") and p.has_ball():
		var kdir := dir if dir.length() > 0.2 else p.facing
		p.request_kick(KickRequest.make(KickRequest.Kind.KNOCK_ON, 0.6 if p.sprint_intent else 0.35, kdir))


## Wide in the attacking third: a lofted ball becomes a cross into the box.
static func is_cross_position(p: FootballPlayer, ctx: SimContext) -> bool:
	var side := ctx.attack_side(p.team_id)
	return absf(p.position.z) > FieldDims.PENALTY_AREA_WIDTH * 0.5 - 2.0 \
		and p.position.x * side > FieldDims.HALF_LENGTH - 30.0


func _ball_coming(p: FootballPlayer, ctx: SimContext) -> bool:
	var to := p.position - ctx.ball.state.position
	to.y = 0.0
	var d := to.length()
	if d < 3.0:
		return true
	var bp := ctx.ball.state.position
	if bp.y > 1.0 and d < 7.0:
		return true  # dropping ball: header / volley chance
	var v := ctx.ball.state.velocity
	v.y = 0.0
	return d < 18.0 and v.length() > 2.0 and v.normalized().dot(to / d) > 0.85
