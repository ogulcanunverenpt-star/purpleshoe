class_name MatchRules
extends RefCounted
## Laws of the Game for a match, as pure simulation logic (no scene or autoload
## references, so unit tests drive it directly):
##   * clock, halves, stoppage time, half-time / full-time, change of ends
##   * kick-offs, goals (incl. own goals), score
##   * ball out of play -> throw-in / corner / goal kick at the correct spot
##   * fouls -> direct free kick or penalty, advantage, yellow / red cards,
##     second caution, denial of an obvious goal-scoring opportunity
##   * offside (judged when a team-mate plays the ball, penalised on involvement;
##     no offside from throw-ins, goal kicks or corners)
##   * kicks from the penalty mark (shoot-out): `begin_shootout` freezes the
##     clock; each `award_shootout_kick` is a penalty at one end and the kick
##     ends as goal / no goal (saved, missed, ball dead) without rebounds
##   * restart positioning: every player gets a legal target; anyone still
##     illegal when the restart is ready is moved (9.15 m, own half, box...)
## Flow: award -> STOPPED (whistle, ball dead) -> SETUP (players move, ball and
## taker placed) -> WAIT_RESTART (taker must play the ball) -> PLAYING.

enum Phase { PRE_MATCH, STOPPED, SETUP, WAIT_RESTART, PLAYING, GOAL, HALF_TIME, FULL_TIME }
enum Restart { NONE, KICK_OFF, THROW_IN, GOAL_KICK, CORNER, FREE_KICK, INDIRECT_FREE_KICK, PENALTY }

const RESTART_NAMES := ["", "KICK-OFF", "THROW-IN", "GOAL KICK", "CORNER", "FREE KICK", "INDIRECT FREE KICK", "PENALTY"]
const HALF_GAME_SECONDS := 2700.0
const STOP_DELAY := 0.9
const SETUP_TIME := 2.0
const KICK_OFF_SETUP_TIME := 1.2
const GOAL_DELAY := 3.6
const FK_DISTANCE := 9.15
const THROW_IN_DISTANCE := 2.0

signal phase_changed(phase: int)
signal restart_awarded(kind: int, team: int, spot: Vector3)
signal ball_in_play(kind: int)
signal goal_scored(team: int, scorer: Node3D, own_goal: bool)
## card: 0 none, 1 yellow, 2 red
signal foul_called(offender: Node3D, victim: Node3D, card: int, restart: int)
signal player_sent_off(player: Node3D)
signal offside_called(player: Node3D)
signal advantage_played(team: int)
## Emitted when the restart is ready; `cut` = players were moved to their
## set-piece positions (presentation hides it with a quick fade).
signal restart_ready(cut: bool)
## Shoot-out kick decided.
signal shootout_kick_taken(team: int, taker: Node3D, scored: bool)
signal half_time
signal full_time
## Knock-out ties level after 90 minutes: two 15-minute halves start.
signal extra_time_started(period: int)

var ctx: SimContext
## Formation per team (index = team id).
var formations: Array[Formation] = [null, null]
var phase: Phase = Phase.PRE_MATCH
var restart: Restart = Restart.NONE
var restart_team := 0
var restart_spot := Vector3.ZERO
var taker: FootballPlayer = null
var score := PackedInt32Array([0, 0])
var half := 1
## Game clock in seconds (0 .. 5400 + stoppage).
var game_time := 0.0
## Game seconds per real second (2700 / real seconds per half).
var time_scale := 1.0
var stoppage := PackedFloat32Array([0.0, 0.0, 0.0, 0.0])
## Knock-out match: a draw after 90 minutes goes to extra time (halves 3 and 4).
var extra_time := false
var went_to_extra_time := false
const PERIOD_END := [2700.0, 5400.0, 6300.0, 7200.0]
var first_kickoff_team := 0
var phase_time := 0.0
var last_restart: Restart = Restart.NONE
## Per-team statistics.
var stats: Array[Dictionary] = []
## Ignore the half-time / full-time whistle (unit tests of single situations).
var clock_enabled := true
## Penalty shoot-out in progress: clock frozen, kicks decided one at a time.
var shootout_active := false
## Goal used for the shoot-out (+1 / -1 end of the pitch).
var shootout_end := 1
## Taker chosen by the caller (shoot-out order); overrides the usual choice.
var forced_taker: FootballPlayer = null
var _shootout_kicked := false

var _offside_team := -1
var _offside_set := {}
var _restart_serial := -1
## Players whose restart position is mandatory (defensive wall).
var _wall: Array[FootballPlayer] = []
var _ifk_kicker: FootballPlayer = null
var _pass_team := -1
var _pass_kicker: FootballPlayer = null
var _shot_team := -1


func _init(context: SimContext, real_seconds_per_half: float = 300.0) -> void:
	ctx = context
	ctx.rules = self
	time_scale = HALF_GAME_SECONDS / maxf(real_seconds_per_half, 1.0)
	for i in 2:
		stats.append({"shots": 0, "on_target": 0, "passes": 0, "passes_completed": 0, "fouls": 0,
			"yellow": 0, "red": 0, "corners": 0, "offsides": 0, "possession_time": 0.0, "goals": 0, "tackles_won": 0})
	var ev := ctx.events
	ev.kicked.connect(_on_kicked)
	ev.possession_changed.connect(_on_possession_changed)
	ev.foul.connect(_on_foul)
	ev.body_deflection.connect(_on_deflection)
	ev.tackle.connect(_on_tackle)
	ev.keeper_save.connect(_on_keeper_save)


# ================================================================== queries
func is_live() -> bool:
	return phase == Phase.PLAYING


## Possession may change only while the ball is in play or a restart is pending.
func possession_active() -> bool:
	return phase == Phase.PLAYING or phase == Phase.WAIT_RESTART


func is_taker(p: FootballPlayer) -> bool:
	return p == taker and (phase == Phase.SETUP or phase == Phase.WAIT_RESTART)


func half_end_time() -> float:
	return period_base(half) + stoppage[half - 1]


## Game clock at the end of period `h` (1, 2 = normal time; 3, 4 = extra time).
func period_base(h: int) -> float:
	return PERIOD_END[clampi(h, 1, 4) - 1]


func clock_text() -> String:
	var base := period_base(half)
	if game_time > base:
		var extra := int((game_time - base) / 60.0) + 1
		return "%d+%d'" % [int(base / 60.0), extra]
	var t := int(game_time)
	return "%02d:%02d" % [t / 60, t % 60]


func minute() -> int:
	return int(game_time / 60.0) + 1


func possession_percent(team: int) -> int:
	var tot: float = stats[0]["possession_time"] + stats[1]["possession_time"]
	if tot <= 0.0:
		return 50
	return int(round(100.0 * stats[team]["possession_time"] / tot))


func own_goal_side(team: int) -> int:
	return -ctx.attack_side(team)


# ================================================================== flow
## Starts the match with a kick-off; players are placed instantly.
func begin(kickoff_team: int = 0) -> void:
	first_kickoff_team = kickoff_team
	half = 1
	game_time = 0.0
	_roll_stoppage()
	award(Restart.KICK_OFF, kickoff_team, Vector3.ZERO)
	_setup_restart()
	_snap_everyone()
	_enter(Phase.WAIT_RESTART)


func start_second_half() -> void:
	if phase != Phase.HALF_TIME:
		return
	half = 2
	game_time = HALF_GAME_SECONDS
	_roll_stoppage()
	# Change of ends.
	ctx.team_attack_sides = PackedInt32Array([-ctx.team_attack_sides[0], -ctx.team_attack_sides[1]])
	for p in ctx.players:
		p.stamina = minf(1.0, p.stamina + 0.35)  # half-time recovery
	award(Restart.KICK_OFF, 1 - first_kickoff_team, Vector3.ZERO)
	_setup_restart()
	_snap_everyone()
	_enter(Phase.WAIT_RESTART)


func update(dt: float) -> void:
	phase_time += dt
	if shootout_active:
		_update_shootout()
		return
	_update_fatigue_caps()
	# The clock runs through dead balls, but not while waiting for a kick-off.
	var kick_off_wait := restart == Restart.KICK_OFF and phase in [Phase.SETUP, Phase.WAIT_RESTART]
	if not kick_off_wait and phase in [Phase.STOPPED, Phase.SETUP, Phase.WAIT_RESTART, Phase.PLAYING, Phase.GOAL]:
		game_time += dt * time_scale
		_track_possession(dt)
	match phase:
		Phase.STOPPED:
			if phase_time >= STOP_DELAY:
				_setup_restart()
		Phase.SETUP:
			var need := KICK_OFF_SETUP_TIME if restart == Restart.KICK_OFF else SETUP_TIME
			if phase_time >= need:
				var cut := _enforce_positions()
				_enter(Phase.WAIT_RESTART)
				restart_ready.emit(cut)
		Phase.WAIT_RESTART:
			_check_restart_taken()
		Phase.PLAYING:
			_check_goal()
			if phase == Phase.PLAYING:
				_check_out_of_play()
		Phase.GOAL:
			if phase_time >= GOAL_DELAY:
				_setup_restart()
	_check_clock()


# ================================================================== shoot-out
## Starts kicks from the penalty mark at the goal on side `end_side`.
func begin_shootout(end_side: int) -> void:
	shootout_active = true
	shootout_end = 1 if end_side >= 0 else -1
	clock_enabled = false
	restart = Restart.NONE
	_release_holds()
	_enter(Phase.STOPPED)


## Penalty by `team` (taken by `kicker`) at the shoot-out goal.
func award_shootout_kick(team: int, kicker: FootballPlayer) -> void:
	var sides := ctx.team_attack_sides
	sides[team] = shootout_end
	sides[1 - team] = -shootout_end
	ctx.team_attack_sides = sides
	forced_taker = kicker
	_shootout_kicked = false
	award(Restart.PENALTY, team, Vector3(shootout_end * (FieldDims.HALF_LENGTH - FieldDims.PENALTY_SPOT_DIST), 0, 0))
	forced_taker = null


func _update_shootout() -> void:
	match phase:
		Phase.STOPPED:
			if restart == Restart.PENALTY and phase_time >= STOP_DELAY:
				_setup_restart()
		Phase.SETUP:
			if phase_time >= SETUP_TIME:
				_enforce_positions()
				_enter(Phase.WAIT_RESTART)
				restart_ready.emit(false)
		Phase.WAIT_RESTART:
			_check_restart_taken()
		Phase.PLAYING:
			_check_shootout_kick()


## Goal if the ball crosses the line inside the goal from this kick (keeper
## touches and the woodwork included); no goal once it is held, out of play,
## dead, or heading away from goal after a save / rebound.
func _check_shootout_kick() -> void:
	var ball := ctx.ball
	var bp := ball.state.position
	var done := false
	var scored := false
	if FieldDims.is_goal(bp, BallPhysics.RADIUS, shootout_end):
		done = true
		scored = true
	elif ball.held_by != null or FieldDims.is_out_of_play(bp, BallPhysics.RADIUS):
		done = true
	elif phase_time > 0.6 and ball.state.velocity.length() < 0.8:
		done = true
	elif phase_time > 0.4 and ball.state.velocity.x * shootout_end < -1.0:
		done = true   # saved / off the woodwork and coming back out
	elif phase_time > 5.0:
		done = true
	if not done:
		return
	var who := taker
	if scored:
		stats[restart_team]["shootout_goals"] = int(stats[restart_team].get("shootout_goals", 0)) + 1
	restart = Restart.NONE
	_enter(Phase.STOPPED)
	shootout_kick_taken.emit(restart_team, who, scored)


func _enter(ph: Phase) -> void:
	phase = ph
	phase_time = 0.0
	if ph != Phase.WAIT_RESTART and ph != Phase.PLAYING:
		ctx.possession.force_holder(null)
	phase_changed.emit(ph)


func _roll_stoppage() -> void:
	stoppage[half - 1] = 60.0 * float(1 + ctx.rng.randi() % 3) if half <= 2 else 60.0 * float(ctx.rng.randi() % 2)


func _check_clock() -> void:
	if not clock_enabled:
		return
	if game_time < half_end_time():
		return
	var penalty_pending := restart == Restart.PENALTY and phase in [Phase.STOPPED, Phase.SETUP, Phase.WAIT_RESTART]
	if penalty_pending or phase in [Phase.HALF_TIME, Phase.FULL_TIME, Phase.PRE_MATCH]:
		return
	# Do not blow while a shot is on its way to goal.
	if phase == Phase.PLAYING and _ball_heading_for_goal():
		return
	_release_holds()
	if half == 1:
		_enter(Phase.HALF_TIME)
		half_time.emit()
	elif half == 2 and extra_time and score[0] == score[1]:
		_start_extra_period(3)
	elif half == 3:
		_start_extra_period(4)
	else:
		_enter(Phase.FULL_TIME)
		full_time.emit()


## Extra time: a short break is skipped (the match flows on), ends change
## between the two halves; the team that did not kick off the second half
## starts the first half of extra time.
func _start_extra_period(h: int) -> void:
	half = h
	went_to_extra_time = true
	game_time = period_base(h - 1)
	_roll_stoppage()
	ctx.team_attack_sides = PackedInt32Array([-ctx.team_attack_sides[0], -ctx.team_attack_sides[1]])
	if h == 3:
		for p in ctx.players:
			p.stamina = minf(p.max_stamina, p.stamina + 0.2)
	award(Restart.KICK_OFF, first_kickoff_team if h == 3 else 1 - first_kickoff_team, Vector3.ZERO)
	_setup_restart()
	_snap_everyone()
	_enter(Phase.WAIT_RESTART)
	extra_time_started.emit(h)


func _ball_heading_for_goal() -> bool:
	var v := ctx.ball.state.velocity
	var p := ctx.ball.state.position
	return absf(v.x) > 8.0 and absf(p.x) > FieldDims.HALF_LENGTH - 30.0 and signf(v.x) == signf(p.x)


# ================================================================== restarts
## Awards a restart; the ball is dead from now on.
func award(kind: Restart, team: int, spot: Vector3) -> void:
	restart = kind
	restart_team = team
	restart_spot = Vector3(spot.x, 0.0, spot.z)
	_clear_offside()
	_pass_team = -1
	_release_holds()
	taker = _choose_taker()
	_assign_targets()
	if kind == Restart.CORNER:
		stats[team]["corners"] += 1
	if phase != Phase.GOAL:
		_enter(Phase.STOPPED)
	restart_awarded.emit(kind, team, restart_spot)


func _choose_taker() -> FootballPlayer:
	if forced_taker != null and not forced_taker.sent_off and forced_taker.team_id == restart_team:
		return forced_taker
	var team_players := _team(restart_team)
	if team_players.is_empty():
		return null
	# Designated takers (squad settings) when they are on the pitch.
	var role := ""
	match restart:
		Restart.PENALTY: role = "penalty"
		Restart.CORNER: role = "corner"
		Restart.FREE_KICK:
			if (restart_spot - FieldDims.goal_centre(ctx.attack_side(restart_team))).length() < 35.0:
				role = "free_kick"
	if role != "":
		for p in team_players:
			if role in p.set_piece_roles and not p.sent_off and p.role == FootballPlayer.Role.OUTFIELD:
				return p
	match restart:
		Restart.GOAL_KICK:
			for p in team_players:
				if p.role == FootballPlayer.Role.GOALKEEPER:
					return p
		Restart.PENALTY:
			var best: FootballPlayer = null
			for p in team_players:
				if p.role == FootballPlayer.Role.OUTFIELD and (best == null or p.attributes.finishing > best.attributes.finishing):
					best = p
			if best != null:
				return best
		Restart.KICK_OFF:
			var best_k: FootballPlayer = null
			var best_d := INF
			for p in team_players:
				if p.role != FootballPlayer.Role.OUTFIELD:
					continue
				var slot_x := _slot_depth(p)
				var d := -slot_x + absf(_slot_width(p)) * 0.3
				if d < best_d:
					best_d = d
					best_k = p
			if best_k != null:
				return best_k
	var nearest: FootballPlayer = null
	var nd := INF
	for p in team_players:
		if p.role == FootballPlayer.Role.GOALKEEPER:
			continue
		var d2 := (p.position - restart_spot).length()
		if d2 < nd:
			nd = d2
			nearest = p
	return nearest


func _team(t: int) -> Array[FootballPlayer]:
	var out: Array[FootballPlayer] = []
	for p in ctx.players:
		if p.team_id == t:
			out.append(p)
	return out


func _slot_depth(p: FootballPlayer) -> float:
	var f := formations[p.team_id]
	if f == null or p.formation_slot < 0 or p.formation_slot >= f.slots.size():
		return 0.5
	return f.slots[p.formation_slot].x


func _slot_width(p: FootballPlayer) -> float:
	var f := formations[p.team_id]
	if f == null or p.formation_slot < 0 or p.formation_slot >= f.slots.size():
		return 0.0
	return f.slots[p.formation_slot].y


## Ball placed, taker placed behind it; everyone else keeps walking to targets.
func _setup_restart() -> void:
	var ball := ctx.ball
	if taker == null or taker.sent_off:
		taker = _choose_taker()
	_enter(Phase.SETUP)
	var spot := restart_spot
	if restart == Restart.THROW_IN:
		ball.place(spot + Vector3(0, 1.05, 0))
	else:
		ball.place(spot)
	if taker != null:
		var face := _restart_facing()
		var stand := spot - face * 0.6
		if restart == Restart.THROW_IN:
			stand = spot + Vector3(0, 0, signf(spot.z) * 0.35)
		_snap(taker, stand, face)
		taker.hold_position = true
		taker.has_set_piece_target = true
		taker.set_piece_target = stand
		if restart == Restart.THROW_IN:
			ball.held_by = taker
			ball.state.position = taker.get_hold_point()
	if restart == Restart.PENALTY:
		var gk := ctx.goalkeeper_defending(ctx.attack_side(restart_team))
		if gk != null:
			_snap(gk, gk.set_piece_target, Vector3(-ctx.attack_side(restart_team), 0, 0))
	_restart_serial = ball.kick_serial


func _restart_facing() -> Vector3:
	var side := ctx.attack_side(restart_team)
	match restart:
		Restart.THROW_IN:
			return Vector3(side * 0.35, 0, -signf(restart_spot.z)).normalized()
		Restart.CORNER:
			return (FieldDims.goal_centre(side) + Vector3(-side * 8.0, 0, 0) - restart_spot).normalized()
		Restart.PENALTY, Restart.FREE_KICK, Restart.INDIRECT_FREE_KICK:
			var to_goal := FieldDims.goal_centre(side) - restart_spot
			to_goal.y = 0.0
			return to_goal.normalized() if to_goal.length() > 0.1 else Vector3(side, 0, 0)
		_:
			return Vector3(side, 0, 0)


func _check_restart_taken() -> void:
	var ball := ctx.ball
	if ball.kick_serial == _restart_serial:
		# Keep a placed ball still until it is played.
		if ball.held_by == null and restart != Restart.THROW_IN:
			var d := Vector2(ball.state.position.x - restart_spot.x, ball.state.position.z - restart_spot.z).length()
			if d > 0.6:
				ball.place(restart_spot)
				_restart_serial = ball.kick_serial
		return
	_begin_play()


func _begin_play() -> void:
	last_restart = restart
	_ifk_kicker = taker if restart == Restart.INDIRECT_FREE_KICK else null
	_release_holds()
	_enter(Phase.PLAYING)
	ball_in_play.emit(last_restart)


func _release_holds() -> void:
	for p in ctx.players:
		p.hold_position = false
		p.has_set_piece_target = false


func _snap(p: FootballPlayer, pos: Vector3, face: Vector3) -> void:
	p.position = Vector3(pos.x, 0, pos.z)
	p.velocity = Vector3.ZERO
	if face.length() > 0.01:
		p.facing = Vector3(face.x, 0, face.z).normalized()
		p.rotation.y = atan2(p.facing.x, p.facing.z)
	p.action = FootballPlayer.Action.NONE
	p.buffered_kick = null
	p.jump_offset = 0.0
	if p.is_inside_tree():
		p.reset_physics_interpolation()


func _snap_everyone() -> void:
	for p in ctx.players:
		if p == taker:
			continue
		var face := (ctx.ball.state.position - p.set_piece_target)
		face.y = 0.0
		_snap(p, p.set_piece_target, face)


## Moves any player still standing illegally to the nearest legal spot. For
## set pieces with a fixed shape (kick-off, corner, penalty, free kick with a
## wall) players who have not reached their position are placed there.
## Returns true if anybody was moved more than a metre.
func _enforce_positions() -> bool:
	var shape := restart in [Restart.KICK_OFF, Restart.CORNER, Restart.PENALTY] or (restart == Restart.FREE_KICK and not _wall.is_empty())
	var cut := false
	for p in ctx.players:
		if p == taker:
			continue
		if _wall.has(p) or (shape and p.has_set_piece_target and (p.position - p.set_piece_target).length() > 1.0):
			cut = cut or (p.position - p.set_piece_target).length() > 1.0
			_snap(p, p.set_piece_target, ctx.ball.state.position - p.set_piece_target)
			continue
		var legal := legalize(p, p.position)
		if (legal - p.position).length() > 0.05:
			cut = cut or (legal - p.position).length() > 1.0
			_snap(p, legal, ctx.ball.state.position - legal)
	return cut


## Nearest position to `pos` where `p` may stand for the current restart.
func legalize(p: FootballPlayer, pos: Vector3) -> Vector3:
	var out := Vector3(pos.x, 0.0, pos.z)
	if p == taker:
		return out
	var opp := p.team_id != restart_team
	var side_att := ctx.attack_side(restart_team)
	match restart:
		Restart.KICK_OFF:
			var own_side := own_goal_side(p.team_id)
			if out.x * own_side < 0.4:
				out.x = own_side * 0.4
			if opp:
				out = _push_out(out, Vector3.ZERO, FieldDims.CENTRE_CIRCLE_RADIUS + 0.3)
				if out.x * own_side < 0.4:
					out.x = own_side * 0.4
		Restart.FREE_KICK, Restart.INDIRECT_FREE_KICK, Restart.CORNER:
			if opp:
				out = _push_out(out, restart_spot, FK_DISTANCE + 0.2)
		Restart.THROW_IN:
			if opp:
				out = _push_out(out, restart_spot, THROW_IN_DISTANCE + 0.2)
		Restart.GOAL_KICK:
			if opp:
				var gs := own_goal_side(restart_team)
				if FieldDims.is_inside_penalty_area(out, gs):
					out.x = gs * (FieldDims.HALF_LENGTH - FieldDims.PENALTY_AREA_DEPTH - 0.6)
		Restart.PENALTY:
			var keeper := ctx.goalkeeper_defending(side_att)
			if p == keeper:
				out = Vector3(side_att * (FieldDims.HALF_LENGTH - 0.15), 0, clampf(out.z, -1.0, 1.0))
			else:
				var line := FieldDims.HALF_LENGTH - FieldDims.PENALTY_AREA_DEPTH - 0.6
				if out.x * side_att > line:
					out.x = side_att * line
				out = _push_out(out, restart_spot, FK_DISTANCE + 0.3)
				if out.x * side_att > line:
					out.x = side_att * line
	return FieldDims.clamp_to_pitch(out, 0.4) if restart != Restart.THROW_IN or opp else out


static func _push_out(pos: Vector3, centre: Vector3, r: float) -> Vector3:
	var d := pos - centre
	d.y = 0.0
	var l := d.length()
	if l >= r:
		return pos
	if l < 0.01:
		d = Vector3(-signf(centre.x) if centre.x != 0.0 else 1.0, 0, 0)
		l = 1.0
	return centre + d / l * r


## Gives every player a legal target for the restart.
func _assign_targets() -> void:
	var side_att := ctx.attack_side(restart_team)
	var wall: Array[FootballPlayer] = []
	if restart == Restart.FREE_KICK:
		wall = _wall_players()
	_wall = wall
	var corner_roles := {}
	if restart == Restart.CORNER:
		corner_roles = _corner_positions()
	var gk_def := ctx.goalkeeper_defending(side_att)
	for p in ctx.players:
		var base := _formation_target(p)
		if corner_roles.has(p):
			base = corner_roles[p]
		var wi := wall.find(p)
		if wi >= 0:
			base = _wall_position(wi, wall.size())
		if restart == Restart.PENALTY and p == gk_def:
			base = Vector3(side_att * (FieldDims.HALF_LENGTH - 0.15), 0, 0)
		elif p.role == FootballPlayer.Role.GOALKEEPER and p != taker and restart != Restart.PENALTY:
			# Keepers stay in their goal.
			var gs := own_goal_side(p.team_id)
			var toward := restart_spot - FieldDims.goal_centre(gs)
			toward.y = 0.0
			base = FieldDims.goal_centre(gs) + toward.normalized() * clampf(toward.length() * 0.08, 0.8, 4.0) if toward.length() > 0.1 else FieldDims.goal_centre(gs) - Vector3(gs, 0, 0)
		if shootout_active and p != taker and p != gk_def:
			base = _shootout_wait_spot(p)
		if p == taker:
			base = restart_spot - _restart_facing() * 0.6
		p.set_piece_target = legalize(p, base) if not shootout_active else base
		p.has_set_piece_target = true


## Shoot-out: teams wait in two rows in the centre circle; the kicking
## team's goalkeeper waits by the edge of the penalty area.
func _shootout_wait_spot(p: FootballPlayer) -> Vector3:
	if p.role == FootballPlayer.Role.GOALKEEPER:
		return Vector3(shootout_end * (FieldDims.HALF_LENGTH - FieldDims.PENALTY_AREA_DEPTH - 1.0), 0, FieldDims.PENALTY_AREA_WIDTH * 0.5 - 1.0)
	var mates: Array = []
	for q in _team(p.team_id):
		if q.role != FootballPlayer.Role.GOALKEEPER:
			mates.append(q)
	var i := mates.find(p)
	var n := maxi(mates.size(), 1)
	var row_x := 1.2 if p.team_id == 0 else -1.2
	return Vector3(row_x * shootout_end, 0, (i - (n - 1) * 0.5) * 1.15)


func _formation_target(p: FootballPlayer) -> Vector3:
	var f := formations[p.team_id]
	var side := ctx.attack_side(p.team_id)
	if f == null or p.formation_slot < 0:
		return p.position
	var ball_ref := restart_spot
	var in_poss := p.team_id == restart_team
	if restart == Restart.KICK_OFF:
		ball_ref = Vector3(-side * 12.0, 0, 0)  # compact, in own half
		in_poss = false
	var t := f.world_position(p.formation_slot, side, ball_ref, in_poss)
	if restart == Restart.KICK_OFF and p.team_id == restart_team and p != taker and f.slots[p.formation_slot].x > 0.55:
		# Kicking team's forwards wait on the halfway line.
		t.x = -side * 1.0
	return t


func _wall_players() -> Array[FootballPlayer]:
	var out: Array[FootballPlayer] = []
	var side_att := ctx.attack_side(restart_team)
	var goal := FieldDims.goal_centre(side_att)
	var dist := (goal - restart_spot).length()
	if dist > 32.0:
		return out
	var n := 4 if dist < 24.0 and absf(restart_spot.z) < 14.0 else 3
	if dist > 28.0:
		n = 2
	var defenders: Array[FootballPlayer] = []
	for p in ctx.players:
		if p.team_id != restart_team and p.role == FootballPlayer.Role.OUTFIELD:
			defenders.append(p)
	var spot := restart_spot
	defenders.sort_custom(func(a: FootballPlayer, b: FootballPlayer) -> bool:
		return (a.position - spot).length() < (b.position - spot).length())
	for i in mini(n, defenders.size()):
		out.append(defenders[i])
	return out


func _wall_position(i: int, n: int) -> Vector3:
	var goal := FieldDims.goal_centre(ctx.attack_side(restart_team))
	var dir := goal - restart_spot
	dir.y = 0.0
	dir = dir.normalized()
	var lateral := dir.cross(Vector3.UP)
	# Wall lines up on the near-post side of the ball-goal line.
	var near_post := signf(restart_spot.z) if absf(restart_spot.z) > 1.0 else 1.0
	var centre := restart_spot + dir * (FK_DISTANCE + 0.25)
	var offset := (float(i) - (n - 1) * 0.5) * 0.7 + 0.35 * near_post * signf(lateral.z)
	return centre + lateral * offset


## Corner: attackers to the box, defenders zonal.
func _corner_positions() -> Dictionary:
	var out := {}
	var side := ctx.attack_side(restart_team)
	var cz := signf(restart_spot.z)
	var hl := FieldDims.HALF_LENGTH
	var att_spots := [Vector3(side * (hl - 5.0), 0, cz * 2.5), Vector3(side * (hl - 7.0), 0, -cz * 2.5),
		Vector3(side * (hl - 11.0), 0, 0.0), Vector3(side * (hl - 9.0), 0, -cz * 6.5), Vector3(side * (hl - 18.0), 0, cz * 3.0)]
	var def_spots := [Vector3(side * (hl - 1.0), 0, cz * 3.2), Vector3(side * (hl - 5.0), 0, cz * 1.5),
		Vector3(side * (hl - 5.0), 0, -cz * 2.5), Vector3(side * (hl - 9.0), 0, cz * 3.5),
		Vector3(side * (hl - 9.5), 0, -cz * 3.5), Vector3(side * (hl - 12.5), 0, 0.0), Vector3(side * (hl - 18.5), 0, -cz * 2.0)]
	var attackers: Array[FootballPlayer] = []
	var defenders: Array[FootballPlayer] = []
	for p in ctx.players:
		if p.role != FootballPlayer.Role.OUTFIELD or p == taker:
			continue
		if p.team_id == restart_team:
			if _slot_depth(p) > 0.3:
				attackers.append(p)
		else:
			defenders.append(p)
	attackers.sort_custom(func(a: FootballPlayer, b: FootballPlayer) -> bool: return a.attributes.heading > b.attributes.heading)
	defenders.sort_custom(func(a: FootballPlayer, b: FootballPlayer) -> bool: return _slot_depth(a) < _slot_depth(b))
	for i in mini(attackers.size(), att_spots.size()):
		out[attackers[i]] = att_spots[i]
	for i in mini(defenders.size(), def_spots.size()):
		out[defenders[i]] = def_spots[i]
	return out


# ================================================================== detection
func _check_goal() -> void:
	var bp := ctx.ball.state.position
	for side in [1, -1]:
		if FieldDims.is_goal(bp, BallPhysics.RADIUS, side):
			var team := 0 if ctx.attack_side(0) == side else 1
			var scorer := ctx.possession.last_touch
			if _ifk_kicker != null and scorer == _ifk_kicker:
				# Indirect free kick straight into goal: goal kick (or corner for an own goal).
				award(Restart.GOAL_KICK, 1 - team, Vector3(side * (FieldDims.HALF_LENGTH - 5.2), 0, signf(bp.z) * 4.0))
				return
			var own_goal := scorer != null and scorer.team_id != team
			score[team] += 1
			stats[team]["goals"] += 1
			if _shot_team == team:
				stats[team]["on_target"] += 1
			_shot_team = -1
			_release_holds()
			restart = Restart.KICK_OFF
			restart_team = 1 - team
			restart_spot = Vector3.ZERO
			_enter(Phase.GOAL)
			_clear_offside()
			taker = _choose_taker()
			_assign_targets()
			goal_scored.emit(team, scorer, own_goal)
			return


func _check_out_of_play() -> void:
	var ball := ctx.ball
	if ball.held_by != null:
		return
	var bp := ball.state.position
	if not FieldDims.is_out_of_play(bp, BallPhysics.RADIUS):
		return
	var last := ctx.possession.last_touch
	var last_team := last.team_id if last != null else restart_team
	_shot_team = -1
	if absf(bp.x) > FieldDims.HALF_LENGTH + BallPhysics.RADIUS:
		var g := int(signf(bp.x))
		var defending := 0 if own_goal_side(0) == g else 1
		var zs := signf(bp.z) if absf(bp.z) > 0.01 else 1.0
		if last_team == defending:
			award(Restart.CORNER, 1 - defending, Vector3(g * (FieldDims.HALF_LENGTH - 0.4), 0, zs * (FieldDims.HALF_WIDTH - 0.4)))
		else:
			award(Restart.GOAL_KICK, defending, Vector3(g * (FieldDims.HALF_LENGTH - 5.2), 0, zs * 4.0))
	else:
		var zs2 := signf(bp.z)
		var x := clampf(bp.x, -FieldDims.HALF_LENGTH + 1.0, FieldDims.HALF_LENGTH - 1.0)
		award(Restart.THROW_IN, 1 - last_team, Vector3(x, 0, zs2 * FieldDims.HALF_WIDTH))


# ================================================================== offside
func is_offside_position(p: FootballPlayer, ball_pos: Vector3) -> bool:
	var side := ctx.attack_side(p.team_id)
	var x := p.position.x * side
	if x <= 0.0:
		return false   # own half / halfway line
	if x <= ball_pos.x * side + 0.05:
		return false   # level with or behind the ball
	var xs: Array[float] = []
	for q in ctx.players:
		if q.team_id != p.team_id:
			xs.append(q.position.x * side)
	xs.sort()
	var second_last := FieldDims.HALF_LENGTH
	if xs.size() >= 2:
		second_last = xs[xs.size() - 2]
	elif xs.size() == 1:
		second_last = minf(xs[0], FieldDims.HALF_LENGTH)
	return x > second_last + 0.05


func _snapshot_offside(kicker: FootballPlayer) -> void:
	_offside_set.clear()
	_offside_team = kicker.team_id
	var bp := ctx.ball.state.position
	for q in ctx.players:
		if q.team_id == kicker.team_id and q != kicker and is_offside_position(q, bp):
			_offside_set[q] = true


func _clear_offside() -> void:
	_offside_set.clear()
	_offside_team = -1


func _call_offside(p: FootballPlayer) -> void:
	stats[p.team_id]["offsides"] += 1
	var spot := FieldDims.clamp_to_pitch(p.position, 0.5)
	offside_called.emit(p)
	award(Restart.INDIRECT_FREE_KICK, 1 - p.team_id, spot)


# ================================================================== events
func _on_kicked(player: Node3D, kind: int, _power: float) -> void:
	var p := player as FootballPlayer
	if p == null:
		return
	if shootout_active:
		if phase == Phase.WAIT_RESTART and p == taker:
			_begin_play()
		return
	var exempt := false
	if phase == Phase.WAIT_RESTART:
		exempt = restart in [Restart.THROW_IN, Restart.GOAL_KICK, Restart.CORNER]
		_begin_play()
	elif phase != Phase.PLAYING:
		return
	if _offside_team == p.team_id and _offside_set.has(p):
		_call_offside(p)
		return
	if _ifk_kicker != null and p != _ifk_kicker:
		_ifk_kicker = null
	var st: Dictionary = stats[p.team_id]
	if KickRequest.is_shot_kind(kind):
		st["shots"] += 1
		_shot_team = p.team_id
		_pass_team = -1
	elif kind in [KickRequest.Kind.GROUND_PASS, KickRequest.Kind.THROUGH_PASS, KickRequest.Kind.LOB_PASS, KickRequest.Kind.CROSS, KickRequest.Kind.THROW]:
		st["passes"] += 1
		_pass_team = p.team_id
		_pass_kicker = p
	if exempt:
		_clear_offside()
	else:
		_snapshot_offside(p)


func _on_possession_changed(new_holder: Node3D, _old: Node3D) -> void:
	if shootout_active:
		return
	var p := new_holder as FootballPlayer
	if p == null or phase != Phase.PLAYING:
		return
	if _pass_team >= 0:
		if p.team_id == _pass_team and p != _pass_kicker:
			stats[_pass_team]["passes_completed"] += 1
		_pass_team = -1
	if _ifk_kicker != null and p != _ifk_kicker:
		_ifk_kicker = null
	if p.team_id != _shot_team:
		_shot_team = -1
	if _offside_team < 0:
		return
	if p.team_id != _offside_team:
		_clear_offside()
	elif _offside_set.has(p):
		_call_offside(p)


func _on_deflection(player: Node3D) -> void:
	if shootout_active:
		return
	var p := player as FootballPlayer
	if p == null or phase != Phase.PLAYING:
		return
	if _ifk_kicker != null and p != _ifk_kicker:
		_ifk_kicker = null
	if _offside_team == p.team_id and _offside_set.has(p):
		_call_offside(p)


func _on_tackle(tackler: Node3D, _victim: Node3D, success: bool) -> void:
	if shootout_active:
		return
	var t := tackler as FootballPlayer
	if t == null or not success or phase != Phase.PLAYING:
		return
	stats[t.team_id]["tackles_won"] += 1
	if _offside_team >= 0 and t.team_id != _offside_team:
		_clear_offside()


func _on_keeper_save(keeper: Node3D, _caught: bool) -> void:
	if shootout_active:
		return
	var k := keeper as FootballPlayer
	if k == null or phase != Phase.PLAYING:
		return
	if _shot_team >= 0 and _shot_team != k.team_id:
		stats[_shot_team]["on_target"] += 1
	_shot_team = -1


func _on_foul(offender: Node3D, victim: Node3D, severity: int) -> void:
	if shootout_active:
		return
	var o := offender as FootballPlayer
	var v := victim as FootballPlayer
	if o == null or v == null or phase != Phase.PLAYING or o.team_id == v.team_id:
		return
	stats[o.team_id]["fouls"] += 1
	var spot := FieldDims.clamp_to_pitch(v.position, 0.3)
	var offender_goal := own_goal_side(o.team_id)
	var in_box := FieldDims.is_inside_penalty_area(spot, offender_goal)
	var card := 0
	if severity >= 2:
		card = 2
	elif severity == 1:
		card = 1
	if _denies_goal_chance(o, v, spot):
		# DOGSO: red, downgraded to a caution in the box when the ball was played for.
		card = maxi(card, 1 if in_box and severity < 2 else 2)
	var restart_kind := Restart.PENALTY if in_box else Restart.FREE_KICK
	# Advantage: the fouled team keeps the ball in the opponents' half.
	var holder := ctx.possession.holder
	var adv := not in_box and holder != null and holder.team_id == v.team_id and holder != v \
		and spot.x * ctx.attack_side(v.team_id) > 0.0
	if card > 0:
		_give_card(o, card)
	foul_called.emit(o, v, card, Restart.NONE if adv else restart_kind)
	if adv:
		advantage_played.emit(v.team_id)
		return
	if restart_kind == Restart.PENALTY:
		award(Restart.PENALTY, v.team_id, Vector3(offender_goal * (FieldDims.HALF_LENGTH - FieldDims.PENALTY_SPOT_DIST), 0, 0))
	else:
		award(Restart.FREE_KICK, v.team_id, spot)


func _denies_goal_chance(o: FootballPlayer, v: FootballPlayer, spot: Vector3) -> bool:
	var side := ctx.attack_side(v.team_id)
	var goal := FieldDims.goal_centre(side)
	if (goal - spot).length() > 25.0:
		return false
	var b := ctx.ball.state.position
	if Vector2(b.x - v.position.x, b.z - v.position.z).length() > 3.0:
		return false
	var covering := 0
	for q in ctx.players:
		if q.team_id == o.team_id and q != o and q.position.x * side > v.position.x * side:
			covering += 1
	return covering <= 1


func _give_card(p: FootballPlayer, card: int) -> void:
	if card == 1:
		p.yellow_cards += 1
		stats[p.team_id]["yellow"] += 1
		if p.yellow_cards >= 2:
			card = 2
	if card == 2:
		stats[p.team_id]["red"] += 1
		send_off(p)


func send_off(p: FootballPlayer) -> void:
	if p.sent_off:
		return
	p.sent_off = true
	ctx.remove_player(p)
	if taker == p:
		taker = null
	player_sent_off.emit(p)


func _track_possession(dt: float) -> void:
	var t := ctx.possession.team_in_possession()
	if t < 0 and ctx.possession.last_touch != null:
		t = ctx.possession.last_touch.team_id
	if t >= 0:
		stats[t]["possession_time"] += dt


## Long-term fatigue: the stamina ceiling falls with minutes played (about
## 18-34 % over 90 minutes, less for players with high stamina), so late in a
## match legs are heavy and a substitute is genuinely fresher.
func _update_fatigue_caps() -> void:
	for p in ctx.players:
		var played := clampf((game_time - p.on_since) / (HALF_GAME_SECONDS * 2.0), 0.0, 1.35)
		p.max_stamina = 1.0 - played * lerpf(0.34, 0.18, PlayerAttributes.n(p.attributes.stamina))
