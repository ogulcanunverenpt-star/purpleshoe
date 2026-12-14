class_name PenaltyShootout
extends RefCounted
## Kicks from the penalty mark (pure logic, no scene):
##  * teams alternate, `first` kicks first (A B A B ...);
##  * five kicks each, ending early as soon as one side cannot be caught;
##  * level after five each: sudden death in pairs — decided when, after both
##    have taken the same number, one has scored more;
##  * taker order: every eligible player kicks once before anyone kicks a
##    second time (the order list cycles).

const REGULATION := 5

var first := 0
## kicks[team] = Array of bool (scored).
var kicks: Array = [[], []]
## Taker ids per team in kicking order.
var order: Array = [[], []]


static func create(first_team: int, order_a: Array, order_b: Array) -> PenaltyShootout:
	var s := PenaltyShootout.new()
	s.first = first_team
	s.order = [order_a.duplicate(), order_b.duplicate()]
	return s


func goals(team: int) -> int:
	var n := 0
	for k: bool in kicks[team]:
		if k:
			n += 1
	return n


func taken(team: int) -> int:
	return (kicks[team] as Array).size()


func score() -> Array:
	return [goals(0), goals(1)]


## Team due to kick next (-1 when decided).
func next_team() -> int:
	if is_decided():
		return -1
	var a := taken(first)
	var b := taken(1 - first)
	return first if a == b else 1 - first


## Id of the next taker of `team` (cycles through the order).
func next_taker(team: int) -> String:
	var o: Array = order[team]
	if o.is_empty():
		return ""
	return str(o[taken(team) % o.size()])


func record(team: int, scored: bool) -> void:
	if is_decided():
		return
	(kicks[team] as Array).append(scored)


func in_sudden_death() -> bool:
	return taken(0) >= REGULATION and taken(1) >= REGULATION


func is_decided() -> bool:
	return winner() >= 0


## Winning team, or -1 while undecided.
func winner() -> int:
	var g := [goals(0), goals(1)]
	var t := [taken(0), taken(1)]
	if t[0] <= REGULATION and t[1] <= REGULATION and not (t[0] == REGULATION and t[1] == REGULATION and g[0] == g[1]):
		# Regulation: can the side behind still catch up with its remaining kicks?
		for team in 2:
			var other := 1 - team
			if g[team] > g[other] + (REGULATION - t[other]):
				return team
		return -1
	# Sudden death: only after equal numbers of kicks.
	if t[0] == t[1] and g[0] != g[1]:
		return 0 if g[0] > g[1] else 1
	return -1


## Kicking order for a team: designated penalty taker first, then by
## finishing + composure; goalkeepers last.
static func make_order(records: Array, penalty_taker := "") -> Array:
	var rs := records.filter(func(r: Variant) -> bool: return r != null)
	rs.sort_custom(func(a: PlayerRecord, b: PlayerRecord) -> bool:
		if (a.id == penalty_taker) != (b.id == penalty_taker):
			return a.id == penalty_taker
		if a.is_keeper() != b.is_keeper():
			return not a.is_keeper()
		return a.attr("finishing") + a.attr("composure") > b.attr("finishing") + b.attr("composure"))
	return rs.map(func(r: PlayerRecord) -> String: return r.id)


## Simulated shoot-out for computer fixtures: each kick scores with
## p = 0.75 + (taker finishing+composure − 140) / 600 − (keeper diving+reflexes − 140) / 900,
## clamped to 0.55..0.9. Returns the finished shootout.
static func simulate(db: FootballDB, home: String, away: String, rng: RandomNumberGenerator) -> PenaltyShootout:
	var recs := [[], []]
	var keepers := [null, null]
	var ids := [home, away]
	for t in 2:
		for id in db.squad_part(ids[t], "starting"):
			var r := db.player(str(id))
			if r == null:
				continue
			recs[t].append(r)
			if r.is_keeper() and keepers[t] == null:
				keepers[t] = r
	var s := create(0 if rng.randf() < 0.5 else 1, make_order(recs[0]), make_order(recs[1]))
	var guard := 0
	while not s.is_decided() and guard < 60:
		guard += 1
		var team := s.next_team()
		var taker := db.player(s.next_taker(team))
		var gk: PlayerRecord = keepers[1 - team]
		var p := 0.75
		if taker != null:
			p += (taker.attr("finishing") + taker.attr("composure") - 140) / 600.0
		if gk != null:
			p -= (gk.attr("gk_diving") + gk.attr("gk_reflexes") - 140) / 900.0
		s.record(team, rng.randf() < clampf(p, 0.55, 0.9))
	return s


func to_dict() -> Dictionary:
	return {"first": first, "kicks": kicks, "order": order}


static func from_dict(d: Dictionary) -> PenaltyShootout:
	var s := PenaltyShootout.new()
	s.first = int(d.get("first", 0))
	var k: Array = d.get("kicks", [[], []])
	s.kicks = [(k[0] as Array).map(func(x: Variant) -> bool: return bool(x)), (k[1] as Array).map(func(x: Variant) -> bool: return bool(x))]
	var o: Array = d.get("order", [[], []])
	s.order = [(o[0] as Array).duplicate(), (o[1] as Array).duplicate()]
	return s
