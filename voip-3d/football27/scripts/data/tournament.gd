class_name Tournament
extends RefCounted
## A competition on the football database. Formats:
##   league    — round-robin (circle method), single or home-and-away;
##   groups    — round-robin groups, the best `advance` of each go into a
##               knock-out bracket (one group = league + final);
##   knockout  — single-match cup; teams that do not fit a power-of-two
##               bracket get first-round byes (highest rated first).
## Knock-out ties level after 90 minutes go to penalties (no extra time).
## The user's matches are played in the match engine; every other fixture is
## decided by `quick_sim` (documented below), with goalscorers / assists drawn
## from the starting XI so player statistics and the golden boot work for all
## matches. Saved through SaveStore (payload version 2).

const PATH := "user://tournament.json"   # legacy single file (tests, import)
const POINTS_WIN := 3
const POINTS_DRAW := 1
const FORMATS := ["league", "groups", "knockout"]

var comp_id := ""
var name := ""
var season := ""
var teams: Array = []          # team ids
var user_team := ""
var double_round := false
var seed_value := 0
var format := "league"
var groups: Array = []         # Array of team-id arrays
var advance := 2               # per group into the knock-out stage
## {round, home, away, hg, ag, played, user, sim, stage, group, tie, pens, scorers}
##   stage: "league" | "group" | "ko"; pens: [] or [home, away];
##   scorers: [{team: 0 home / 1 away, id, assist}]
var fixtures: Array = []
## Set once the trophy ceremony has been shown.
var ceremony_done := false
## Database the tournament was created on (group tables for qualification).
var db_ref: FootballDB = null


static func create(db: FootballDB, competition: String, user: String, double := false, seed := 27, fmt := "league", group_count := 0) -> Tournament:
	var t := Tournament.new()
	t.db_ref = db
	var c: Dictionary = db.competitions.get(competition, {})
	t.comp_id = competition
	t.name = str(c.get("name", competition))
	t.season = str(c.get("season", ""))
	for id in c.get("teams", []):
		if db.teams.has(str(id)):
			t.teams.append(str(id))
	t.user_team = user if user in t.teams else (t.teams[0] if not t.teams.is_empty() else "")
	t.double_round = double
	t.seed_value = seed
	t.format = fmt if fmt in FORMATS else "league"
	if t.format == "groups" and t.teams.size() < 3:
		t.format = "knockout"
	match t.format:
		"league":
			t.groups = [t.teams.duplicate()]
			t._build_round_robin(t.groups[0], 0, "league", 0)
		"groups":
			t._draw_groups(db, group_count)
			for g in t.groups.size():
				t._build_round_robin(t.groups[g], g, "group", 0)
		"knockout":
			t.groups = []
			t._build_bracket(db, t._seeded(db, t.teams), 1)
	return t


## Suggested number of groups: groups of 3–4, so the qualifiers (2 each)
## make a power-of-two bracket.
static func default_groups(n: int) -> int:
	if n <= 5:
		return 1
	if n <= 8:
		return 2
	return 4 if n >= 12 else 2


func _draw_groups(db: FootballDB, count: int) -> void:
	var g := count if count > 0 else default_groups(teams.size())
	g = clampi(g, 1, maxi(1, teams.size() / 3))
	# Seeded pots: strongest teams spread over the groups (snake order).
	var seeded := _seeded(db, teams)
	groups = []
	for i in g:
		groups.append([])
	var rng := _rng(["draw"])
	var pot_start := 0
	while pot_start < seeded.size():
		var pot := seeded.slice(pot_start, pot_start + g)
		_shuffle(pot, rng)
		for i in pot.size():
			(groups[i] as Array).append(pot[i])
		pot_start += g
	advance = 2


func _seeded(db: FootballDB, ids: Array) -> Array:
	var s := ids.duplicate()
	s.sort_custom(func(a: String, b: String) -> bool:
		var ra := db.team_rating(a)
		var rb := db.team_rating(b)
		return ra > rb if ra != rb else a < b)
	return s


func _rng(extra: Array) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([seed_value] + extra)
	return rng


static func _shuffle(arr: Array, rng: RandomNumberGenerator) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp: Variant = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp


## Circle method: every team plays every other once per cycle, one match per round.
func _build_round_robin(ids_in: Array, group: int, stage: String, round_offset: int) -> void:
	var ids := ids_in.duplicate()
	_shuffle(ids, _rng(["rr", group]) if stage != "league" else _legacy_rng())
	if ids.size() % 2 == 1:
		ids.append("")   # bye
	var n := ids.size()
	var rounds_n := n - 1
	var arr := ids.duplicate()
	var first: Array = []
	for r in rounds_n:
		for k in n / 2:
			var a: String = arr[k]
			var b: String = arr[n - 1 - k]
			if a == "" or b == "":
				continue
			var home_first := (r + k) % 2 == 0
			first.append(_add(round_offset + r + 1, a if home_first else b, b if home_first else a, stage, group))
		arr.insert(1, arr.pop_back())   # rotate all but the first
	if double_round:
		for f: Dictionary in first:
			_add(int(f["round"]) + rounds_n, str(f["away"]), str(f["home"]), stage, group)


## Version-1 draw order (league): kept so existing seeds give the same fixtures.
func _legacy_rng() -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	return rng


func _add(rnd: int, h: String, a: String, stage := "league", group := 0, tie := "") -> Dictionary:
	var f := {"round": rnd, "home": h, "away": a, "hg": 0, "ag": 0, "played": false,
		"user": h == user_team or a == user_team, "sim": false, "stage": stage, "group": group,
		"tie": tie, "pens": [], "scorers": []}
	fixtures.append(f)
	return f


## Knock-out round from `entrants` (best first). Pairs best v worst; when the
## count is not a power of two the best teams skip this round (byes).
func _build_bracket(_db: FootballDB, entrants: Array, rnd: int) -> void:
	var n := entrants.size()
	if n < 2:
		return
	var size := 1
	while size < n:
		size *= 2
	var byes := size - n
	var playing := entrants.slice(byes)
	var tie := round_name(playing.size() if byes == 0 else size)
	var half := playing.size() / 2
	for i in half:
		var a: String = playing[i]
		var b: String = playing[playing.size() - 1 - i]
		_add(rnd, a, b, "ko", -1, tie)
	if byes > 0:
		set_meta("byes_%d" % rnd, entrants.slice(0, byes))


static func round_name(teams_in_round: int) -> String:
	match teams_in_round:
		2: return "Final"
		4: return "Semi-final"
		8: return "Quarter-final"
		16: return "Round of 16"
	return "Round of %d" % teams_in_round


# ------------------------------------------------------------------ queries
func rounds() -> int:
	var m := 0
	for f in fixtures:
		m = maxi(m, int(f["round"]))
	return m


func current_round() -> int:
	for f in fixtures:
		if not f["played"]:
			return int(f["round"])
	return rounds() + 1


func is_finished() -> bool:
	if format == "league":
		return current_round() > rounds()
	var fin := _final()
	return not fin.is_empty() and bool(fin["played"])


func _final() -> Dictionary:
	for f in fixtures:
		if f["stage"] == "ko" and f["tie"] == "Final":
			return f
	return {}


## Label of a round for the hub ("Matchday 3", "Group stage · Matchday 2", "Semi-final").
func round_label(rnd: int) -> String:
	for f in fixtures:
		if int(f["round"]) == rnd:
			if f["stage"] == "ko":
				return str(f["tie"])
			return ("Group stage · Matchday %d" if format == "groups" else "Matchday %d") % rnd
	return "Round %d" % rnd


func stage_text() -> String:
	if is_finished():
		return "FINISHED"
	var r := current_round()
	var lab := round_label(r)
	if format == "league":
		return "MATCHDAY %d / %d" % [r, rounds()]
	return lab.to_upper()


## Index of the user's next unplayed fixture, or -1.
func next_user_fixture() -> int:
	for i in fixtures.size():
		var f: Dictionary = fixtures[i]
		if f["user"] and not f["played"]:
			return i
	return -1


## True when the user's team can still win the competition.
func user_alive() -> bool:
	if format == "league":
		return not is_finished()
	if not _group_stage_done():
		return true
	for f in fixtures:
		if f["stage"] == "ko" and f["user"]:
			if not f["played"]:
				return true
			if winner_of(f) != user_team:
				return false
	if user_has_bye():
		return true
	return _qualified().has(user_team) or not _ko_started()


## True when the user's team skips the current knock-out round (a bye).
func user_has_bye() -> bool:
	var key := "byes_%d" % current_round()
	return has_meta(key) and (get_meta(key) as Array).has(user_team)


func _ko_started() -> bool:
	for f in fixtures:
		if f["stage"] == "ko":
			return true
	return false


func is_knockout_fixture(index: int) -> bool:
	return str(fixtures[index].get("stage", "")) == "ko"


func record(index: int, hg: int, ag: int, simulated := false, pens: Array = [], scorers: Array = []) -> void:
	var f: Dictionary = fixtures[index]
	f["hg"] = hg
	f["ag"] = ag
	f["played"] = true
	f["sim"] = simulated
	f["pens"] = pens.duplicate()
	f["scorers"] = scorers.duplicate(true)
	_advance_stage()


## Team id that went through (knock-out) or won (else "" for a draw).
func winner_of(f: Dictionary) -> String:
	if not f["played"]:
		return ""
	if int(f["hg"]) != int(f["ag"]):
		return str(f["home"]) if int(f["hg"]) > int(f["ag"]) else str(f["away"])
	var p: Array = f.get("pens", [])
	if p.size() == 2 and int(p[0]) != int(p[1]):
		return str(f["home"]) if int(p[0]) > int(p[1]) else str(f["away"])
	return ""


func _group_stage_done() -> bool:
	for f in fixtures:
		if f["stage"] != "ko" and not f["played"]:
			return false
	return true


## Qualifiers in bracket order: group winners and runners-up crossed over
## (A1 v B2, B1 v A2, ...); with one group: 1st v 2nd.
func _qualified() -> Array:
	if format != "groups" or groups.is_empty():
		return []
	var db := db_ref if db_ref != null else FootballDB.shared()
	var firsts := []
	var seconds := []
	for g in groups.size():
		var rows := table(db, g)
		for k in mini(advance, rows.size()):
			(firsts if k == 0 else seconds).append(str(rows[k]["team"]))
	return firsts + seconds


func _advance_stage() -> void:
	if format == "league":
		return
	if format == "groups" and not _ko_started():
		if not _group_stage_done():
			return
		var q := _qualified()
		var start := rounds() + 1
		if q.size() == 2:
			_add(start, q[0], q[1], "ko", -1, "Final")
			return
		# Cross-over pairs: first of group i v second of group i+1.
		var g := groups.size()
		var pairs := []
		for i in g:
			pairs.append([q[i], q[g + (i + 1) % g]])
		var tie := round_name(pairs.size() * 2)
		for pr in pairs:
			_add(start, pr[0], pr[1], "ko", -1, tie)
		return
	# Next knock-out round once the current one is complete.
	var last := 0
	for f in fixtures:
		if f["stage"] == "ko":
			last = maxi(last, int(f["round"]))
	if last == 0:
		return
	var winners := []
	for f in fixtures:
		if f["stage"] == "ko" and int(f["round"]) == last:
			if not f["played"]:
				return
			winners.append(winner_of(f))
	if has_meta("byes_%d" % last):
		winners = (get_meta("byes_%d" % last) as Array) + winners
	if winners.size() < 2:
		return
	var tie := round_name(winners.size())
	var half := winners.size() / 2
	for i in half:
		_add(last + 1, winners[i], winners[winners.size() - 1 - i], "ko", -1, tie)


## Plays every unplayed non-user fixture up to and including `up_to_round`.
func sim_other_fixtures(db: FootballDB, up_to_round: int) -> void:
	var i := 0
	while i < fixtures.size():
		var f: Dictionary = fixtures[i]
		if not f["played"] and not f["user"] and int(f["round"]) <= up_to_round:
			sim_fixture(db, i)
		i += 1


## Quick-sims one fixture (computer or the user's SIMULATE button).
func sim_fixture(db: FootballDB, index: int, salt := "") -> void:
	var f: Dictionary = fixtures[index]
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([seed_value, index, f["home"], f["away"]] + ([salt] if salt != "" else []))
	var res := quick_sim(db, str(f["home"]), str(f["away"]), rng)
	var pens: Array = []
	if f["stage"] == "ko" and res[0] == res[1]:
		var so := PenaltyShootout.simulate(db, str(f["home"]), str(f["away"]), rng)
		pens = so.score()
	var sc := []
	for side in 2:
		for g in int(res[side]):
			sc.append(scorer_for(db, str(f["home"] if side == 0 else f["away"]), side, rng))
	record(index, res[0], res[1], true, pens, sc)


## Quick result model for computer fixtures (documented in DEVELOPMENT_PROGRESS /
## TECHNICAL_ARCHITECTURE): each side's expected goals
##   λ = 1.3 × exp((R_self − R_other) / 14) × (1.1 home | 0.9 away)
## with R = starting-XI average overall; goals ~ Poisson(λ), capped at 7.
static func quick_sim(db: FootballDB, home: String, away: String, rng: RandomNumberGenerator) -> Array:
	var rh := float(db.team_rating(home))
	var ra := float(db.team_rating(away))
	var lh := 1.3 * exp((rh - ra) / 14.0) * 1.1
	var la := 1.3 * exp((ra - rh) / 14.0) * 0.9
	return [mini(_poisson(lh, rng), 7), mini(_poisson(la, rng), 7)]


static func _poisson(lam: float, rng: RandomNumberGenerator) -> int:
	var l := exp(-lam)
	var k := 0
	var p := 1.0
	while true:
		p *= rng.randf()
		if p <= l:
			return k
		k += 1
	return k


## Goal credited in a simulated match: scorer weighted by finishing² and
## position (ST 1.0, W 0.7, AM 0.55, CM 0.25, DM/CB 0.12, FB 0.1, GK 0);
## 70 % of goals get an assist weighted by passing + crossing and position.
const SCORE_POS := {"ST": 1.0, "W": 0.7, "AM": 0.55, "WM": 0.45, "CM": 0.25, "DM": 0.12, "CB": 0.12, "FB": 0.1, "GK": 0.0}
const ASSIST_POS := {"ST": 0.5, "W": 1.0, "AM": 1.0, "WM": 0.9, "CM": 0.8, "DM": 0.4, "CB": 0.15, "FB": 0.55, "GK": 0.02}


static func scorer_for(db: FootballDB, team_id: String, side: int, rng: RandomNumberGenerator) -> Dictionary:
	var xi: Array = db.squad_part(team_id, "starting")
	var scorer := _weighted(db, xi, rng, func(r: PlayerRecord) -> float:
		return pow(r.attr("finishing") / 99.0, 2.0) * float(SCORE_POS.get(PlayerRecord.position_group(r.primary_position()), 0.2)), "")
	var assist := ""
	if rng.randf() < 0.7:
		assist = _weighted(db, xi, rng, func(r: PlayerRecord) -> float:
			return (r.attr("short_passing") + r.attr("crossing")) / 198.0 * float(ASSIST_POS.get(PlayerRecord.position_group(r.primary_position()), 0.3)), scorer)
	return {"team": side, "id": scorer, "assist": assist}


static func _weighted(db: FootballDB, ids: Array, rng: RandomNumberGenerator, w: Callable, exclude: String) -> String:
	var total := 0.0
	var ws := []
	for id in ids:
		var r := db.player(str(id))
		var v: float = 0.0 if (r == null or str(id) == exclude) else maxf(float(w.call(r)), 0.0)
		ws.append(v)
		total += v
	if total <= 0.0:
		return ""
	var pick := rng.randf() * total
	for i in ids.size():
		pick -= float(ws[i])
		if pick <= 0.0:
			return str(ids[i])
	return str(ids[-1])


## Sorted table rows: {team, p, w, d, l, gf, ga, gd, pts}. Ties: points,
## goal difference, goals scored, head-to-head points, then name.
## `group` = -1 for every non-knock-out fixture.
func table(db: FootballDB, group := -1) -> Array:
	var ids: Array = teams if group < 0 or group >= groups.size() else groups[group]
	var rows := {}
	for id in ids:
		rows[id] = {"team": id, "p": 0, "w": 0, "d": 0, "l": 0, "gf": 0, "ga": 0, "gd": 0, "pts": 0}
	for f in fixtures:
		if not f["played"] or f["stage"] == "ko" or (group >= 0 and int(f["group"]) != group):
			continue
		if not rows.has(f["home"]) or not rows.has(f["away"]):
			continue
		var h: Dictionary = rows[f["home"]]
		var a: Dictionary = rows[f["away"]]
		var hg: int = f["hg"]
		var ag: int = f["ag"]
		for pair in [[h, hg, ag], [a, ag, hg]]:
			var r: Dictionary = pair[0]
			r["p"] += 1
			r["gf"] += pair[1]
			r["ga"] += pair[2]
			r["gd"] = r["gf"] - r["ga"]
			if pair[1] > pair[2]:
				r["w"] += 1
				r["pts"] += POINTS_WIN
			elif pair[1] == pair[2]:
				r["d"] += 1
				r["pts"] += POINTS_DRAW
			else:
				r["l"] += 1
	var out := rows.values()
	out.sort_custom(func(x: Dictionary, y: Dictionary) -> bool:
		if x["pts"] != y["pts"]:
			return x["pts"] > y["pts"]
		if x["gd"] != y["gd"]:
			return x["gd"] > y["gd"]
		if x["gf"] != y["gf"]:
			return x["gf"] > y["gf"]
		var hh := _head_to_head(str(x["team"]), str(y["team"]))
		if hh != 0:
			return hh > 0
		return str(db.team(str(x["team"])).get("name", "")) < str(db.team(str(y["team"])).get("name", "")))
	return out


## Points of `a` minus points of `b` in their league / group meetings.
func _head_to_head(a: String, b: String) -> int:
	var d := 0
	for f in fixtures:
		if not f["played"] or f["stage"] == "ko":
			continue
		var ha: bool = f["home"] == a and f["away"] == b
		var hb: bool = f["home"] == b and f["away"] == a
		if not ha and not hb:
			continue
		var ga: int = int(f["hg"]) if ha else int(f["ag"])
		var gb: int = int(f["ag"]) if ha else int(f["hg"])
		if ga > gb:
			d += POINTS_WIN
		elif gb > ga:
			d -= POINTS_WIN
	return d


func champion(db: FootballDB) -> String:
	if not is_finished():
		return ""
	if format != "league":
		return winner_of(_final())
	var t := table(db)
	return str(t[0]["team"]) if not t.is_empty() else ""


## Final position / exit of a team ("Champions", "2nd", "Semi-final", "Group stage").
func finish_text(db: FootballDB, team: String) -> String:
	if champion(db) == team:
		return "Champions"
	if format == "league":
		var rows := table(db)
		for i in rows.size():
			if rows[i]["team"] == team:
				return _ordinal(i + 1)
		return ""
	var best := "Group stage" if format == "groups" else ""
	for f in fixtures:
		if f["stage"] == "ko" and (f["home"] == team or f["away"] == team):
			best = "Runners-up" if f["tie"] == "Final" else str(f["tie"])
	return best


static func _ordinal(n: int) -> String:
	var suf := "th"
	if n % 100 < 11 or n % 100 > 13:
		suf = ["th", "st", "nd", "rd", "th", "th", "th", "th", "th", "th"][n % 10]
	return "%d%s" % [n, suf]


## Player statistics over every played fixture: [{id, team, goals, assists, apps}]
## sorted for `key` ("goals" = golden boot order: goals, then assists, then name).
func player_stats(db: FootballDB, key := "goals") -> Array:
	var by := {}
	for f in fixtures:
		if not f["played"]:
			continue
		for s: Dictionary in f.get("scorers", []):
			var tid := str(f["home"] if int(s.get("team", 0)) == 0 else f["away"])
			for role in ["id", "assist"]:
				var pid := str(s.get(role, ""))
				if pid == "":
					continue
				if not by.has(pid):
					var r := db.player(pid)
					by[pid] = {"id": pid, "team": tid, "name": r.display_name() if r != null else pid, "goals": 0, "assists": 0}
				by[pid]["goals" if role == "id" else "assists"] += 1
	var out := by.values()
	var other := "assists" if key == "goals" else "goals"
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a[key] != b[key]:
			return a[key] > b[key]
		if a[other] != b[other]:
			return a[other] > b[other]
		return str(a["name"]) < str(b["name"]))
	return out.filter(func(x: Dictionary) -> bool: return int(x[key]) > 0)


func golden_boot(db: FootballDB) -> Dictionary:
	var s := player_stats(db, "goals")
	return s[0] if not s.is_empty() else {}


# ------------------------------------------------------------------ persistence
func to_dict() -> Dictionary:
	var byes := {}
	for m in get_meta_list():
		if str(m).begins_with("byes_"):
			byes[str(m)] = get_meta(m)
	return {"comp_id": comp_id, "name": name, "season": season, "teams": teams, "user_team": user_team,
		"double_round": double_round, "seed": seed_value, "format": format, "groups": groups, "advance": advance,
		"fixtures": fixtures, "byes": byes, "ceremony_done": ceremony_done, "version": 2}


static func from_dict(d: Dictionary) -> Tournament:
	var t := Tournament.new()
	var src := SaveStore.migrate("tournament", d)
	if src.is_empty():
		return t
	t.comp_id = str(src.get("comp_id", ""))
	t.name = str(src.get("name", ""))
	t.season = str(src.get("season", ""))
	t.teams = (src.get("teams", []) as Array).map(func(x: Variant) -> String: return str(x))
	t.user_team = str(src.get("user_team", ""))
	t.double_round = bool(src.get("double_round", false))
	t.seed_value = int(src.get("seed", 0))
	t.format = str(src.get("format", "league"))
	t.advance = int(src.get("advance", 2))
	t.ceremony_done = bool(src.get("ceremony_done", false))
	for g in src.get("groups", [t.teams]):
		t.groups.append((g as Array).map(func(x: Variant) -> String: return str(x)))
	for f in src.get("fixtures", []):
		var fx: Dictionary = f
		var sc := []
		for s: Dictionary in fx.get("scorers", []):
			sc.append({"team": int(s.get("team", 0)), "id": str(s.get("id", "")), "assist": str(s.get("assist", ""))})
		t.fixtures.append({"round": int(fx["round"]), "home": str(fx["home"]), "away": str(fx["away"]),
			"hg": int(fx["hg"]), "ag": int(fx["ag"]), "played": bool(fx["played"]), "user": bool(fx["user"]),
			"sim": bool(fx.get("sim", false)), "stage": str(fx.get("stage", "league")), "group": int(fx.get("group", 0)),
			"tie": str(fx.get("tie", "")), "pens": (fx.get("pens", []) as Array).map(func(x: Variant) -> int: return int(x)), "scorers": sc})
	var byes: Dictionary = src.get("byes", {})
	for k in byes:
		t.set_meta(str(k), (byes[k] as Array).map(func(x: Variant) -> String: return str(x)))
	return t


func label() -> String:
	return "%s · %s · %s" % [name, FootballDB.shared().team(user_team).get("name", user_team), stage_text().capitalize()]


## Writes the tournament to a save slot (autosave = slot 0).
func save_slot(n := 0) -> Error:
	return SaveStore.write(SaveStore.slot_name("tournament", n), "tournament", label(), to_dict())


static func load_slot(n := 0) -> Tournament:
	var r := SaveStore.read(SaveStore.slot_name("tournament", n))
	if not r.get("ok", false):
		return null
	var t := from_dict(r["payload"])
	return t if not t.teams.is_empty() else null


## Plain-file save (tests and the legacy path).
func save(path := PATH) -> Error:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(JSON.stringify(to_dict(), "\t"))
	f.close()
	return OK


static func load_saved(path := PATH) -> Tournament:
	if not FileAccess.file_exists(path):
		return null
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not d is Dictionary:
		return null
	var t := from_dict(d)
	return t if not t.teams.is_empty() else null


static func delete_saved(path := PATH) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
