class_name Career
extends RefCounted
## Career mode: the user manages one club over several seasons.
## Pure data + rules (no scene or autoload references, unit-tested); the UI is
## CareerScreen. The career owns a private copy of the football database, so
## transfers, development, retirements and youth players never touch the
## shared database or other modes.
##
## Season: a home-and-away league (Tournament). Each matchday the user plays
## (match engine) or simulates their fixture, the rest of the round is
## simulated, then `_after_matchday` applies — in this order — fitness loss
## and injuries from minutes played, a week of recovery, player development,
## season statistics, gate receipts, board confidence, transfer offers and
## achievements. `end_season` evaluates the objectives, pays prize money,
## ages everyone a year (development / decline / retirement), expires
## contracts, brings in a youth intake and builds the next league season.
##
## Money is in euros, internal model (documented in TECHNICAL_ARCHITECTURE §6f):
##   value  = 250 000 × e^(0.15 (overall − 60)) × age factor
##            (≤21: 1 + 0.05·(potential − overall); ≤27: 1 + 0.02·(pot − ovr);
##             ≤30: 0.9; older: 0.9 × 0.8^(age − 30)), rounded to 10 000
##   wage   = max(1 500, 0.0018 × value) per week, rounded to 100

const VERSION := 1
const WEEK_DAYS := 7
const INJURIES := [
	["Knock", 3, 8, 0.45], ["Muscle strain", 10, 24, 0.30], ["Ankle sprain", 14, 35, 0.17],
	["Knee ligament damage", 40, 90, 0.05], ["Broken foot", 45, 80, 0.03],
]
const ACHIEVEMENTS := {
	"first_win": "First win as manager",
	"win_streak_3": "Three wins in a row",
	"unbeaten_5": "Five league matches unbeaten",
	"big_win": "Won a match by four goals or more",
	"record_signing": "Signed a player for €5M or more",
	"youth_debut": "Gave a youth-academy graduate his debut",
	"stadium": "Expanded the stadium",
	"champions": "League champions",
	"golden_boot": "Your player won the league's golden boot",
	"seasons_3": "Completed three seasons",
}
const MAX_BIDS := 3
const STADIUM_STEP := 5000
const STADIUM_MAX := 90000

var db: FootballDB
var club := ""
var manager := "Manager"
var season := 1                 # 1 = first season
var year := 2026                # calendar year the season starts in
var league_id := ""
var league: Tournament
var seed_value := 27
var budget := 0                 # transfer funds (€)
var wage_budget := 0            # weekly wage limit (€)
var confidence := 60            # board confidence 0..100
var contracts := {}             # player id -> {wage, until}  (until = year the contract ends, in summer)
var fitness := {}               # player id -> 0..1
var injuries := {}              # player id -> {days, type}
var stats := {}                 # player id -> {apps, goals, assists, rating_sum}
var start_overall := {}         # player id -> overall at the start of the season
var objectives: Array = []      # {id, text, target, met}
var achievements := {}          # id -> {season, text}
var history: Array = []         # {season, year, position, champion, objective, budget, top_scorer}
var inbox: Array = []           # {season, matchday, title, text}
var offers: Array = []          # incoming bids: {player, club, fee, expires}
var bids := {}                  # player id -> {attempts, counter, agreed_fee}
var youth: Array = []           # prospects (PlayerRecord dicts) not yet promoted
var youth_ids := {}             # graduates (player id -> season promoted)
var results: Array = []         # user's results this season: "W" / "D" / "L"
var stadium := {}               # {id, name, capacity, style, level}
var season_over := false
var sacked := false
var last_summary := {}          # end-of-season report shown by the UI


# ================================================================== creation
static func create(base: FootballDB, club_id: String, manager_name := "Manager", seed := 27) -> Career:
	var c := Career.new()
	c.db = base.duplicate_db()
	c.club = club_id
	c.manager = manager_name if manager_name.strip_edges() != "" else "Manager"
	c.seed_value = seed
	var t := c.db.team(club_id)
	c.league_id = str(t.get("league", ""))
	if not c.db.competitions.has(c.league_id):
		for cid in c.db.competitions:
			if club_id in (c.db.competitions[cid].get("teams", []) as Array):
				c.league_id = str(cid)
				break
	c.year = int(c.db.reference_date().left(4))
	var st: Dictionary = c.db.stadiums.get(str(t.get("stadium", "")), {})
	c.stadium = {"id": str(t.get("stadium", "")), "name": str(st.get("name", "Home ground")), "capacity": int(st.get("capacity", 20000)),
		"style": str(st.get("style", "english")), "level": 0}
	var rng := c._rng(["contracts"])
	for pid in c.db.players:
		var r: PlayerRecord = c.db.players[pid]
		c.contracts[pid] = {"wage": wage_for(c.value(pid)), "until": c.year + 1 + rng.randi_range(0, 3)}
	c._start_season(true)
	c.inbox.append({"season": 1, "matchday": 0, "title": "Welcome, %s" % c.manager,
		"text": "The board of %s welcome you. Objectives for the season are on the overview. Transfer funds: %s." % [t.get("name", club_id), money(c.budget)]})
	return c


func _rng(extra: Array) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = hash([seed_value, season] + extra)
	return r


func club_name() -> String:
	return str(db.team(club).get("name", club))


func squad() -> Array:
	return db.squad_ids(club)


func date_text() -> String:
	return "%d/%02d" % [year, (year + 1) % 100]


## Players this season: user club for the season, AI clubs rated by the database.
func _start_season(first: bool) -> void:
	season_over = false
	results.clear()
	stats.clear()
	start_overall.clear()
	bids.clear()
	offers.clear()
	db.meta["reference_date"] = "%d-08-01" % year
	db.meta["season"] = date_text()
	var comp: Dictionary = db.competitions.get(league_id, {})
	comp["season"] = date_text()
	for pid in squad():
		fitness[pid] = 1.0
		start_overall[pid] = db.player(pid).overall
	for tid in db.clubs():
		if tid != club:
			db.auto_pick(tid)
	league = Tournament.create(db, league_id, club, true, hash([seed_value, season, "league"]) % 1000000, "league")
	league.season = date_text()
	if first:
		var rating := db.team_rating(club)
		budget = _round_money(500000.0 * exp((rating - 65) * 0.12) * 4.0)
	wage_budget = _round_money(wage_bill() * 1.12)
	objectives = _make_objectives()
	if first:
		_youth_intake(2)


func _make_objectives() -> Array:
	var ids: Array = league.teams.duplicate()
	ids.sort_custom(func(a: String, b: String) -> bool: return db.team_rating(a) > db.team_rating(b))
	var rank := ids.find(club) + 1
	var n := ids.size()
	var target := 1
	var text := "Win the league"
	if rank == 1:
		pass
	elif rank <= 3:
		target = 3
		text = "Finish in the top three"
	elif rank <= n / 2:
		target = n / 2
		text = "Finish in the top half (%s or better)" % Tournament._ordinal(target)
	else:
		target = n - 2
		text = "Avoid the bottom two (%s or better)" % Tournament._ordinal(target)
	return [{"id": "league", "text": text, "target": target, "met": false},
		{"id": "youth", "text": "Give 5+ league appearances to a player aged 21 or under", "target": 5, "met": false}]


# ================================================================== money
func value(pid: String) -> int:
	var r := db.player(pid)
	if r == null:
		return 0
	var age := r.age(db.reference_date())
	var f := 1.0
	if age <= 21:
		f = 1.0 + 0.05 * maxi(0, r.potential - r.overall)
	elif age <= 27:
		f = 1.0 + 0.02 * maxi(0, r.potential - r.overall)
	elif age <= 30:
		f = 0.9
	else:
		f = 0.9 * pow(0.8, age - 30)
	return _round_money(250000.0 * exp(0.15 * (r.overall - 60)) * f)


static func wage_for(v: int) -> int:
	return maxi(1500, int(round(v * 0.0018 / 100.0)) * 100)


static func _round_money(v: float) -> int:
	return int(round(v / 10000.0)) * 10000


static func money(v: int) -> String:
	if absi(v) >= 1000000:
		return "€%.1fM" % (v / 1000000.0)
	if absi(v) >= 1000:
		return "€%dk" % int(round(v / 1000.0))
	return "€%d" % v


func wage(pid: String) -> int:
	return int(contracts.get(pid, {}).get("wage", 0))


func contract_until(pid: String) -> int:
	return int(contracts.get(pid, {}).get("until", year + 1))


func wage_bill() -> int:
	var s := 0
	for pid in squad():
		s += wage(pid)
	return s


# ================================================================== matchdays
func next_fixture() -> int:
	return league.next_user_fixture() if not season_over else -1


func matchday() -> int:
	return mini(league.current_round(), league.rounds())


func is_available(pid: String) -> bool:
	return not injuries.has(pid)


## Moves injured players out of the XI / bench (best fit replaces them).
func cover_injuries() -> void:
	var t := db.team(club)
	var sq: Dictionary = t.get("squad", {})
	var f := Formation.create(str(t.get("formation", "4-3-3")))
	var xi: Array = sq.get("starting", [])
	for i in xi.size():
		if is_available(str(xi[i])):
			continue
		var best := ""
		var best_part := ""
		var bv := -999
		for part in ["bench", "reserves"]:
			for id in sq.get(part, []):
				if not is_available(str(id)):
					continue
				var v := db.fit(db.player(str(id)), f.role(i))
				if v > bv:
					bv = v
					best = str(id)
					best_part = part
		if best != "":
			db.swap(club, str(xi[i]), best)
	# Injured substitutes go to the reserves.
	var bench: Array = sq.get("bench", [])
	for id in bench.duplicate():
		if not is_available(str(id)):
			for rid in sq.get("reserves", []):
				if is_available(str(rid)):
					db.swap(club, str(id), str(rid))
					break


## Extra match config for the user's next fixture (match engine).
func match_config() -> Dictionary:
	var fi := next_fixture()
	if fi < 0:
		return {}
	cover_injuries()
	var f: Dictionary = league.fixtures[fi]
	var fit := {}
	for pid in squad():
		fit[pid] = float(fitness.get(pid, 1.0))
	return {"home_id": str(f["home"]), "away_id": str(f["away"]), "career": true, "tournament_fixture": fi,
		"human_team": 0 if str(f["home"]) == club else 1, "fitness": fit, "stadium": "home",
		"caption": "%s · Matchday %d · %s" % [league.name, int(f["round"]), date_text()]}


## Result of the user's match played in the engine (MatchSession.result_summary()).
func record_user_match(fi: int, res: Dictionary) -> void:
	league.record(fi, int(res["hg"]), int(res["ag"]), false, res.get("pens", []), res.get("scorers", []))
	_round_done(fi, res)


## SIMULATE: the user's fixture through the quick model; minutes are the XI
## for 90 and three substitutes for 25.
func simulate_user_match() -> Dictionary:
	var fi := next_fixture()
	if fi < 0:
		return {}
	cover_injuries()
	league.sim_fixture(db, fi, "user")
	var f: Dictionary = league.fixtures[fi]
	var minutes := {}
	var ratings := {}
	var rng := _rng(["sim", fi])
	for pid in db.squad_part(club, "starting"):
		minutes[str(pid)] = 90
	var bench: Array = db.squad_part(club, "bench").duplicate()
	for i in mini(3, bench.size()):
		if is_available(str(bench[i])):
			minutes[str(bench[i])] = 25
	for pid in minutes:
		ratings[pid] = clampf(6.6 + rng.randfn(0.0, 0.6), 4.5, 9.5)
	var res := {"hg": f["hg"], "ag": f["ag"], "pens": f["pens"], "scorers": f["scorers"], "minutes": minutes, "ratings": ratings, "simulated": true}
	_round_done(fi, res)
	return res


func _round_done(fi: int, res: Dictionary) -> void:
	var f: Dictionary = league.fixtures[fi]
	league.sim_other_fixtures(db, int(f["round"]))
	_after_matchday(fi, res)


func user_result(f: Dictionary) -> String:
	var mine := 0 if str(f["home"]) == club else 1
	var g := [int(f["hg"]), int(f["ag"])]
	if g[mine] > g[1 - mine]:
		return "W"
	return "D" if g[0] == g[1] else "L"


func _after_matchday(fi: int, res: Dictionary) -> void:
	var f: Dictionary = league.fixtures[fi]
	var md := int(f["round"])
	var rng := _rng(["md", md])
	var minutes: Dictionary = res.get("minutes", {})
	var ratings: Dictionary = res.get("ratings", {})
	var r_txt := user_result(f)
	results.append(r_txt)
	var mine := 0 if str(f["home"]) == club else 1
	# --- fitness loss and injuries (players who played)
	for pid in squad():
		var mins := int(minutes.get(pid, 0))
		if mins <= 0:
			continue
		var r := db.player(pid)
		var before := float(fitness.get(pid, 1.0))
		var drop := (mins / 90.0) * (0.30 - r.attr("stamina") / 99.0 * 0.14)
		fitness[pid] = clampf(before - drop, 0.2, 1.0)
		var risk := 0.018 * (mins / 90.0) * (1.0 + 2.5 * maxf(0.0, 0.85 - before) / 0.85)
		if not injuries.has(pid) and rng.randf() < risk:
			var inj := _pick_injury(rng)
			injuries[pid] = {"days": rng.randi_range(int(inj[1]), int(inj[2])), "type": str(inj[0])}
			_mail("Injury: %s" % r.display_name(), "%s picked up %s %s and will be out for about %d days." % [r.display_name(), "an" if str(inj[0]).left(1).to_lower() in ["a", "e", "i", "o", "u"] else "a", str(inj[0]).to_lower(), injuries[pid]["days"]], md)
	# --- a week of recovery
	for pid in squad():
		var r2 := db.player(pid)
		fitness[pid] = clampf(float(fitness.get(pid, 1.0)) + WEEK_DAYS * (0.022 + r2.attr("stamina") / 99.0 * 0.012), 0.2, 1.0)
		if injuries.has(pid):
			injuries[pid]["days"] = int(injuries[pid]["days"]) - WEEK_DAYS
			if int(injuries[pid]["days"]) <= 0:
				injuries.erase(pid)
				fitness[pid] = 0.8
				_mail("%s is fit again" % r2.display_name(), "%s has recovered and is available for selection." % r2.display_name(), md)
	# --- development (matchday growth for the user's players)
	for pid in squad():
		develop_week(db.player(pid), int(minutes.get(pid, 0)), float(ratings.get(pid, 6.5)), db.reference_date(), rng)
	# --- season statistics
	for pid in minutes:
		if int(minutes[pid]) <= 0:
			continue
		var s: Dictionary = stats.get(pid, {"apps": 0, "goals": 0, "assists": 0, "rating_sum": 0.0})
		s["apps"] += 1
		s["rating_sum"] += float(ratings.get(pid, 6.5))
		stats[pid] = s
	for g: Dictionary in f.get("scorers", []):
		if int(g.get("team", -1)) != mine:
			continue
		for role in [["id", "goals"], ["assist", "assists"]]:
			var gid := str(g.get(role[0], ""))
			if gid != "" and stats.has(gid):
				stats[gid][role[1]] += 1
	# --- money: gate receipts at home (30 % reaches the transfer budget)
	if mine == 0:
		var attendance := clampf(0.62 + 0.04 * _form_points() + rng.randf_range(-0.05, 0.05), 0.4, 1.0)
		var gate := int(stadium["capacity"] * attendance) * 25
		budget += _round_money(gate * 0.3)
	# --- board confidence
	var opp := str(f["away"] if mine == 0 else f["home"])
	var gap := db.team_rating(club) - db.team_rating(opp)
	match r_txt:
		"W": confidence += 4 if gap < 0 else 3
		"D": confidence += 1 if gap < 0 else -1
		"L": confidence -= 2 if gap < 0 else 4
	confidence = clampi(confidence, 0, 100)
	# --- transfer market: bids for our players while a window is open
	offers = offers.filter(func(o: Dictionary) -> bool: return int(o["expires"]) > md)
	if window_open(md + 1) and rng.randf() < 0.35:
		_incoming_offer(rng, md)
	_ai_squad_upkeep(rng)
	_check_achievements(f, mine)
	if league.is_finished():
		season_over = true
		_mail("The season is over", "Open END OF SEASON for the final table, awards and the board's verdict.", md)


func _form_points() -> int:
	var p := 0
	for r in results.slice(-5):
		p += 3 if r == "W" else (1 if r == "D" else 0)
	return p - 7


func _pick_injury(rng: RandomNumberGenerator) -> Array:
	var x := rng.randf()
	var acc := 0.0
	for inj in INJURIES:
		acc += float(inj[3])
		if x <= acc:
			return inj
	return INJURIES[0]


func _mail(title: String, text: String, md := -1) -> void:
	inbox.append({"season": season, "matchday": md if md >= 0 else matchday(), "title": title, "text": text})
	if inbox.size() > 60:
		inbox = inbox.slice(-60)


# ================================================================== development
## Weekly growth for young players / decline for veterans (user's club).
## Growth chance = 0.06 + 0.12·(minutes / 90) + 0.05·(rating − 6.5), only
## while overall < potential and age ≤ 24; decline chance 0.05 from age 31.
static func develop_week(r: PlayerRecord, minutes: int, rating: float, on_date: String, rng: RandomNumberGenerator) -> int:
	if r == null:
		return 0
	var age := r.age(on_date)
	if age <= 24 and r.overall < r.potential:
		var chance := 0.06 + 0.12 * (minutes / 90.0) + 0.05 * (rating - 6.5)
		if rng.randf() < chance:
			return adjust(r, 1, rng)
	elif age >= 31 and rng.randf() < 0.05:
		return adjust(r, -1, rng, true)
	return 0


## Season step for every player: points by age
## (≤21 +1..4, ≤24 0..3, ≤28 −1..1, ≤30 −2..0, ≤33 −3..−1, older −5..−2).
static func develop_season(r: PlayerRecord, on_date: String, rng: RandomNumberGenerator) -> int:
	var age := r.age(on_date)
	var pts := 0
	if age <= 21:
		pts = rng.randi_range(1, 4)
	elif age <= 24:
		pts = rng.randi_range(0, 3)
	elif age <= 28:
		pts = rng.randi_range(-1, 1)
	elif age <= 30:
		pts = rng.randi_range(-2, 0)
	elif age <= 33:
		pts = rng.randi_range(-3, -1)
	else:
		pts = rng.randi_range(-5, -2)
	if pts > 0:
		pts = mini(pts, maxi(0, r.potential - r.overall))
	return adjust(r, pts, rng, pts < 0) if pts != 0 else 0


## Changes the overall by about `points` by raising / lowering the attributes
## that count for the player's position (physical ones first when declining).
## Returns the actual change of the overall.
static func adjust(r: PlayerRecord, points: int, rng: RandomNumberGenerator, physical := false) -> int:
	var before := r.overall
	var w: Dictionary = PlayerRecord.OVERALL_WEIGHTS[PlayerRecord.position_group(r.primary_position())]
	var keys: Array = w.keys()
	if physical:
		keys = ["sprint_speed", "acceleration", "stamina", "agility"] + keys
	var step := 1 if points > 0 else -1
	var guard := 0
	while r.compute_overall() != before + points and guard < 200:
		guard += 1
		var k: String = keys[rng.randi() % keys.size()]
		r.attributes[k] = clampi(int(r.attributes.get(k, 50)) + step, 15, 99)
		if (step > 0 and r.compute_overall() > before + points) or (step < 0 and r.compute_overall() < before + points):
			r.attributes[k] = int(r.attributes[k]) - step
			break
	r.overall = r.compute_overall()
	r.potential = maxi(r.potential, r.overall)
	return r.overall - before


# ================================================================== transfers
## Two windows: pre-season (before matchday 1) and mid-season (the matchday
## after the halfway point).
func window_open(md := -1) -> bool:
	var m := md if md >= 0 else league.current_round()
	if season_over:
		return false
	var half := league.rounds() / 2
	return m <= 1 or m == half + 1


## Market: players at other clubs and free agents, filtered.
func market(position := "", max_fee := -1, min_overall := 0) -> Array:
	var out := []
	for pid in db.players:
		var r: PlayerRecord = db.players[pid]
		if r.club_id == club or r.overall < min_overall:
			continue
		if r.club_id != "" and str(db.team(r.club_id).get("kind", "club")) != "club":
			continue
		if position != "" and PlayerRecord.position_group(r.primary_position()) != position:
			continue
		var ask := asking_price(pid)
		if max_fee >= 0 and ask > max_fee:
			continue
		out.append(pid)
	out.sort_custom(func(a: String, b: String) -> bool: return db.player(a).overall > db.player(b).overall)
	return out


## Selling club's price: value × (1.15 + 0.45 XI / 0.2 bench) × (1 + 0.08 per
## contract year beyond the next); free agents cost nothing.
func asking_price(pid: String) -> int:
	var r := db.player(pid)
	if r == null or r.club_id == "":
		return 0
	var f := 1.15
	if db.squad_part(r.club_id, "starting").has(pid):
		f += 0.45
	elif db.squad_part(r.club_id, "bench").has(pid):
		f += 0.2
	var years := maxi(0, contract_until(pid) - year - 1)
	return _round_money(value(pid) * f * (1.0 + 0.08 * years))


## Bid for a player: {result: accepted | counter | rejected | refused | error, fee, text}.
func bid(pid: String, fee: int) -> Dictionary:
	var r := db.player(pid)
	if r == null or r.club_id == club:
		return {"result": "error", "text": "Unknown player."}
	if not window_open():
		return {"result": "error", "text": "The transfer window is closed."}
	if fee > budget:
		return {"result": "error", "text": "That is more than your transfer budget (%s)." % money(budget)}
	var b: Dictionary = bids.get(pid, {"attempts": 0, "counter": 0, "agreed_fee": -1})
	if r.club_id == "":
		b["agreed_fee"] = 0
		bids[pid] = b
		return {"result": "accepted", "fee": 0, "text": "%s is a free agent: agree a contract." % r.display_name()}
	if int(b["attempts"]) >= MAX_BIDS:
		return {"result": "refused", "text": "%s refuse to negotiate any further this window." % db.team(r.club_id).get("name", "")}
	if db.squad_ids(r.club_id).size() <= FootballDB.MIN_SQUAD:
		return {"result": "refused", "text": "%s cannot sell: their squad is too small." % db.team(r.club_id).get("name", "")}
	b["attempts"] = int(b["attempts"]) + 1
	var ask := asking_price(pid)
	var res := {}
	if fee >= ask or (int(b["counter"]) > 0 and fee >= int(b["counter"])):
		b["agreed_fee"] = fee
		res = {"result": "accepted", "fee": fee, "text": "%s accept %s. Now agree personal terms." % [db.team(r.club_id).get("name", ""), money(fee)]}
	elif fee >= int(ask * 0.85):
		b["counter"] = _round_money((fee + ask) / 2.0)
		res = {"result": "counter", "fee": int(b["counter"]), "text": "%s want %s." % [db.team(r.club_id).get("name", ""), money(int(b["counter"]))]}
	else:
		res = {"result": "rejected", "fee": ask, "text": "Rejected — well below their valuation."}
	bids[pid] = b
	return res


## Weekly wage the player asks for: 1.1 × his wage level (1.25 for a free agent
## of 30+, who wants security), at most 2 years from 33.
func wage_demand(pid: String) -> int:
	var r := db.player(pid)
	var f := 1.1
	if r != null and r.club_id == "" and r.age(db.reference_date()) >= 30:
		f = 1.25
	return int(round(wage_for(value(pid)) * f / 100.0)) * 100


func max_years(pid: String) -> int:
	var r := db.player(pid)
	return 2 if r != null and r.age(db.reference_date()) >= 33 else 5


## Completes a signing once the fee is agreed: {ok, text}.
func sign(pid: String, wage_offer: int, years: int) -> Dictionary:
	var r := db.player(pid)
	var b: Dictionary = bids.get(pid, {})
	if r == null or int(b.get("agreed_fee", -1)) < 0:
		return {"ok": false, "text": "Agree a fee with the club first."}
	var fee := int(b["agreed_fee"])
	if fee > budget:
		return {"ok": false, "text": "Not enough transfer funds."}
	if years < 1 or years > max_years(pid):
		return {"ok": false, "text": "Contract length must be 1–%d years." % max_years(pid)}
	var demand := wage_demand(pid)
	if wage_offer < demand:
		if wage_offer >= int(demand * 0.9):
			return {"ok": false, "text": "%s wants %s a week." % [r.display_name(), money(demand)]}
		return {"ok": false, "text": "%s turns the offer down." % r.display_name()}
	if wage_bill() + wage_offer > wage_budget:
		return {"ok": false, "text": "That would exceed your wage budget (%s/week)." % money(wage_budget)}
	var from := r.club_id
	var err := db.transfer(pid, club)
	if err != "":
		return {"ok": false, "text": "Transfer failed: %s." % err}
	budget -= fee
	contracts[pid] = {"wage": wage_offer, "until": year + years}
	fitness[pid] = 1.0
	start_overall[pid] = r.overall
	bids.erase(pid)
	if from != "":
		db.auto_pick(from)
	if fee >= 5000000:
		_award("record_signing")
	_mail("Signed: %s" % r.display_name(), "%s joins for %s on %s a week until %d." % [r.display_name(), money(fee) if fee > 0 else "free", money(wage_offer), year + years])
	return {"ok": true, "text": "%s signed!" % r.display_name()}


## Incoming bid from a computer club for one of the user's players.
func _incoming_offer(rng: RandomNumberGenerator, md: int) -> void:
	var mine: Array = squad()
	if mine.size() <= FootballDB.MIN_SQUAD + 1:
		return
	mine.sort_custom(func(a: String, b: String) -> bool: return value(a) > value(b))
	var pid: String = mine[rng.randi_range(0, mini(7, mine.size() - 1))]
	var buyers := db.clubs().filter(func(t: String) -> bool: return t != club and db.squad_ids(t).size() < FootballDB.MAX_SQUAD)
	if buyers.is_empty():
		return
	var buyer: String = buyers[rng.randi() % buyers.size()]
	var fee := _round_money(value(pid) * rng.randf_range(0.9, 1.4))
	offers.append({"player": pid, "club": buyer, "fee": fee, "expires": md + 2})
	_mail("Offer for %s" % db.player(pid).display_name(), "%s bid %s. Answer in TRANSFERS before matchday %d." % [db.team(buyer).get("name", ""), money(fee), md + 2], md)


func accept_offer(i: int) -> Dictionary:
	if i < 0 or i >= offers.size():
		return {"ok": false, "text": "No such offer."}
	var o: Dictionary = offers[i]
	var pid := str(o["player"])
	if squad().size() <= FootballDB.MIN_SQUAD:
		return {"ok": false, "text": "Your squad would be too small."}
	var err := db.transfer(pid, str(o["club"]))
	if err != "":
		return {"ok": false, "text": "Transfer failed: %s." % err}
	budget += int(o["fee"])
	db.auto_pick(str(o["club"]))
	offers.remove_at(i)
	injuries.erase(pid)
	var nm := db.player(pid).display_name()
	_mail("Sold: %s" % nm, "%s joins %s for %s." % [nm, db.team(str(o["club"])).get("name", ""), money(int(o["fee"]))])
	return {"ok": true, "text": "%s sold for %s." % [nm, money(int(o["fee"]))]}


func reject_offer(i: int) -> void:
	if i >= 0 and i < offers.size():
		offers.remove_at(i)


## Release: pays half of the remaining contract (52 weeks a year).
func release_cost(pid: String) -> int:
	return _round_money(wage(pid) * 52 * maxi(1, contract_until(pid) - year) * 0.5)


func release(pid: String) -> Dictionary:
	if not squad().has(pid):
		return {"ok": false, "text": "Not your player."}
	var cost := release_cost(pid)
	if cost > budget:
		return {"ok": false, "text": "Releasing costs %s — not enough funds." % money(cost)}
	var err := db.transfer(pid, "")
	if err != "":
		return {"ok": false, "text": "Cannot release: %s." % err}
	budget -= cost
	injuries.erase(pid)
	return {"ok": true, "text": "%s released (%s paid up)." % [db.player(pid).display_name(), money(cost)]}


## Contract renewal for one of the user's players.
func renew(pid: String, wage_offer: int, years: int) -> Dictionary:
	if not squad().has(pid):
		return {"ok": false, "text": "Not your player."}
	if years < 1 or years > max_years(pid):
		return {"ok": false, "text": "Contract length must be 1–%d years." % max_years(pid)}
	var demand := maxi(wage(pid), int(round(wage_for(value(pid)) * 1.05 / 100.0)) * 100)
	if wage_offer < demand:
		return {"ok": false, "text": "%s asks for %s a week." % [db.player(pid).display_name(), money(demand)]}
	if wage_bill() - wage(pid) + wage_offer > wage_budget:
		return {"ok": false, "text": "That would exceed your wage budget."}
	contracts[pid] = {"wage": wage_offer, "until": year + years}
	return {"ok": true, "text": "%s signs a new deal until %d." % [db.player(pid).display_name(), year + years]}


# ================================================================== youth
func _youth_intake(n: int) -> void:
	var rng := _rng(["youth"])
	var level := float(db.team_rating(club)) - 20.0
	for i in n:
		var r := _new_player(rng, ["GK", "CB", "LB", "RB", "CM", "AM", "RW", "LW", "ST", "DM"][rng.randi() % 10], level, 16 + rng.randi_range(0, 1))
		r.potential = clampi(r.overall + rng.randi_range(12, 28), r.overall, 92)
		var d := r.to_dict()
		d["_appearance"] = db.appearances.get(r.id, {})
		youth.append(d)
		db.players.erase(r.id)   # kept outside the database until promoted
		db.appearances.erase(r.id)
	if n > 0:
		_mail("Youth intake", "%d prospects joined the academy. Promote them in YOUTH." % n)


## Generated player (DBGenerator) of a given age.
func _new_player(rng: RandomNumberGenerator, pos: String, level: float, age: int) -> PlayerRecord:
	var used := {}
	for pid in db.players:
		used[(db.players[pid] as PlayerRecord).full_name()] = true
	var nid := [db.next_player_number()]
	var nat := str(db.team(club).get("nation", "abn"))
	var r := DBGenerator._make_player(rng, db, nid, used, nat, [pos], level)
	r.date_of_birth = "%04d-%02d-%02d" % [year - age - 1, rng.randi_range(9, 12), rng.randi_range(1, 28)]
	return r


func promote_youth(i: int) -> Dictionary:
	if i < 0 or i >= youth.size():
		return {"ok": false, "text": "No such prospect."}
	if squad().size() >= FootballDB.MAX_SQUAD:
		return {"ok": false, "text": "Your squad is full (%d)." % FootballDB.MAX_SQUAD}
	var r := PlayerRecord.from_dict(youth[i])
	r.id = "P%05d" % db.next_player_number()
	r.club_id = ""
	db.players[r.id] = r
	var ap: Dictionary = youth[i].get("_appearance", {})
	if not ap.is_empty():
		db.appearances[r.id] = ap
	var err := db.transfer(r.id, club)
	if err != "":
		db.players.erase(r.id)
		return {"ok": false, "text": err}
	youth.remove_at(i)
	contracts[r.id] = {"wage": 1500, "until": year + 3}
	fitness[r.id] = 1.0
	start_overall[r.id] = r.overall
	youth_ids[r.id] = season
	return {"ok": true, "text": "%s promoted to the first-team squad." % r.display_name()}


func release_youth(i: int) -> void:
	if i >= 0 and i < youth.size():
		youth.remove_at(i)


# ================================================================== club
func stadium_upgrade_cost() -> int:
	return 4000000 + 1000000 * int(stadium.get("level", 0))


func upgrade_stadium() -> Dictionary:
	var cost := stadium_upgrade_cost()
	if int(stadium["capacity"]) + STADIUM_STEP > STADIUM_MAX:
		return {"ok": false, "text": "The stadium cannot grow any further."}
	if cost > budget:
		return {"ok": false, "text": "An expansion costs %s." % money(cost)}
	budget -= cost
	stadium["capacity"] = int(stadium["capacity"]) + STADIUM_STEP
	stadium["level"] = int(stadium.get("level", 0)) + 1
	var sid := str(stadium.get("id", ""))
	if db.stadiums.has(sid):
		db.stadiums[sid]["capacity"] = stadium["capacity"]
	_award("stadium")
	return {"ok": true, "text": "New stand built: capacity %d." % int(stadium["capacity"])}


func _award(id: String) -> void:
	if achievements.has(id) or not ACHIEVEMENTS.has(id):
		return
	achievements[id] = {"season": season, "text": ACHIEVEMENTS[id]}
	_mail("Achievement: %s" % ACHIEVEMENTS[id], "Unlocked in season %d." % season)


func _check_achievements(f: Dictionary, mine: int) -> void:
	var g := [int(f["hg"]), int(f["ag"])]
	if results.has("W"):
		_award("first_win")
	if results.size() >= 3 and results.slice(-3) == ["W", "W", "W"]:
		_award("win_streak_3")
	if results.size() >= 5 and not results.slice(-5).has("L"):
		_award("unbeaten_5")
	if g[mine] - g[1 - mine] >= 4:
		_award("big_win")
	for pid in youth_ids:
		if stats.has(pid) and int(stats[pid]["apps"]) >= 1:
			_award("youth_debut")


# ================================================================== season end
## Final table, objectives, prize money, then the next season.
func end_season() -> Dictionary:
	if not league.is_finished():
		return {}
	var rows := league.table(db)
	var pos := 0
	for i in rows.size():
		if rows[i]["team"] == club:
			pos = i + 1
	var champion := league.champion(db)
	var boot := league.golden_boot(db)
	# objectives
	var met_all := true
	for o: Dictionary in objectives:
		match str(o["id"]):
			"league":
				o["met"] = pos <= int(o["target"])
			"youth":
				var best := 0
				for pid in stats:
					var r := db.player(str(pid))
					if r != null and r.age(db.reference_date()) <= 21:
						best = maxi(best, int(stats[pid]["apps"]))
				o["met"] = best >= int(o["target"])
		if not o["met"] and str(o["id"]) == "league":
			met_all = false
	confidence = clampi(confidence + (20 if met_all else -25), 0, 100)
	var prize := _round_money((rows.size() - pos + 1) * 600000.0 + (1500000.0 if met_all else 0.0))
	budget += prize
	if champion == club:
		_award("champions")
	if not boot.is_empty() and str(boot.get("team", "")) == club:
		_award("golden_boot")
	var summary := {"season": season, "year": year, "position": pos, "teams": rows.size(), "champion": champion,
		"objectives": objectives.duplicate(true), "prize": prize, "confidence": confidence,
		"top_scorer": boot.duplicate(), "development": _development_report(), "departures": [], "retired": []}
	history.append({"season": season, "year": year, "position": pos, "champion": champion, "objective": met_all,
		"top_scorer": str(boot.get("name", "")), "budget": budget})
	if confidence < 15:
		sacked = true
		summary["sacked"] = true
		_mail("Dismissed", "The board has lost confidence and relieved you of your duties.")
		last_summary = summary
		return summary
	if season >= 3:
		_award("seasons_3")
	_season_rollover(summary)
	last_summary = summary
	return summary


func _development_report() -> Array:
	var out := []
	for pid in squad():
		var r := db.player(pid)
		var d := r.overall - int(start_overall.get(pid, r.overall))
		if d != 0:
			out.append({"name": r.display_name(), "change": d, "overall": r.overall})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["change"] > b["change"])
	return out


func _season_rollover(summary: Dictionary) -> void:
	var rng := _rng(["rollover"])
	year += 1
	season += 1
	db.meta["reference_date"] = "%d-08-01" % year
	# Every player a year older: development, decline, retirement.
	var ids := db.players.keys()
	ids.sort()
	for pid in ids:
		var r: PlayerRecord = db.players[pid]
		develop_season(r, db.reference_date(), rng)
		var age := r.age(db.reference_date())
		var p_retire := 0.0 if age < 34 else (0.25 if age == 34 else (0.45 if age == 35 else 0.7))
		if p_retire > 0.0 and rng.randf() < p_retire:
			var from := r.club_id
			if from == "" or db.squad_ids(from).size() > FootballDB.MIN_SQUAD:
				if from != "":
					db.transfer(pid, "")
				if from == club:
					summary["retired"].append(r.display_name())
				db.players.erase(pid)
				db.appearances.erase(pid)
				contracts.erase(pid)
				_remove_from_teams(str(pid))
	# Contracts that ran out: free agents (user club keeps the minimum squad).
	for pid in db.players.keys():
		var r2: PlayerRecord = db.players[pid]
		if r2.club_id == "" or contract_until(pid) > year:
			continue
		if str(db.team(r2.club_id).get("kind", "club")) != "club":
			continue
		if r2.club_id == club:
			if squad().size() > FootballDB.MIN_SQUAD:
				summary["departures"].append(r2.display_name())
				db.transfer(pid, "")
				contracts[pid] = {"wage": wage_for(value(pid)), "until": year + 1}
			else:
				contracts[pid]["until"] = year + 1
		elif rng.randf() < 0.5 and db.squad_ids(r2.club_id).size() > FootballDB.MIN_SQUAD + 2:
			db.transfer(pid, "")
			contracts[pid] = {"wage": wage_for(value(pid)), "until": year + 1}
		else:
			contracts[pid]["until"] = year + rng.randi_range(1, 3)
	_ai_squad_upkeep(rng)
	if not summary["departures"].is_empty():
		_mail("Contracts expired", "Left the club: %s." % ", ".join(summary["departures"]))
	for pid in squad():
		if not contracts.has(pid):
			contracts[pid] = {"wage": wage_for(value(pid)), "until": year + 2}
	injuries.clear()
	_start_season(false)
	_youth_intake(3)
	_mail("Season %s" % date_text(), "New objectives are set. Prize money: %s. Transfer funds: %s." % [money(int(summary["prize"])), money(budget)])


func _remove_from_teams(pid: String) -> void:
	for tid in db.teams:
		var sq: Dictionary = db.teams[tid].get("squad", {})
		var was := false
		for part in ["starting", "bench", "reserves"]:
			if (sq.get(part, []) as Array).has(pid):
				(sq[part] as Array).erase(pid)
				was = true
		if was:
			db.auto_pick(str(tid))


## Computer clubs keep at least 18 players (best free agents, else a youth player).
func _ai_squad_upkeep(rng: RandomNumberGenerator) -> void:
	for tid in db.clubs():
		if tid == club:
			continue
		var guard := 0
		while db.squad_ids(tid).size() < FootballDB.MIN_SQUAD + 2 and guard < 10:
			guard += 1
			var fa := db.free_agents()
			fa.sort_custom(func(a: String, b: String) -> bool: return db.player(a).overall > db.player(b).overall)
			if not fa.is_empty() and rng.randf() < 0.8:
				db.transfer(str(fa[0]), tid)
				contracts[str(fa[0])] = {"wage": wage_for(value(str(fa[0]))), "until": year + 2}
			else:
				var lvl := float(db.team_rating(tid)) - 8.0
				var r := _new_player(rng, ["CB", "CM", "ST", "GK", "RB", "LW"][rng.randi() % 6], lvl, 19)
				db.transfer(r.id, tid)
				contracts[r.id] = {"wage": wage_for(value(r.id)), "until": year + 3}
		# A full starting XI needs a goalkeeper.
		var keepers := 0
		for pid in db.squad_ids(tid):
			if db.player(pid).is_keeper():
				keepers += 1
		if keepers == 0:
			var gk := _new_player(rng, "GK", float(db.team_rating(tid)) - 6.0, 22)
			db.transfer(gk.id, tid)
			contracts[gk.id] = {"wage": wage_for(value(gk.id)), "until": year + 2}
		db.auto_pick(tid)


# ================================================================== persistence
func label() -> String:
	return "%s · %s · Season %d (%s) · %s" % [manager, club_name(), season, date_text(),
		"season over" if season_over else "matchday %d" % matchday()]


func to_dict() -> Dictionary:
	return {"version": VERSION, "db": db.to_data(), "club": club, "manager": manager, "season": season, "year": year,
		"league_id": league_id, "league": league.to_dict(), "seed": seed_value, "budget": budget, "wage_budget": wage_budget,
		"confidence": confidence, "contracts": contracts, "fitness": fitness, "injuries": injuries, "stats": stats,
		"start_overall": start_overall, "objectives": objectives, "achievements": achievements, "history": history,
		"inbox": inbox, "offers": offers, "bids": bids, "youth": youth, "youth_ids": youth_ids, "results": results,
		"stadium": stadium, "season_over": season_over, "sacked": sacked, "last_summary": last_summary}


static func from_dict(d: Dictionary) -> Career:
	var src := SaveStore.migrate("career", d)
	if src.is_empty() or not src.has("db"):
		return null
	var c := Career.new()
	c.db = FootballDB.from_data(src["db"])
	c.club = str(src.get("club", ""))
	c.manager = str(src.get("manager", "Manager"))
	c.season = int(src.get("season", 1))
	c.year = int(src.get("year", 2026))
	c.league_id = str(src.get("league_id", ""))
	c.league = Tournament.from_dict(src.get("league", {}))
	c.league.db_ref = c.db
	c.seed_value = int(src.get("seed", 27))
	c.budget = int(src.get("budget", 0))
	c.wage_budget = int(src.get("wage_budget", 0))
	c.confidence = int(src.get("confidence", 60))
	for pid in src.get("contracts", {}):
		var ct: Dictionary = src["contracts"][pid]
		c.contracts[str(pid)] = {"wage": int(ct.get("wage", 0)), "until": int(ct.get("until", c.year + 1))}
	for pid in src.get("fitness", {}):
		c.fitness[str(pid)] = float(src["fitness"][pid])
	for pid in src.get("injuries", {}):
		var inj: Dictionary = src["injuries"][pid]
		c.injuries[str(pid)] = {"days": int(inj.get("days", 0)), "type": str(inj.get("type", ""))}
	for pid in src.get("stats", {}):
		var s: Dictionary = src["stats"][pid]
		c.stats[str(pid)] = {"apps": int(s.get("apps", 0)), "goals": int(s.get("goals", 0)), "assists": int(s.get("assists", 0)),
			"rating_sum": float(s.get("rating_sum", 0.0))}
	for pid in src.get("start_overall", {}):
		c.start_overall[str(pid)] = int(src["start_overall"][pid])
	c.objectives = src.get("objectives", [])
	for o: Dictionary in c.objectives:
		o["target"] = int(o.get("target", 0))
	c.achievements = src.get("achievements", {})
	for a: Dictionary in c.achievements.values():
		a["season"] = int(a.get("season", 1))
	c.history = src.get("history", [])
	c.inbox = src.get("inbox", [])
	c.offers = []
	for o: Dictionary in src.get("offers", []):
		c.offers.append({"player": str(o["player"]), "club": str(o["club"]), "fee": int(o["fee"]), "expires": int(o["expires"])})
	for pid in src.get("bids", {}):
		var b: Dictionary = src["bids"][pid]
		c.bids[str(pid)] = {"attempts": int(b.get("attempts", 0)), "counter": int(b.get("counter", 0)), "agreed_fee": int(b.get("agreed_fee", -1))}
	c.youth = src.get("youth", [])
	for pid in src.get("youth_ids", {}):
		c.youth_ids[str(pid)] = int(src["youth_ids"][pid])
	c.results = (src.get("results", []) as Array).map(func(x: Variant) -> String: return str(x))
	var st: Dictionary = src.get("stadium", {})
	c.stadium = {"id": str(st.get("id", "")), "name": str(st.get("name", "")), "capacity": int(st.get("capacity", 20000)),
		"style": str(st.get("style", "english")), "level": int(st.get("level", 0))}
	c.season_over = bool(src.get("season_over", false))
	c.sacked = bool(src.get("sacked", false))
	c.last_summary = src.get("last_summary", {})
	return c


func save_slot(n := 0) -> Error:
	return SaveStore.write(SaveStore.slot_name("career", n), "career", label(), to_dict())


static func load_slot(n := 0) -> Career:
	var r := SaveStore.read(SaveStore.slot_name("career", n))
	if not r.get("ok", false):
		return null
	return from_dict(r["payload"])
