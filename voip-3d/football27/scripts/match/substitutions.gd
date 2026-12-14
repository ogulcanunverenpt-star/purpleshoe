class_name Substitutions
extends RefCounted
## In-match substitutions from the database bench (Laws: up to 5 per team,
## made only while the ball is out of play; a replaced player may not return).
## Requests wait for the next stoppage. The computer manager replaces tired
## players in the second half with a bench player of the same position group.
## No autoload references (unit-tested).

signal substituted(p: FootballPlayer, off_name: String, on_name: String, team: int)

const MAX_SUBS := 5

var rules: MatchRules
var ctx: SimContext
var teams: Array = []                 # TeamData per team
var bench: Array = [[], []]           # PlayerRecord still available
var used := PackedInt32Array([0, 0])
var replaced := {}                    # player id -> true (cannot come back)
var came_on := {}                     # player id -> true (substitutes on the pitch)
var pending: Array = []               # {team, out: FootballPlayer, rec: PlayerRecord}
var ai_teams := [true, true]          # computer manager makes changes for these teams
var history: Array = []               # [minute, team, off, on, off_stamina]
var _ai_last_minute := [-99, -99]


func _init(rules_in: MatchRules, ctx_in: SimContext, teams_in: Array) -> void:
	rules = rules_in
	ctx = ctx_in
	teams = teams_in
	for t in 2:
		var td: TeamData = teams[t]
		bench[t] = td.bench_records.duplicate()


func remaining(team: int) -> int:
	return MAX_SUBS - used[team] - pending.filter(func(r: Dictionary) -> bool: return r["team"] == team).size()


func is_stoppage() -> bool:
	return rules.phase in [MatchRules.Phase.STOPPED, MatchRules.Phase.SETUP, MatchRules.Phase.WAIT_RESTART, MatchRules.Phase.HALF_TIME]


## Queues a change; returns "" or the reason it is not allowed.
func request(team: int, out_p: FootballPlayer, rec: PlayerRecord) -> String:
	if out_p == null or rec == null:
		return "pick a player to replace and a substitute"
	if out_p.team_id != team or out_p.sent_off:
		return "that player is not on the pitch"
	if remaining(team) <= 0:
		return "all %d substitutions used" % MAX_SUBS
	if not bench[team].has(rec):
		return "%s is not on the bench" % rec.display_name()
	for r in pending:
		if r["out"] == out_p or r["rec"] == rec:
			return "already requested"
	if rec.is_keeper() != (out_p.role == FootballPlayer.Role.GOALKEEPER):
		return "a goalkeeper can only be replaced by a goalkeeper"
	pending.append({"team": team, "out": out_p, "rec": rec})
	return ""


func cancel_all(team: int) -> void:
	pending = pending.filter(func(r: Dictionary) -> bool: return r["team"] != team)


## Call every tick: applies queued changes at a stoppage (not to the taker).
func update(_dt: float) -> void:
	if not is_stoppage():
		return
	for t in 2:
		if ai_teams[t] and rules.minute() >= _ai_last_minute[t] + 6:
			_ai_manager(t)
	var keep: Array = []
	for r in pending:
		var p: FootballPlayer = r["out"]
		if p == rules.taker and rules.phase != MatchRules.Phase.HALF_TIME:
			keep.append(r)
			continue
		apply(r["team"], p, r["rec"])
	pending = keep


## Swaps the player's identity for the substitute's (same node, same slot).
func apply(team: int, p: FootballPlayer, rec: PlayerRecord) -> void:
	var td: TeamData = teams[team]
	var off_name := p.display_name
	var off_stamina := p.stamina
	if p.player_id != "":
		replaced[p.player_id] = true
	came_on[rec.id] = true
	p.setup(p.role, team, rec.to_attributes(), rec.display_name(), rec.shirt_number)
	MatchFactory.apply_record(p, rec, td)
	p.stamina = 1.0
	p.on_since = rules.game_time
	p.max_stamina = 1.0
	p.yellow_cards = 0
	bench[team].erase(rec)
	used[team] += 1
	history.append([rules.minute(), team, off_name, rec.display_name(), off_stamina])
	substituted.emit(p, off_name, rec.display_name(), team)


## Computer manager: from the 55th minute replace the most tired outfield
## player (stamina < 0.55) with the best bench player of his position group.
func _ai_manager(team: int) -> void:
	if rules.minute() < 55 or remaining(team) <= 0 or bench[team].is_empty():
		return
	var f: Formation = rules.formations[team]
	var tired: FootballPlayer = null
	for p in ctx.players:
		if p.team_id != team or p.role != FootballPlayer.Role.OUTFIELD or p.sent_off or p == rules.taker:
			continue
		if pending.any(func(r: Dictionary) -> bool: return r["out"] == p):
			continue
		if came_on.has(p.player_id) and p.stamina > 0.3:
			continue   # managers rarely take off a substitute
		if tired == null or p.stamina < tired.stamina:
			tired = p
	if tired == null:
		return
	# Change a tired player, or freshen up the side later in the half.
	var m := rules.minute()
	if not (tired.stamina < 0.55 or (m >= 65 and used[team] < 2) or (m >= 75 and used[team] < 4)):
		return
	var role := f.role(tired.formation_slot) if f != null and tired.formation_slot >= 0 else "CM"
	var best: PlayerRecord = null
	var bv := -999
	for rec: PlayerRecord in bench[team]:
		if rec.is_keeper():
			continue
		var v := rec.rating_at(role) - (0 if role in rec.positions else 8)
		if v > bv:
			bv = v
			best = rec
	if best != null:
		request(team, tired, best)
		_ai_last_minute[team] = rules.minute()   # spread changes out
