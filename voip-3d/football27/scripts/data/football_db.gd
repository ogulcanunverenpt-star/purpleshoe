class_name FootballDB
extends RefCounted
## The football database: players, teams (clubs and national teams), nations,
## competitions, stadiums and visual assets (kits / crests, player appearance),
## each in its own JSON file (see DATABASE.md).
##
## The shipped base lives in res://football27/data/database/. Edits made in the game are
## saved to user://database/ and loaded instead of the base when present.
## No autoload references: tests and tools use it directly.

const BASE_DIR := "res://football27/data/database"
const USER_DIR := "user://database"
const SCHEMA_VERSION := 1
const FILES := ["meta.json", "nations.json", "competitions.json", "stadiums.json", "teams.json",
	"players.json", "kits.json", "appearances.json"]
const MAX_SQUAD := 30
const MIN_SQUAD := 16

## Tests / automated runs set this false so they always use the shipped data.
static var use_user_override := true
static var _shared: FootballDB = null

var meta := {}
var nations := {}          # id -> {id, name, code, fictional}
var competitions := {}     # id -> {...}
var stadiums := {}         # id -> {id, name, city, nation, capacity, style}
var teams := {}            # id -> team dictionary (kind "club" | "national")
var team_order: Array = [] # display order (clubs by competition, then national teams)
var players := {}          # id -> PlayerRecord
var kits := {}             # team id -> {home, away, keeper, boots, crest}
var appearances := {}      # player id -> appearance dictionary
var source_dir := ""


# ------------------------------------------------------------------ loading
static func shared() -> FootballDB:
	if _shared == null:
		_shared = load_active()
	return _shared


## Drops the cached database (after an import / revert) so it is reloaded.
static func reset_shared(db: FootballDB = null) -> void:
	_shared = db


static func has_user_copy() -> bool:
	return FileAccess.file_exists(USER_DIR + "/teams.json")


static func load_active() -> FootballDB:
	if use_user_override and has_user_copy():
		var u := load_dir(USER_DIR)
		if u != null and u.validate().is_empty():
			return u
		push_warning("FootballDB: user database invalid, using the shipped one")
	return load_dir(BASE_DIR)


static func _read_json(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		return null
	var txt := FileAccess.get_file_as_string(path)
	var j := JSON.new()
	if j.parse(txt) != OK:
		push_error("FootballDB: %s line %d: %s" % [path, j.get_error_line(), j.get_error_message()])
		return null
	return j.data


static func load_dir(dir: String) -> FootballDB:
	var db := FootballDB.new()
	db.source_dir = dir
	var m: Variant = _read_json(dir + "/meta.json")
	var tl: Variant = _read_json(dir + "/teams.json")
	var pl: Variant = _read_json(dir + "/players.json")
	if not (m is Dictionary and tl is Array and pl is Array):
		push_error("FootballDB: missing or broken files in %s" % dir)
		return null
	db.meta = m
	for n in _as_array(_read_json(dir + "/nations.json")):
		db.nations[str(n["id"])] = n
	for c in _as_array(_read_json(dir + "/competitions.json")):
		db.competitions[str(c["id"])] = c
	for s in _as_array(_read_json(dir + "/stadiums.json")):
		db.stadiums[str(s["id"])] = s
	for t in tl:
		db.teams[str(t["id"])] = t
		db.team_order.append(str(t["id"]))
	for d in pl:
		var r := PlayerRecord.from_dict(d)
		db.players[r.id] = r
	var k: Variant = _read_json(dir + "/kits.json")
	db.kits = k if k is Dictionary else {}
	var a: Variant = _read_json(dir + "/appearances.json")
	db.appearances = a if a is Dictionary else {}
	for id in db.appearances:   # JSON numbers load as floats
		var ap: Dictionary = db.appearances[id]
		for key in ["look_seed", "beard"]:
			if ap.has(key):
				ap[key] = int(ap[key])
	return db


static func _as_array(v: Variant) -> Array:
	return v if v is Array else []


func save_dir(dir: String) -> Error:
	var abs := ProjectSettings.globalize_path(dir)
	DirAccess.make_dir_recursive_absolute(abs)
	var plist: Array = []
	for id in _sorted_player_ids():
		plist.append((players[id] as PlayerRecord).to_dict())
	var tlist: Array = []
	for id in team_order:
		tlist.append(teams[id])
	var data := {
		"meta.json": meta, "nations.json": _values(nations), "competitions.json": _values(competitions),
		"stadiums.json": _values(stadiums), "teams.json": tlist, "players.json": plist,
		"kits.json": kits, "appearances.json": appearances,
	}
	for f in data:
		var fa := FileAccess.open(dir + "/" + f, FileAccess.WRITE)
		if fa == null:
			return FileAccess.get_open_error()
		fa.store_string(JSON.stringify(data[f], "\t", false))
		fa.close()
	return OK


## Whole database as one dictionary (career saves); inverse of from_data().
func to_data() -> Dictionary:
	var plist: Array = []
	for id in _sorted_player_ids():
		plist.append((players[id] as PlayerRecord).to_dict())
	var tlist: Array = []
	for id in team_order:
		tlist.append(teams[id])
	return {"meta": meta, "nations": _values(nations), "competitions": _values(competitions), "stadiums": _values(stadiums),
		"teams": tlist, "players": plist, "kits": kits, "appearances": appearances}


static func from_data(d: Dictionary) -> FootballDB:
	var db := FootballDB.new()
	db.meta = (d.get("meta", {}) as Dictionary).duplicate(true)
	for n in _as_array(d.get("nations")):
		db.nations[str(n["id"])] = n
	for c in _as_array(d.get("competitions")):
		db.competitions[str(c["id"])] = c
	for s in _as_array(d.get("stadiums")):
		db.stadiums[str(s["id"])] = s
	for t in _as_array(d.get("teams")):
		db.teams[str(t["id"])] = t
		db.team_order.append(str(t["id"]))
	for pd in _as_array(d.get("players")):
		var r := PlayerRecord.from_dict(pd)
		db.players[r.id] = r
	db.kits = (d.get("kits", {}) as Dictionary).duplicate(true)
	db.appearances = (d.get("appearances", {}) as Dictionary).duplicate(true)
	for id in db.appearances:
		var ap: Dictionary = db.appearances[id]
		for key in ["look_seed", "beard"]:
			if ap.has(key):
				ap[key] = int(ap[key])
	# JSON numbers come back as floats: restore integer fields of stadiums.
	for sid in db.stadiums:
		var st: Dictionary = db.stadiums[sid]
		if st.has("capacity"):
			st["capacity"] = int(st["capacity"])
	return db


## Next free generated player id (P00001 style).
func next_player_number() -> int:
	var m := 0
	for id in players:
		var sid := str(id)
		if sid.begins_with("P") and sid.substr(1).is_valid_int():
			m = maxi(m, int(sid.substr(1)))
	return m + 1


func _values(d: Dictionary) -> Array:
	var ks := d.keys()
	ks.sort()
	var out: Array = []
	for k in ks:
		out.append(d[k])
	return out


func _sorted_player_ids() -> Array:
	var ks := players.keys()
	ks.sort()
	return ks


func duplicate_db() -> FootballDB:
	var d := FootballDB.new()
	d.meta = meta.duplicate(true)
	d.nations = nations.duplicate(true)
	d.competitions = competitions.duplicate(true)
	d.stadiums = stadiums.duplicate(true)
	d.teams = teams.duplicate(true)
	d.team_order = team_order.duplicate()
	for id in players:
		d.players[id] = PlayerRecord.from_dict((players[id] as PlayerRecord).to_dict())
	d.kits = kits.duplicate(true)
	d.appearances = appearances.duplicate(true)
	d.source_dir = source_dir
	return d


# ------------------------------------------------------------------ queries
func reference_date() -> String:
	return str(meta.get("reference_date", "2026-08-01"))


func team(id: String) -> Dictionary:
	return teams.get(id, {})


func player(id: String) -> PlayerRecord:
	return players.get(id)


func clubs() -> Array:
	return team_order.filter(func(id: String) -> bool: return str(teams[id].get("kind", "club")) == "club")


func national_teams() -> Array:
	return team_order.filter(func(id: String) -> bool: return str(teams[id].get("kind", "club")) == "national")


func squad_ids(team_id: String) -> Array:
	var t := team(team_id)
	var sq: Dictionary = t.get("squad", {})
	var out: Array = []
	for part in ["starting", "bench", "reserves"]:
		for id in sq.get(part, []):
			out.append(str(id))
	return out


func squad_part(team_id: String, part: String) -> Array:
	return team(team_id).get("squad", {}).get(part, [])


## Average overall of the starting XI.
func team_rating(team_id: String) -> int:
	var ids := squad_part(team_id, "starting")
	if ids.is_empty():
		return 0
	var s := 0
	for id in ids:
		var r := player(str(id))
		s += r.overall if r != null else 0
	return int(round(float(s) / ids.size()))


## Line ratings of the starting XI in its formation: {att, mid, def, gk, ovr}
## (average role-fit of the players in each line).
func team_lines(team_id: String) -> Dictionary:
	var f := Formation.create(str(team(team_id).get("formation", "4-3-3")))
	var sums := {"att": [0, 0], "mid": [0, 0], "def": [0, 0], "gk": [0, 0]}
	var xi := squad_part(team_id, "starting")
	for i in xi.size():
		var r := player(str(xi[i]))
		if r == null:
			continue
		var role := f.role(i)
		var g := PlayerRecord.position_group(role)
		var line := "gk" if g == "GK" else ("def" if g in ["CB", "FB"] else ("att" if g in ["ST", "W"] else "mid"))
		sums[line][0] += fit(r, role)
		sums[line][1] += 1
	var out := {"ovr": team_rating(team_id)}
	for k in sums:
		out[k] = int(round(float(sums[k][0]) / maxi(sums[k][1], 1)))
	return out


## Highest-rated player of the starting XI.
func star_player(team_id: String) -> PlayerRecord:
	var best: PlayerRecord = null
	for id in squad_part(team_id, "starting"):
		var r := player(str(id))
		if r == null:
			continue
		# Outfield players first; a keeper only if the XI has nobody else.
		var better := best == null or (best.is_keeper() and not r.is_keeper()) \
			or (r.is_keeper() == best.is_keeper() and r.overall > best.overall)
		if better:
			best = r
	return best


## Players whose `club_id` is not set to any club (free agents).
func free_agents() -> Array:
	var out: Array = []
	for id in _sorted_player_ids():
		var r: PlayerRecord = players[id]
		if r.club_id == "":
			out.append(id)
	return out


## How well a player fits a formation role (overall at that role, minus a
## penalty for playing out of position).
func fit(r: PlayerRecord, role: String) -> int:
	var v := r.rating_at(role)
	if role in r.positions:
		return v
	if PlayerRecord.position_group(role) == PlayerRecord.position_group(r.primary_position()):
		return v - 3
	if role == "GK" or r.is_keeper():
		return v - 40
	return v - 10


# ------------------------------------------------------------------ editing
## Best starting XI for the team's formation, from its whole squad; the rest
## of the squad becomes bench (best 9) and reserves.
func auto_pick(team_id: String) -> void:
	var t := team(team_id)
	var f := Formation.create(str(t.get("formation", "4-3-3")))
	var pool: Array = squad_ids(team_id)
	var starting: Array = []
	# Fill the hardest roles first (keeper, then by fewest natural candidates).
	var order: Array = range(f.slots.size())
	order.sort_custom(func(a: int, b: int) -> bool: return _natural_count(pool, f.role(a)) < _natural_count(pool, f.role(b)))
	var chosen := {}
	for i in order:
		var best := ""
		var best_v := -999
		for id in pool:
			if chosen.has(id):
				continue
			var v := fit(players[id], f.role(i))
			if v > best_v:
				best_v = v
				best = id
		chosen[i] = best
		chosen[best] = true
	for i in f.slots.size():
		starting.append(chosen[i])
	var rest: Array = pool.filter(func(id: String) -> bool: return not starting.has(id))
	rest.sort_custom(func(a: String, b: String) -> bool: return (players[a] as PlayerRecord).overall > (players[b] as PlayerRecord).overall)
	# Bench: a keeper first, then the best of the rest.
	var bench: Array = []
	for id in rest:
		if (players[id] as PlayerRecord).is_keeper():
			bench.append(id)
			break
	for id in rest:
		if bench.size() >= 9:
			break
		if not bench.has(id):
			bench.append(id)
	var reserves: Array = rest.filter(func(id: String) -> bool: return not bench.has(id))
	t["squad"] = {"starting": starting, "bench": bench, "reserves": reserves}
	_fix_roles(team_id)


func _natural_count(pool: Array, role: String) -> int:
	var n := 0
	for id in pool:
		if role in (players[id] as PlayerRecord).positions:
			n += 1
	return n


## Captain and set-piece takers default to the best suited player in the
## squad when unset or no longer in it.
func _fix_roles(team_id: String) -> void:
	var t := team(team_id)
	var playing: Array = squad_part(team_id, "starting") + squad_part(team_id, "bench")
	if playing.is_empty():
		return
	if not playing.has(str(t.get("captain", ""))):
		t["captain"] = _best_by(playing, func(r: PlayerRecord) -> float: return r.overall + r.age(reference_date()) * 0.6 + r.attr("composure") * 0.2)
	var tk: Dictionary = t.get("takers", {})
	if not playing.has(str(tk.get("penalty", ""))):
		tk["penalty"] = _best_by(playing, func(r: PlayerRecord) -> float: return -99.0 if r.is_keeper() else r.attr("finishing") + r.attr("composure"))
	if not playing.has(str(tk.get("free_kick", ""))):
		tk["free_kick"] = _best_by(playing, func(r: PlayerRecord) -> float: return -99.0 if r.is_keeper() else r.attr("curve") + r.attr("long_shots") + r.attr("shot_power") * 0.5)
	if not playing.has(str(tk.get("corner", ""))):
		tk["corner"] = _best_by(playing, func(r: PlayerRecord) -> float: return -99.0 if r.is_keeper() else r.attr("crossing") + r.attr("curve"))
	t["takers"] = tk


func _best_by(ids: Array, score: Callable) -> String:
	var best := ""
	var bv := -INF
	for id in ids:
		var v: float = score.call(players[id])
		if v > bv:
			bv = v
			best = id
	return best


## Swaps two players of the same team between XI / bench / reserves slots.
func swap(team_id: String, a: String, b: String) -> bool:
	var sq: Dictionary = team(team_id).get("squad", {})
	var pa := _locate(sq, a)
	var pb := _locate(sq, b)
	if pa.is_empty() or pb.is_empty() or a == b:
		return false
	sq[pa[0]][pa[1]] = b
	sq[pb[0]][pb[1]] = a
	_fix_roles(team_id)
	return true


func _locate(sq: Dictionary, id: String) -> Array:
	for part in ["starting", "bench", "reserves"]:
		var arr: Array = sq.get(part, [])
		var i := arr.find(id)
		if i >= 0:
			return [part, i]
	return []


## Moves a player to another club (or "" = release as a free agent). He joins
## the new club's reserves; if he was in the old club's XI the best available
## replacement takes his slot. Returns an error message or "".
func transfer(player_id: String, to_club: String) -> String:
	var r := player(player_id)
	if r == null:
		return "unknown player"
	if to_club != "" and str(team(to_club).get("kind", "")) != "club":
		return "unknown club"
	if r.club_id == to_club:
		return "already at that club"
	if to_club != "" and squad_ids(to_club).size() >= MAX_SQUAD:
		return "%s already has %d players" % [team(to_club)["name"], MAX_SQUAD]
	var from := r.club_id
	if from != "":
		if squad_ids(from).size() <= MIN_SQUAD:
			return "%s would have fewer than %d players" % [team(from)["name"], MIN_SQUAD]
		var sq: Dictionary = team(from)["squad"]
		var pos := _locate(sq, player_id)
		if pos[0] == "starting":
			var role := Formation.create(str(team(from).get("formation", "4-3-3"))).role(pos[1])
			var best := ""
			var best_part := ""
			var bv := -999
			for part in ["bench", "reserves"]:
				for id in sq[part]:
					var v := fit(players[id], role)
					if v > bv:
						bv = v
						best = id
						best_part = part
			(sq[best_part] as Array).erase(best)
			sq["starting"][pos[1]] = best
		else:
			(sq[pos[0]] as Array).erase(player_id)
		_fix_roles(from)
	r.club_id = to_club
	if to_club != "":
		var used := {}
		for id in squad_ids(to_club):
			used[(players[id] as PlayerRecord).shirt_number] = true
		if r.shirt_number <= 0 or used.has(r.shirt_number):
			for n in range(2, 100):
				if not used.has(n):
					r.shirt_number = n
					break
		var sq2: Dictionary = team(to_club)["squad"]
		(sq2["reserves"] as Array).append(player_id)
		_fix_roles(to_club)
	return ""


# ------------------------------------------------------------------ gameplay conversion
## Match-ready team: starting XI in formation-slot order, bench, kits, roles.
func team_data(team_id: String) -> TeamData:
	var t := team(team_id)
	var td := TeamData.new()
	td.team_id = team_id
	td.team_name = str(t.get("name", team_id))
	td.short_name = str(t.get("short_name", "TEM"))
	td.formation_id = str(t.get("formation", "4-3-3"))
	td.tactics_preset = str(t.get("tactics", "Balanced"))
	var st: Dictionary = stadiums.get(str(t.get("stadium", "")), {})
	td.stadium_name = str(st.get("name", ""))
	td.stadium_style = str(st.get("style", ""))
	var k: Dictionary = kits.get(team_id, {})
	var home: Dictionary = k.get("home", {})
	var away: Dictionary = k.get("away", {})
	td.primary_color = col(home.get("primary", "#cc2233"))
	td.secondary_color = col(home.get("secondary", "#ffffff"))
	td.trim_color = col(home.get("trim", home.get("secondary", "#ffffff")))
	td.shorts_color = col(home.get("shorts", "#ffffff"))
	td.socks_color = col(home.get("socks", home.get("primary", "#cc2233")))
	td.pattern = int(home.get("pattern", 0))
	td.away_primary = col(away.get("primary", "#f0f0f4"))
	td.away_secondary = col(away.get("secondary", "#333340"))
	td.away_shorts = col(away.get("shorts", away.get("primary", "#f0f0f4")))
	td.away_pattern = int(away.get("pattern", 0))
	td.keeper_color = col(k.get("keeper", {}).get("primary", "#22cc55"))
	td.boot_color = col(k.get("boots", {}).get("color", "#0d0d10"))
	td.boot_accent = col(k.get("boots", {}).get("accent", "#f2f2f5"))
	td.crest = k.get("crest", {}).duplicate()
	for id in squad_part(team_id, "starting"):
		var r := player(str(id))
		td.starter_records.append(r)
		td.player_names.append(r.display_name())
		td.numbers.append(r.shirt_number)
		td.attributes.append(r.to_attributes())
	for id in squad_part(team_id, "bench"):
		td.bench_records.append(player(str(id)))
	td.captain_id = str(t.get("captain", ""))
	td.takers = t.get("takers", {}).duplicate()
	for r in td.starter_records + td.bench_records:
		td.appearances[r.id] = appearances.get(r.id, {})
	return td


static func col(v: Variant) -> Color:
	var s := str(v)
	return Color.html(s) if Color.html_is_valid(s) else Color.MAGENTA


static func hex(c: Color) -> String:
	return "#" + c.to_html(false)


# ------------------------------------------------------------------ validation
## Every problem found (empty = valid). Checked on load, import and save.
func validate() -> PackedStringArray:
	var e := PackedStringArray()
	if int(meta.get("schema_version", 0)) != SCHEMA_VERSION:
		e.append("meta: schema_version must be %d" % SCHEMA_VERSION)
	var in_club := {}
	for id in players:
		var r: PlayerRecord = players[id]
		e.append_array(r.validate(nations))
		if r.club_id != "" and not teams.has(r.club_id):
			e.append("%s: unknown club '%s'" % [id, r.club_id])
		var ap: Dictionary = appearances.get(id, {})
		e.append_array(CharacterLook.validate_appearance(ap, id))
	for tid in team_order:
		var t: Dictionary = teams[tid]
		var kind := str(t.get("kind", ""))
		if not kind in ["club", "national"]:
			e.append("%s: kind must be club or national" % tid)
		if not Formation.IDS.has(str(t.get("formation", ""))):
			e.append("%s: unknown formation '%s'" % [tid, t.get("formation", "")])
		if not TeamTactics.PRESETS.has(str(t.get("tactics", ""))):
			e.append("%s: unknown tactics '%s'" % [tid, t.get("tactics", "")])
		if str(t.get("stadium", "")) != "" and not stadiums.has(str(t["stadium"])):
			e.append("%s: unknown stadium '%s'" % [tid, t["stadium"]])
		if kind == "national" and not nations.has(str(t.get("nation", ""))):
			e.append("%s: unknown nation" % tid)
		if not kits.has(tid):
			e.append("%s: no kits" % tid)
		var starting: Array = squad_part(tid, "starting")
		if starting.size() != 11:
			e.append("%s: starting XI has %d players" % [tid, starting.size()])
		var seen := {}
		var numbers := {}
		for pid in squad_ids(tid):
			if seen.has(pid):
				e.append("%s: %s listed twice" % [tid, pid])
			seen[pid] = true
			var r: PlayerRecord = players.get(pid)
			if r == null:
				e.append("%s: unknown player %s" % [tid, pid])
				continue
			if kind == "club":
				if r.club_id != tid:
					e.append("%s: %s belongs to '%s'" % [tid, pid, r.club_id])
				if in_club.has(pid):
					e.append("%s: %s is also in %s" % [tid, pid, in_club[pid]])
				in_club[pid] = tid
				if numbers.has(r.shirt_number):
					e.append("%s: shirt number %d used twice" % [tid, r.shirt_number])
				numbers[r.shirt_number] = true
			elif r.nationality != str(t.get("nation", "")):
				e.append("%s: %s is not a %s national" % [tid, pid, t.get("nation", "")])
		if kind == "club" and (seen.size() < MIN_SQUAD or seen.size() > MAX_SQUAD):
			e.append("%s: squad size %d outside %d..%d" % [tid, seen.size(), MIN_SQUAD, MAX_SQUAD])
		if starting.size() == 11 and players.has(str(starting[0])) and not (players[str(starting[0])] as PlayerRecord).is_keeper():
			e.append("%s: slot 1 of the XI must be a goalkeeper" % tid)
		var playing: Array = starting + squad_part(tid, "bench")
		if not playing.has(str(t.get("captain", ""))):
			e.append("%s: captain not in the matchday squad" % tid)
		for role in ["penalty", "free_kick", "corner"]:
			if not playing.has(str(t.get("takers", {}).get(role, ""))):
				e.append("%s: %s taker not in the matchday squad" % [tid, role])
	for pid in players:
		var r2: PlayerRecord = players[pid]
		if r2.club_id != "" and not in_club.has(pid):
			e.append("%s: club_id '%s' but not in its squad" % [pid, r2.club_id])
	for cid in competitions:
		for tid2 in competitions[cid].get("teams", []):
			if not teams.has(str(tid2)):
				e.append("competition %s: unknown team %s" % [cid, tid2])
	for sid in stadiums:
		if not StadiumStyle.IDS.has(str(stadiums[sid].get("style", ""))):
			e.append("stadium %s: unknown style '%s'" % [sid, stadiums[sid].get("style", "")])
	return e
