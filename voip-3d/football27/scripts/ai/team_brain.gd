class_name TeamBrain
extends RefCounted
## Team-level football intelligence shared by a side's OutfieldAI / KeeperAI.
##
##  * Shape: the formation's defending and attacking shapes, blended over a few
##    seconds after every change of possession (transitions), placed around a
##    managed defensive line with a block length from the tactics; the block
##    slides toward the ball and stays compact when defending.
##  * Defensive line: steps up / drops with the ball, tracks the deepest
##    attacker (offside-trap margin from the pressing setting), moves at a
##    realistic speed rather than teleporting.
##  * Pressing: one player engages the carrier only inside the press zone (or on
##    a trigger: back to goal, heavy touch, touchline, our final third); outside
##    it he contains. A cover player sits behind; a high press adds lane blockers.
##  * Marking: zonal with man-orientation — each dangerous opponent in our half is
##    picked up by the nearest free shape player (goal-side, tighter near the ball).
##  * Space: a coarse pitch-control grid (who reaches each cell first) used by
##    support players to find open space.
##  * Runs: in-behind, overlapping, underlapping and counter-attack runs assigned
##    to a limited number of players so not everyone runs at once.
##  * Tactics adjust to the score and the time left (TeamTactics.live()).
## Re-evaluated at 2–10 Hz (staggered per team) to stay cheap with 22 players.

const THINK_INTERVAL := 0.1
const HEAD_REACH := 2.35
const GRID_COLS := 21
const GRID_ROWS := 14

var ctx: SimContext
var team_id := 0
var formation: Formation
var tactics: TeamTactics = TeamTactics.new()
var live_tactics: TeamTactics = TeamTactics.new()
var profile: AIProfile = AIProfile.for_level(2)

## Earliest own player to a loose ball, and how long it takes him.
var chaser: FootballPlayer = null
var chaser_time := INF
var opponent_best_time := INF
var presser: FootballPlayer = null
var press_engage := false          # engage (tackle) vs contain
var press_reason := ""
var cover: FootballPlayer = null
var lane_blocks := {}              # own player -> opponent whose passing lane he cuts
var marks := {}                    # own player -> opponent to mark
var runs := {}                     # own player -> {kind, target, until}
## 0 = defending shape, 1 = attacking shape (moves gradually).
var shape_blend := 0.0
## Defensive line, metres along the team's attack direction (−52.5 own goal line).
var line_x := -20.0
var block_len := 32.0
## Pitch control: probability that this team reaches each cell first.
var control := PackedFloat32Array()
## Debug: last passing options evaluated by our ball carrier [[mate, utility, kind]].
var debug_pass_options: Array = []

var _think := 0.0
var _slow_think := 0.0
var _run_think := 0.0
var _tactic_think := 0.0
var _possession_since := 0.0
var _had_possession := false
var _noise := {}                   # slot -> positional error (discipline)
var _ctrl_row := 0
var _ctrl_acc := 0.0
var _ctrl_mine: Array = []
var _ctrl_theirs: Array = []
var _cache_time := -1.0
var _c_back := 0.0
var _c_front := 1.0
var _c_offside := 0.0
var _c_poss := false


func _init(context: SimContext, team: int, f: Formation) -> void:
	ctx = context
	team_id = team
	formation = f
	control.resize(GRID_COLS * GRID_ROWS)
	control.fill(0.5)
	# Stagger the two teams' expensive updates.
	_slow_think = 0.12 * team
	_run_think = 0.25 * team


func configure(t: TeamTactics, prof: AIProfile) -> void:
	if t != null:
		tactics = t
		live_tactics = t.copy()
	if prof != null:
		profile = prof
	_noise.clear()


func side() -> int:
	return ctx.attack_side(team_id)


func own_goal() -> Vector3:
	return FieldDims.goal_centre(-side())


## Position along the team's attack direction (−52.5 own goal line, +52.5 theirs).
func ax(pos: Vector3) -> float:
	return pos.x * side()


func in_possession() -> bool:
	var holder := ctx.possession.holder
	if holder != null:
		return holder.team_id == team_id
	if ctx.ball.held_by != null:
		return (ctx.ball.held_by as FootballPlayer).team_id == team_id
	var lt := ctx.possession.last_touch
	return lt != null and lt.team_id == team_id and ctx.ball.state.velocity.length() > 3.0


func ball_aerial() -> bool:
	return ctx.ball.held_by == null and ctx.ball.state.position.y > 1.2


## Seconds since this team won the ball (INF when not in possession).
func possession_age() -> float:
	return ctx.time - _possession_since if _had_possession else INF


func update(dt: float) -> void:
	var poss := in_possession()
	if poss and not _had_possession:
		_possession_since = ctx.time
		runs.clear()
	elif not poss and _had_possession:
		runs.clear()
	_had_possession = poss
	# Transition between the defending and attacking shapes.
	if poss:
		shape_blend = minf(1.0, shape_blend + dt / live_tactics.attack_transition_time())
	else:
		shape_blend = maxf(0.0, shape_blend - dt / 1.3)
	var pt := SimContext.profile
	var t := Time.get_ticks_usec() if pt else 0
	_update_line(dt, poss)
	if pt: t = SimContext._pt("b.line", t)
	_think -= dt
	if _think <= 0.0:
		_think = THINK_INTERVAL
		_pick_chaser()
		if pt: t = SimContext._pt("b.chaser", t)
		_pick_pressers()
		if pt: t = SimContext._pt("b.pressers", t)
		_assign_marks()
		if pt: t = SimContext._pt("b.marks", t)
	# Pitch control: a full refresh every ~0.4 s, a row at a time so the cost
	# is spread evenly over the ticks.
	_ctrl_acc += dt * GRID_ROWS / 0.4
	while _ctrl_acc >= 1.0:
		_ctrl_acc -= 1.0
		_update_control_row()
	if pt: t = SimContext._pt("b.control", t)
	_run_think -= dt
	if _run_think <= 0.0:
		_run_think = 0.5
		_update_runs(poss)
	if pt: t = SimContext._pt("b.runs", t)
	_tactic_think -= dt
	if _tactic_think <= 0.0:
		_tactic_think = 5.0
		_update_live_tactics()


func _outfield() -> Array[FootballPlayer]:
	var out: Array[FootballPlayer] = []
	for p in ctx.players:
		if p.team_id == team_id and p.role == FootballPlayer.Role.OUTFIELD:
			out.append(p)
	return out


func _update_live_tactics() -> void:
	var rules := ctx.rules
	if rules == null:
		live_tactics = tactics.copy()
		return
	var diff: int = rules.score[team_id] - rules.score[1 - team_id]
	var left := clampf(1.0 - rules.game_time / (MatchRules.HALF_GAME_SECONDS * 2.0), 0.0, 1.0)
	live_tactics = tactics.live(diff, left)


# ------------------------------------------------------------------ line & block
func _update_line(dt: float, poss: bool) -> void:
	var b := ctx.ball.ground_position()
	var ball_ax := ax(b)
	var t := live_tactics
	var target := 0.0
	if poss:
		target = clampf(ball_ax - 24.0, -40.0, t.attacking_line_max())
	else:
		target = minf(t.defending_line_max(), ball_ax - t.line_drop())
		# Track the deepest attacker; a pressing team holds a little higher
		# (offside trap) — reading it well is a matter of discipline.
		var deepest := INF
		for q in ctx.players:
			if q.team_id != team_id and q.role == FootballPlayer.Role.OUTFIELD:
				deepest = minf(deepest, ax(q.position))
		if deepest < INF:
			var trap: float = [0.0, 1.5, 3.0][t.pressing] * profile.discipline
			target = minf(target, deepest + trap)
		target = maxf(target, -FieldDims.HALF_LENGTH + 7.0)
	# The line moves like a line of players, not instantly.
	line_x = move_toward(line_x, target, 6.5 * dt)
	block_len = lerpf(t.block_length(false), t.block_length(true), shape_blend)


# ------------------------------------------------------------------ pitch control
func _update_control() -> void:
	for r in GRID_ROWS:
		_update_control_row()


func _update_control_row() -> void:
	if _ctrl_row == 0:
		# Snapshot of the players for this refresh.
		_ctrl_mine.clear()
		_ctrl_theirs.clear()
		for p in ctx.players:
			var e := PackedFloat32Array([p.position.x, p.position.z, 1.0 / maxf(p.attributes.sprint_speed() * 0.9, 1.0), p.attributes.reaction_time()])
			if p.team_id == team_id:
				_ctrl_mine.append(e)
			else:
				_ctrl_theirs.append(e)
	var r := _ctrl_row
	_ctrl_row = (_ctrl_row + 1) % GRID_ROWS
	var cw := FieldDims.LENGTH / GRID_COLS
	var z := -FieldDims.HALF_WIDTH + (r + 0.5) * FieldDims.WIDTH / GRID_ROWS
	for c in GRID_COLS:
		var x := -FieldDims.HALF_LENGTH + (c + 0.5) * cw
		var tm := INF
		for e: PackedFloat32Array in _ctrl_mine:
			var dx := x - e[0]
			var dz := z - e[1]
			tm = minf(tm, e[3] + sqrt(dx * dx + dz * dz) * e[2])
		var tt := INF
		for e: PackedFloat32Array in _ctrl_theirs:
			var dx := x - e[0]
			var dz := z - e[1]
			tt = minf(tt, e[3] + sqrt(dx * dx + dz * dz) * e[2])
		control[r * GRID_COLS + c] = 1.0 / (1.0 + exp(-(tt - tm) * 2.5))


## Probability that this team controls a point (nearest cell).
func control_at(pos: Vector3) -> float:
	var c := clampi(int((pos.x + FieldDims.HALF_LENGTH) / FieldDims.LENGTH * GRID_COLS), 0, GRID_COLS - 1)
	var r := clampi(int((pos.z + FieldDims.HALF_WIDTH) / FieldDims.WIDTH * GRID_ROWS), 0, GRID_ROWS - 1)
	return control[r * GRID_COLS + c]


# ------------------------------------------------------------------ roles
## Players run to where they can control the ball (feet / chest); headers are
## a reaction when an aerial ball is contested (see OutfieldAI._chase).
func intercept_height() -> float:
	return 1.0


func _pick_chaser() -> void:
	chaser = null
	chaser_time = INF
	opponent_best_time = INF
	if ctx.ball.held_by != null or ctx.possession.holder != null:
		return
	var h := intercept_height()
	var receiver := ctx.pass_receiver as FootballPlayer
	for p in ctx.players:
		if p.role == FootballPlayer.Role.GOALKEEPER:
			continue
		var t: float = ctx.intercept_for(p, h)[1]
		if p.team_id == team_id:
			# A pass meant for this player is his to collect.
			if p == receiver and ctx.ball.last_kicker != null and (ctx.ball.last_kicker as FootballPlayer).team_id == team_id:
				t -= 0.35
			t += maxf(0.0, 0.35 - p.stamina) * 1.5   # an exhausted player lets a fresher one go
			if t < chaser_time:
				chaser_time = t
				chaser = p
		else:
			opponent_best_time = minf(opponent_best_time, t)


func _pick_pressers() -> void:
	lane_blocks.clear()
	var carrier := ctx.possession.holder
	if carrier == null or carrier.team_id == team_id or ctx.ball.held_by != null:
		presser = null
		cover = null
		press_engage = false
		press_reason = ""
		return
	var goal := own_goal()
	var best: FootballPlayer = null
	var best_score := INF
	var second: FootballPlayer = null
	var second_score := INF
	for p in _outfield():
		var d := (p.position - carrier.position).length()
		# Prefer players already goal-side of the carrier.
		var goal_side := (goal - carrier.position).normalized().dot((p.position - carrier.position).normalized())
		var score := d - goal_side * 3.0
		# Share the running: a tired player hands the press to a fresher team-mate.
		score += pow(maxf(0.0, 0.6 - p.stamina) / 0.6, 2.0) * 14.0
		if p == presser:
			score -= 2.5 * profile.press_coordination  # hold the assignment
		if score < best_score:
			second = best
			second_score = best_score
			best_score = score
			best = p
		elif score < second_score:
			second_score = score
			second = p
	presser = best
	cover = second if profile.press_coordination > 0.3 or ctx.rng.randf() < 0.5 else null
	# Engage or contain?
	var c_ax := ax(carrier.position)
	press_engage = false
	press_reason = "contain"
	if c_ax < live_tactics.press_zone():
		press_engage = true
		press_reason = "press zone"
	elif c_ax < -FieldDims.HALF_LENGTH + 30.0:
		press_engage = true
		press_reason = "own third"
	else:
		# Pressing triggers (read more reliably at higher levels).
		var facing_back := carrier.facing.x * side() > 0.55
		var cp := carrier.control_point()
		var b := ctx.ball.state.position
		var heavy := Vector2(b.x - cp.x, b.z - cp.z).length() > 1.2
		var touchline := absf(carrier.position.z) > FieldDims.HALF_WIDTH - 5.0
		if (facing_back or heavy or touchline) and ctx.rng.randf() < 0.4 + 0.6 * profile.press_coordination:
			press_engage = true
			press_reason = "trigger: %s" % ("back to goal" if facing_back else ("heavy touch" if heavy else "touchline"))
	# High press: cut the most likely passing lanes.
	var extra := live_tactics.press_extra() if profile.press_coordination > 0.45 else 0
	if extra > 0 and press_engage:
		var options: Array = []
		for q in ctx.players:
			if q.team_id == carrier.team_id and q != carrier and q.role == FootballPlayer.Role.OUTFIELD:
				var d := (q.position - carrier.position).length()
				if d > 5.0 and d < 28.0:
					options.append([q, d - ctx.nearest_opponent_distance(q) * 1.5])
		options.sort_custom(func(a: Array, b2: Array) -> bool: return a[1] < b2[1])
		var free: Array[FootballPlayer] = []
		for p in _outfield():
			if p != presser and p != cover:
				free.append(p)
		for i in mini(extra, options.size()):
			var q: FootballPlayer = options[i][0]
			var mid := carrier.position.lerp(q.position, 0.45)
			var bp: FootballPlayer = null
			var bd := 18.0
			for p in free:
				var d := (p.position - mid).length()
				if d < bd:
					bd = d
					bp = p
			if bp != null:
				lane_blocks[bp] = q
				free.erase(bp)


func _assign_marks() -> void:
	marks.clear()
	if in_possession():
		return
	var dangerous: Array[FootballPlayer] = []
	for q in ctx.players:
		if q.team_id != team_id and q.role == FootballPlayer.Role.OUTFIELD and q != ctx.possession.holder:
			# Opponents in (or near) our half are worth picking up.
			if ax(q.position) < 8.0:
				dangerous.append(q)
	# Most dangerous first: closest to our goal.
	var goal := own_goal()
	dangerous.sort_custom(func(a: FootballPlayer, b: FootballPlayer) -> bool: return (a.position - goal).length() < (b.position - goal).length())
	var free: Array[FootballPlayer] = []
	for p in _outfield():
		if p != presser and p != cover and not lane_blocks.has(p):
			free.append(p)
	for q in dangerous:
		var best: FootballPlayer = null
		var bd := 13.0
		for p in free:
			var base := base_position(p, false)
			var d := (base - q.position).length()
			if d < bd:
				bd = d
				best = p
		if best != null:
			marks[best] = q
			free.erase(best)


# ------------------------------------------------------------------ runs
func _update_runs(poss: bool) -> void:
	for p in runs.keys():
		if not is_instance_valid(p) or float(runs[p]["until"]) < ctx.time:
			runs.erase(p)
	if not poss:
		runs.clear()
		return
	var holder := ctx.possession.holder
	if holder == null or holder.team_id != team_id:
		return
	if runs.size() >= live_tactics.max_runners():
		return
	var s := side()
	var h_ax := ax(holder.position)
	var line := offside_line()
	var space_behind := FieldDims.HALF_LENGTH - line
	var pressure := ctx.nearest_opponent_distance(holder)
	var counter := possession_age() < 5.0 and (live_tactics.style == 2 or space_behind > 25.0)
	var wide := absf(holder.position.z) > 17.0
	var chance := profile.runs * (0.55 + (0.35 if counter else 0.0))
	for p in _outfield():
		if p == holder or runs.has(p) or p.formation_slot < 0:
			continue
		if runs.size() >= live_tactics.max_runners():
			break
		var i := p.formation_slot
		var p_ax := ax(p.position)
		var d_h := (p.position - holder.position).length()
		# In behind: forwards / wide attackers / attacking mids, onside, when the
		# carrier has time to play it and there is room behind the line.
		if (formation.is_forward(i) or formation.role(i) == "AM" or formation.is_wide_attacker(i)) \
				and p_ax < line - 0.5 and line - p_ax < 22.0 and space_behind > 9.0 \
				and (pressure > 2.5 or counter) and h_ax > -30.0 and ctx.rng.randf() < chance:
			var depth := clampf(space_behind - 4.0, 5.0, 13.0)
			var tz := clampf(p.position.z * 0.75, -FieldDims.HALF_WIDTH + 6.0, FieldDims.HALF_WIDTH - 6.0)
			_start_run(p, "in behind", Vector3(s * (line + depth), 0, tz), 3.2)
			continue
		# Overlap: wide back runs outside a wide carrier on his side.
		if live_tactics.wide_backs_overlap() and formation.is_wide_back(i) and wide \
				and signf(p.position.z) == signf(holder.position.z) and p_ax < h_ax and d_h < 25.0 \
				and h_ax > -15.0 and ctx.rng.randf() < chance:
			var tz2 := signf(holder.position.z) * (FieldDims.HALF_WIDTH - 3.5)
			var tx := minf(h_ax + 12.0, line - 0.5 + 6.0)
			_start_run(p, "overlap", Vector3(s * tx, 0, tz2), 3.5)
			continue
		# Underlap: a midfielder runs inside a wide carrier, into the half-space.
		if formation.is_midfielder(i) and wide and d_h < 22.0 and h_ax > -5.0 and ctx.rng.randf() < chance * 0.7:
			var tz3 := signf(holder.position.z) * 11.0
			var tx3 := minf(h_ax + 10.0, line + 4.0)
			_start_run(p, "underlap", Vector3(s * tx3, 0, tz3), 3.0)
			continue
		# Counter: forwards break toward goal straight after winning the ball.
		if counter and (formation.is_forward(i) or formation.is_wide_attacker(i)) and p_ax > h_ax - 15.0 and ctx.rng.randf() < chance:
			var tz4 := clampf(p.position.z * 0.6, -18.0, 18.0)
			_start_run(p, "counter", Vector3(s * minf(p_ax + 20.0, line + 8.0), 0, tz4), 3.0)


func _start_run(p: FootballPlayer, kind: String, target: Vector3, seconds: float) -> void:
	runs[p] = {"kind": kind, "target": FieldDims.clamp_to_pitch(target, 2.0), "until": ctx.time + seconds}


func run_of(p: FootballPlayer) -> Dictionary:
	return runs.get(p, {})


# ------------------------------------------------------------------ geometry helpers
func _refresh_cache() -> void:
	if _cache_time == ctx.time:
		return
	_cache_time = ctx.time
	_c_back = formation.back_line_depth(shape_blend)
	_c_front = _c_back
	for k in range(1, formation.slots.size()):
		_c_front = maxf(_c_front, formation.shape_slot(k, shape_blend).x)
	_c_offside = _offside_line_now()
	_c_poss = in_possession()


## Second-last opponent's position along our attack direction — the offside line.
func offside_line() -> float:
	if formation != null:
		_refresh_cache()
		return _c_offside
	return _offside_line_now()


func _offside_line_now() -> float:
	var s := side()
	var xs: Array[float] = []
	for q in ctx.players:
		if q.team_id != team_id:
			xs.append(q.position.x * s)
	xs.sort()
	if xs.size() >= 2:
		return xs[xs.size() - 2]
	return FieldDims.HALF_LENGTH


## Shape position for `p`: blended formation slot placed around the defensive
## line and block, slid toward the ball, then adjusted for marking / lane
## blocking when defending.
func base_position(p: FootballPlayer, with_marking: bool = true) -> Vector3:
	if formation == null or p.formation_slot < 0 or p.formation_slot >= formation.slots.size():
		return p.position
	var i := p.formation_slot
	var s := side()
	_refresh_cache()
	var poss := _c_poss
	var bp := ctx.ball.ground_position()
	var ball_ax := ax(bp)
	var slot := formation.shape_slot(i, shape_blend)
	var back := _c_back
	var front := _c_front
	var f := (slot.x - back) / maxf(front - back, 0.05)
	var x_ax := line_x + f * block_len
	if i == 0:
		x_ax = -FieldDims.HALF_LENGTH + 3.0
	var t := live_tactics
	var width := lerpf(0.72, 0.92 * t.width, shape_blend)
	var z_team := slot.y * FieldDims.HALF_WIDTH * width
	var z := z_team * (1.0 if s > 0 else -1.0) + bp.z * lerpf(0.35, 0.15, shape_blend)
	if poss:
		# Forwards stretch the defence but stay onside.
		var line := maxf(offside_line(), ball_ax) - 0.8
		x_ax = minf(x_ax, line)
		if formation.is_forward(i):
			x_ax = maxf(x_ax, minf(line - 5.0, ball_ax + 12.0))
	else:
		# Compact behind the ball: midfield a few metres behind it, forwards
		# level with it (a high press leaves them higher).
		if formation.is_forward(i):
			x_ax = minf(x_ax, ball_ax + (3.0 if t.pressing == 2 else -2.0))
		elif not formation.is_defender(i):
			x_ax = minf(x_ax, ball_ax - 3.0)
	# Positional discipline: weaker AI holds a sloppier shape.
	if not _noise.has(i):
		var rr := RandomNumberGenerator.new()
		rr.seed = hash([team_id, i, profile.level])
		var err := (1.0 - profile.discipline) * 4.0
		_noise[i] = Vector2(rr.randf_range(-err, err), rr.randf_range(-err, err))
	var nz: Vector2 = _noise[i]
	var out := Vector3(s * (x_ax + nz.x), 0.0, z + nz.y)
	if not poss and with_marking:
		if marks.has(p):
			var q: FootballPlayer = marks[p]
			var goal := own_goal()
			var dist_ball := (q.position - bp).length()
			# Better markers stay tighter.
			var off := lerpf(1.3, 4.0, clampf((dist_ball - 8.0) / 25.0, 0.0, 1.0)) * lerpf(1.3, 0.75, PlayerAttributes.n(p.attributes.marking))
			var spot := q.position + (goal - q.position).normalized() * off + (bp - q.position).normalized() * 0.8
			out = out.lerp(spot, 0.75)
		elif lane_blocks.has(p):
			var carrier := ctx.possession.holder
			var rq: FootballPlayer = lane_blocks[p]
			if carrier != null and is_instance_valid(rq):
				out = out.lerp(carrier.position.lerp(rq.position, 0.45), 0.8)
	return FieldDims.clamp_to_pitch(out, 1.0)


## Value of having the ball at `pos` for this team (expected-threat style):
## grows with progress and chance quality; having it close to our own goal is
## a liability (a mistake there is a chance for them).
func threat(pos: Vector3) -> float:
	var prog := clampf((ax(pos) + FieldDims.HALF_LENGTH) / FieldDims.LENGTH, 0.0, 1.0)
	return 0.02 + 0.08 * prog * prog + 0.45 * TeamBrain.chance_quality(pos, FieldDims.goal_centre(side())) \
		- 0.2 * TeamBrain.chance_quality(pos, own_goal())


## Cost of losing the ball at `pos`: the opponents' threat from there plus
## the value of the possession we give away.
const POSSESSION_VALUE := 0.055


func loss_cost(pos: Vector3) -> float:
	var prog := clampf((-ax(pos) + FieldDims.HALF_LENGTH) / FieldDims.LENGTH, 0.0, 1.0)
	return POSSESSION_VALUE + 0.02 + 0.08 * prog * prog + 0.45 * TeamBrain.chance_quality(pos, own_goal())


## Expected-goals style quality of an unopposed shot from `pos` at `goal`.
static func chance_quality(pos: Vector3, goal: Vector3) -> float:
	var gx := absf(goal.x - pos.x)
	var gz := absf(pos.z - goal.z)
	var d := sqrt(gx * gx + gz * gz)
	var half := FieldDims.GOAL_WIDTH * 0.5
	var theta := atan2(FieldDims.GOAL_WIDTH * gx, gx * gx + gz * gz - half * half)
	if theta < 0.0:
		theta += PI
	return 1.0 / (1.0 + exp(-(-1.5 + 2.4 * theta - 0.09 * d)))
