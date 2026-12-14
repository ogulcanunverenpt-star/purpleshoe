class_name MatchStats
extends RefCounted
## Per-player match statistics, expected goals, player ratings and key
## moments, built from SimContext events and MatchRules signals. Connect it
## after MatchRules so the rules have already started play when it counts.
##
## xG (approximate, documented in TECHNICAL_ARCHITECTURE.md §6c):
##   logit = −1.2 + 1.6·θ − 0.11·d      θ = angle the goal mouth subtends (rad)
##                                       d = distance to the goal centre (m)
##   xG = 1 / (1 + e^−logit); × 0.75 when a defender is within 1.5 m of the
##   ball; chips × 0.9; penalties 0.76. Reference values: 6 m central ≈ 0.47,
##   penalty spot (open play) ≈ 0.20, 20 m ≈ 0.06, 30 m ≈ 0.02.
##
## Player rating (6.0 base, clamped 3.0–10.0), see `rating()`.

const PENALTY_XG := 0.76

var ctx: SimContext
var rules: MatchRules
var teams: Array = []                 # TeamData
var players := {}                     # player id -> stat dictionary
var xg := PackedFloat32Array([0.0, 0.0])
var shots: Array = []                 # {minute, team, id, xg, outcome}
var moments: Array = []               # {minute, team, kind, text}
var goals: Array = []                 # {minute, team, name, own_goal, id, assist_id}
var _node_id := {}                    # FootballPlayer -> current player id
var _shot := {}                       # open shot awaiting its outcome
var _pass_from: FootballPlayer = null
var _pass_team := -1
var _assist := {}                     # receiver id -> [passer id, time]
var _pending_penalty := -1


func _init(c: SimContext, r: MatchRules, team_data: Array) -> void:
	ctx = c
	rules = r
	teams = team_data
	for p in ctx.players:
		_register(p, 0)
	ctx.events.kicked.connect(_on_kicked)
	ctx.events.possession_changed.connect(_on_possession)
	ctx.events.tackle.connect(_on_tackle)
	ctx.events.keeper_save.connect(_on_save)
	ctx.events.ball_contact.connect(_on_contact)
	rules.goal_scored.connect(_on_goal)
	rules.foul_called.connect(_on_foul)
	rules.restart_awarded.connect(_on_restart)
	rules.player_sent_off.connect(func(p: Node3D) -> void:
		var fp := p as FootballPlayer
		_moment(fp.team_id, "red", "Sent off: %s" % fp.display_name))


func _register(p: FootballPlayer, minute_on: int) -> void:
	_node_id[p] = p.player_id
	var key := _key(p)
	if players.has(key):
		return
	players[key] = {"id": p.player_id, "name": p.display_name, "number": p.shirt_number, "team": p.team_id,
		"keeper": p.role == FootballPlayer.Role.GOALKEEPER, "slot": p.formation_slot, "on": minute_on, "off": -1,
		"passes": 0, "passes_completed": 0, "shots": 0, "on_target": 0, "goals": 0, "assists": 0, "own_goals": 0,
		"xg": 0.0, "tackles": 0, "interceptions": 0, "saves": 0, "fouls": 0, "yellow": 0, "red": 0, "key_passes": 0}


func _key(p: FootballPlayer) -> String:
	return p.player_id if p.player_id != "" else "%d_%d" % [p.team_id, p.shirt_number]


func stat(p: FootballPlayer) -> Dictionary:
	return players.get(_key(p), {})


func _live() -> bool:
	return rules.phase == MatchRules.Phase.PLAYING and not rules.shootout_active


func _moment(team: int, kind: String, text: String) -> void:
	moments.append({"minute": rules.minute(), "team": team, "kind": kind, "text": text})


## Called by the session after a substitution swapped `p`'s identity.
func on_substitution(p: FootballPlayer) -> void:
	var old: String = _node_id.get(p, "")
	for k in players:
		if players[k]["id"] == old and old != "":
			players[k]["off"] = rules.minute()
	_register(p, rules.minute())
	var st := stat(p)
	st["on"] = rules.minute()
	_moment(p.team_id, "sub", "Substitution: %s on" % p.display_name)


# ------------------------------------------------------------------ xG
static func shot_xg(ball_pos: Vector3, goal_centre: Vector3, pressure: bool, kind: int) -> float:
	var half := FieldDims.GOAL_WIDTH * 0.5
	var p := Vector2(ball_pos.x, ball_pos.z)
	var g := Vector2(goal_centre.x, goal_centre.z)
	var a := Vector2(g.x, g.y - half) - p
	var b := Vector2(g.x, g.y + half) - p
	var theta := absf(a.angle_to(b))
	var d := (g - p).length()
	var v := 1.0 / (1.0 + exp(-(-1.2 + 1.6 * theta - 0.11 * d)))
	if pressure:
		v *= 0.75
	if kind == KickRequest.Kind.CHIP_SHOT:
		v *= 0.9
	return clampf(v, 0.005, 0.95)


# ------------------------------------------------------------------ events
func _on_restart(kind: int, team: int, _spot: Vector3) -> void:
	if kind == MatchRules.Restart.PENALTY:
		_pending_penalty = team
		_moment(team, "penalty", "Penalty to %s" % (teams[team] as TeamData).short_name)


func _on_kicked(pl: Node3D, kind: int, _power: float) -> void:
	var p := pl as FootballPlayer
	if p == null or not _live():
		return
	var st := stat(p)
	if st.is_empty():
		_register(p, rules.minute())
		st = stat(p)
	_close_shot("missed")
	if KickRequest.is_shot_kind(kind):
		var side := ctx.attack_side(p.team_id)
		var goal := FieldDims.goal_centre(side)
		var bp := ctx.ball.state.position
		var pressure := false
		for q in ctx.players:
			if q.team_id != p.team_id and q.visible and Vector2(q.position.x - bp.x, q.position.z - bp.z).length() < 1.5:
				pressure = true
		var v := shot_xg(bp, goal, pressure, kind)
		if _pending_penalty == p.team_id:
			v = PENALTY_XG
		_pending_penalty = -1
		st["shots"] += 1
		st["xg"] += v
		xg[p.team_id] += v
		_shot = {"minute": rules.minute(), "team": p.team_id, "id": _key(p), "name": p.display_name, "xg": v, "outcome": "missed",
			"assist": _assist.get(_key(p), [""])[0]}
		shots.append(_shot)
		_pass_team = -1
		_pass_from = null
	elif kind in [KickRequest.Kind.GROUND_PASS, KickRequest.Kind.THROUGH_PASS, KickRequest.Kind.LOB_PASS, KickRequest.Kind.CROSS, KickRequest.Kind.THROW]:
		st["passes"] += 1
		_pass_from = p
		_pass_team = p.team_id
	_pending_penalty = -1 if not KickRequest.is_shot_kind(kind) else _pending_penalty


func _close_shot(outcome: String) -> void:
	if _shot.is_empty():
		return
	_shot["outcome"] = outcome
	if outcome == "missed" and float(_shot["xg"]) >= 0.3:
		_moment(_shot["team"], "chance", "Big chance missed: %s (xG %.2f)" % [_shot["name"], _shot["xg"]])
	elif outcome == "saved" and float(_shot["xg"]) >= 0.2:
		_moment(_shot["team"], "save", "Big save from %s's shot (xG %.2f)" % [_shot["name"], _shot["xg"]])
	_shot = {}


func _on_possession(new_holder: Node3D, old_holder: Node3D) -> void:
	var p := new_holder as FootballPlayer
	if p == null or not _live():
		return
	if not _shot.is_empty() and p.team_id != int(_shot["team"]):
		_close_shot("missed" if p.role != FootballPlayer.Role.GOALKEEPER else "collected")
	if _pass_from != null and _pass_team >= 0:
		if p.team_id == _pass_team and p != _pass_from:
			stat(_pass_from)["passes_completed"] += 1
			_assist[_key(p)] = [_key(_pass_from), ctx.time]
		elif p.team_id != _pass_team:
			var st := stat(p)
			if not st.is_empty():
				st["interceptions"] += 1
			_assist.clear()
		_pass_from = null
		_pass_team = -1
	var old := old_holder as FootballPlayer
	if old != null and old.team_id != p.team_id:
		_assist.clear()


func _on_tackle(t: Node3D, _v: Node3D, ok: bool) -> void:
	var p := t as FootballPlayer
	if p != null and ok and _live():
		var st := stat(p)
		if not st.is_empty():
			st["tackles"] += 1


func _on_save(k: Node3D, _caught: bool) -> void:
	var p := k as FootballPlayer
	if p == null or not _live():
		return
	if not _shot.is_empty() and int(_shot["team"]) != p.team_id:
		stat(p)["saves"] += 1
		var sh: Dictionary = players.get(str(_shot["id"]), {})
		if not sh.is_empty():
			sh["on_target"] += 1
		_close_shot("saved")


func _on_contact(flags: int, _speed: float) -> void:
	if flags & BallPhysics.HIT_POST and not _shot.is_empty():
		_moment(_shot["team"], "woodwork", "%s hits the woodwork" % _shot["name"])
		_shot["outcome"] = "woodwork"


func _on_goal(team: int, scorer: Node3D, own_goal: bool) -> void:
	var p := scorer as FootballPlayer
	var who := p.display_name if p != null else "?"
	goals.append({"minute": rules.minute(), "team": team, "name": who, "own_goal": own_goal,
		"id": p.player_id if p != null else "", "assist_id": ""})
	if own_goal:
		if p != null:
			stat(p)["own_goals"] += 1
		_moment(team, "goal", "GOAL — %s (own goal)" % who)
		if not _shot.is_empty():
			_shot["outcome"] = "goal"
			_shot = {}
		return
	var st := stat(p) if p != null else {}
	if not st.is_empty():
		st["goals"] += 1
		if not _shot.is_empty() and str(_shot["id"]) == _key(p):
			st["on_target"] += 1
	var assist_txt := ""
	var a: Array = _assist.get(_key(p), [])
	if p != null and not a.is_empty() and ctx.time - float(a[1]) < 20.0 and players.has(str(a[0])):
		players[str(a[0])]["assists"] += 1
		goals[-1]["assist_id"] = str(players[str(a[0])]["id"])
		assist_txt = " (assist %s)" % players[str(a[0])]["name"]
	if not _shot.is_empty():
		_shot["outcome"] = "goal"
		_shot = {}
	_moment(team, "goal", "GOAL — %s%s" % [who, assist_txt])
	_assist.clear()


func _on_foul(offender: Node3D, _victim: Node3D, card: int, _restart: int) -> void:
	var o := offender as FootballPlayer
	if o == null:
		return
	var st := stat(o)
	if st.is_empty():
		return
	st["fouls"] += 1
	if card == 1:
		st["yellow"] += 1
		_moment(o.team_id, "yellow", "Yellow card: %s" % o.display_name)
	elif card == 2:
		st["red"] += 1


# ------------------------------------------------------------------ ratings
## Player rating 3.0–10.0:
##   6.0 + 1.0·goals + 0.7·assists + 0.3·(on target − goals) − 0.05·(shots off target)
##   + pass accuracy (≥5 passes): 2·(completion − 0.75), + 0.02 per completed pass (max 0.6)
##   + 0.3·tackles + 0.25·interceptions − 0.3·fouls − 0.6·yellow − 2.0·red − 1.0·own goals
##   keepers + 0.45·saves − 0.35·conceded; defenders − 0.15·conceded
##   + 0.3 win / − 0.3 loss; players with < 10 minutes keep 6.0 (not rated).
func rating(st: Dictionary) -> float:
	var team: int = st["team"]
	var mins := minutes(st)
	if mins < 10:
		return 6.0
	var r := 6.0
	r += 1.0 * st["goals"] + 0.7 * st["assists"]
	r += 0.3 * maxi(int(st["on_target"]) - int(st["goals"]), 0)
	r -= 0.05 * maxi(int(st["shots"]) - int(st["on_target"]), 0)
	if int(st["passes"]) >= 5:
		r += 2.0 * (float(st["passes_completed"]) / st["passes"] - 0.75)
	r += minf(0.02 * st["passes_completed"], 0.6)
	r += 0.3 * st["tackles"] + 0.25 * st["interceptions"]
	r -= 0.3 * st["fouls"] + 0.6 * st["yellow"] + 2.0 * st["red"] + 1.0 * st["own_goals"]
	var conceded: int = rules.score[1 - team]
	if st["keeper"]:
		r += 0.45 * st["saves"] - 0.35 * conceded
	elif _is_defender(st):
		r -= 0.15 * conceded
	if rules.score[team] > rules.score[1 - team]:
		r += 0.3
	elif rules.score[team] < rules.score[1 - team]:
		r -= 0.3
	return snappedf(clampf(r, 3.0, 10.0), 0.1)


func _is_defender(st: Dictionary) -> bool:
	var f: Formation = rules.formations[st["team"]] if rules.formations.size() > int(st["team"]) else null
	return f != null and int(st["slot"]) >= 0 and f.is_defender(int(st["slot"]))


func minutes(st: Dictionary) -> int:
	var end: int = st["off"] if int(st["off"]) >= 0 else mini(rules.minute(), 90)
	return maxi(end - int(st["on"]), 0)


## Rated players of a team, best first: [{stat..., rating}]
func ratings(team: int) -> Array:
	var out := []
	for k in players:
		var st: Dictionary = players[k]
		if st["team"] != team:
			continue
		var row := st.duplicate()
		row["rating"] = rating(st)
		row["minutes"] = minutes(st)
		out.append(row)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a["rating"] != b["rating"]:
			return a["rating"] > b["rating"]
		return a["goals"] > b["goals"])
	return out


## Highest rating of the match (ties: goals, then the winning side).
func man_of_the_match() -> Dictionary:
	var best := {}
	for t in 2:
		for row in ratings(t):
			if row["minutes"] < 10:
				continue
			if best.is_empty() or row["rating"] > best["rating"] or (row["rating"] == best["rating"] and (row["goals"] > best["goals"]
					or (row["goals"] == best["goals"] and rules.score[t] > rules.score[1 - t]))):
				best = row
	return best


func pass_accuracy(team: int) -> int:
	var s: Dictionary = rules.stats[team]
	return int(round(100.0 * s["passes_completed"] / maxi(s["passes"], 1)))
