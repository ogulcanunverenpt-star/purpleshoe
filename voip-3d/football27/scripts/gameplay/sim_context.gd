class_name SimContext
extends RefCounted
## Owns the deterministic simulation order for a match or training session:
##   controllers -> player movement / actions -> separation -> possession
##   -> ball physics -> keeper hands. Presentation reads state afterwards.

var ball: Ball
var players: Array[FootballPlayer] = []
var possession: PossessionSystem
var events := SimEvents.new()
var rng := RandomNumberGenerator.new()
var time := 0.0
## Which goal each team attacks: team 0 -> +1 (right), team 1 -> -1.
var team_attack_sides := PackedInt32Array([1, -1])
## Camera basis used to map human stick input to world space.
var camera_basis := Basis.IDENTITY
## Match rules when running a match (null in training drills).
var rules: MatchRules = null
## Intended receiver of the last pass (set by the kicker at contact).
var pass_receiver: Node3D = null
## Team brains updated at the start of every tick (matches only).
var brains: Array = []

var _ic_cache := {}
var _ic_time := -1.0

var _pred_serial := -1
var _pred_time := -1.0
var _pred: PackedVector3Array = PackedVector3Array()
const PRED_DT := 1.0 / 30.0
const PRED_DURATION := 3.0


func _init(b: Ball, seed_value: int = 27) -> void:
	ball = b
	rng.seed = seed_value
	possession = PossessionSystem.new(self)
	ball.contact.connect(func(flags: int, speed: float) -> void: events.ball_contact.emit(flags, speed))


func add_player(p: FootballPlayer) -> void:
	players.append(p)
	p.ctx = self


func remove_player(p: FootballPlayer) -> void:
	players.erase(p)
	if possession.holder == p:
		possession.force_holder(null)


func attack_side(team_id: int) -> int:
	return team_attack_sides[team_id] if team_id >= 0 and team_id < team_attack_sides.size() else 1


func teammates_of(p: FootballPlayer) -> Array[FootballPlayer]:
	var out: Array[FootballPlayer] = []
	for q in players:
		if q != p and q.team_id == p.team_id:
			out.append(q)
	return out


func opponents_of(p: FootballPlayer) -> Array[FootballPlayer]:
	var out: Array[FootballPlayer] = []
	for q in players:
		if q.team_id != p.team_id:
			out.append(q)
	return out


## Keeper of the team that defends the goal on `goal_side`.
func goalkeeper_defending(goal_side: int) -> FootballPlayer:
	for q in players:
		if q.role == FootballPlayer.Role.GOALKEEPER and attack_side(q.team_id) == -goal_side:
			return q
	return null


func nearest_opponent_distance(p: FootballPlayer) -> float:
	var best := INF
	for q in players:
		if q.team_id != p.team_id:
			best = minf(best, (q.position - p.position).length())
	return best


## Cached ball trajectory prediction (positions every PRED_DT seconds).
func ball_prediction() -> PackedVector3Array:
	if ball.kick_serial != _pred_serial or time - _pred_time > 0.2:
		_pred_serial = ball.kick_serial
		_pred_time = time
		if ball.held_by != null:
			_pred = PackedVector3Array([ball.state.position])
		else:
			_pred = BallPhysics.predict(ball.state, PRED_DURATION, PRED_DT, ball.world)
	return _pred


## Earliest point where `p` can reach the ball (below `max_height`).
## Returns [point, time] — falls back to the final predicted position.
func intercept_for(p: FootballPlayer, max_height: float = 1.0) -> Array:
	if _ic_time != time:
		_ic_cache.clear()
		_ic_time = time
	var key := p.get_instance_id() * 8 + int(max_height * 2.0)
	if _ic_cache.has(key):
		return _ic_cache[key]
	var r := _compute_intercept(p, max_height)
	_ic_cache[key] = r
	return r


func _compute_intercept(p: FootballPlayer, max_height: float) -> Array:
	var pred := ball_prediction()
	var speed := p.attributes.sprint_speed() * 0.92
	var react := p.attributes.reaction_time() * 0.5
	var age := time - _pred_time
	for i in pred.size():
		var t := i * PRED_DT - age
		if t < 0.0:
			continue
		var bp: Vector3 = pred[i]
		if bp.y > max_height:
			continue
		var d := Vector2(bp.x - p.position.x, bp.z - p.position.z).length() - PossessionSystem.CONTROL_RADIUS * 0.6
		if react + maxf(d, 0.0) / speed <= t:
			return [Vector3(bp.x, 0, bp.z), t]
	var last: Vector3 = pred[pred.size() - 1]
	return [Vector3(last.x, 0, last.z), PRED_DURATION]


## Optional per-stage timing (µs totals), filled only while `profile` is true.
static var profile := false
static var prof := {}


static func _pt(key: String, t0: int) -> int:
	var now := Time.get_ticks_usec()
	prof[key] = int(prof.get(key, 0)) + now - t0
	return now


func tick(dt: float) -> void:
	time += dt
	var t := Time.get_ticks_usec() if profile else 0
	var t_start := t
	var snap := prof.duplicate() if profile else {}
	for b in brains:
		b.update(dt)
	if profile: t = _pt("brains", t)
	for p in players:
		if p.controller != null:
			p.controller.update(p, self, dt)
	if profile: t = _pt("controllers", t)
	for p in players:
		p.integrate(dt)
	if profile: t = _pt("integrate", t)
	_separate_players()
	if rules == null or rules.possession_active():
		possession.update(dt)
	_update_body_colliders()
	ball.state.last_contact = null
	ball.simulate(dt)
	if profile: t = _pt("possession+ball", t)
	# A deflection off a body counts as that player's touch (throw-ins, corners, own goals).
	var hit := ball.state.last_contact as FootballPlayer
	if hit != null:
		possession.last_touch = hit
		events.body_deflection.emit(hit)
	if rules != null:
		rules.update(dt)
	for p in players:
		p.post_ball_update(dt)
	if profile:
		t = _pt("rules+post", t)
		prof["ticks"] = int(prof.get("ticks", 0)) + 1
		if t - t_start > 6000:
			var parts := []
			for k in prof:
				if k != "ticks":
					parts.append("%s %.1f" % [k, (int(prof[k]) - int(snap.get(k, 0))) / 1000.0])
			print("[profile] slow tick %.1f ms: %s" % [(t - t_start) / 1000.0, ", ".join(parts)])


func _separate_players() -> void:
	var n := players.size()
	for i in n:
		var a := players[i]
		for j in range(i + 1, n):
			var b := players[j]
			var d := b.position - a.position
			d.y = 0.0
			var min_d := a.body_radius + b.body_radius
			var dist := d.length()
			if dist < min_d and dist > 1e-4:
				var push := d / dist * (min_d - dist)
				var wa := b.attributes.contact_weight()
				var wb := a.attributes.contact_weight()
				var tot := wa + wb
				a.position -= push * (wa / tot)
				b.position += push * (wb / tot)


func _update_body_colliders() -> void:
	var w := ball.world
	if w == null:
		return
	w.dynamic_segments.clear()
	for p in players:
		if p == possession.holder or p.kick_ignore_time > 0.0 or p.is_grounded_action():
			continue
		var seg := p.body_segment
		seg.a = p.position + Vector3(0, 0.15, 0)
		seg.b = p.position + Vector3(0, 1.55, 0)
		seg.velocity = p.velocity
		w.dynamic_segments.append(seg)
