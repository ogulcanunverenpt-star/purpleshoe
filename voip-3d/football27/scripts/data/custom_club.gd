class_name CustomClub
extends RefCounted
## Custom clubs: a user-designed club (name, colours, kits, crest, home
## stadium) with a generated squad of 23 original players, entered into a
## league so it can be used in Kick Off, Tournament and Career. Pure data
## (no autoloads); the CustomClubScreen saves the result to the user database.
## Custom team ids start with "u_".

const PATTERNS := ["Plain", "Vertical stripes", "Hoops", "Halves", "Sash", "Pinstripes", "Two-tone"]
const SHAPES := ["shield", "round", "diamond", "square"]
const PALETTE := [
	["Crimson", "#c8102e"], ["Scarlet", "#e63323"], ["Tangerine", "#f2801a"], ["Gold", "#f2c12e"], ["Lime", "#9ed11f"],
	["Emerald", "#14915a"], ["Forest", "#1a4d2e"], ["Teal", "#119a9e"], ["Sky", "#5ab4f0"], ["Royal blue", "#1f4fd1"],
	["Navy", "#14214d"], ["Violet", "#6a2fb3"], ["Claret", "#7a1f3d"], ["Pink", "#e85a9e"], ["White", "#f5f5f7"],
	["Silver", "#a9afb8"], ["Charcoal", "#2c2f36"], ["Black", "#0e0f12"],
]
const LEVELS := [["Amateur", 58.0], ["Lower league", 64.0], ["Mid-table", 69.0], ["Contender", 74.0], ["Elite", 79.0]]
const MAX_CAPACITY := 90000


## Default design.
static func default_spec(db: FootballDB) -> Dictionary:
	var league := ""
	for cid in db.competitions:
		if str(db.competitions[cid].get("type", "")) == "league":
			league = str(cid)
			break
	return {"name": "Athletic Club Nova", "short": "NOV", "city": "Nova", "primary": "#14915a", "secondary": "#f5f5f7",
		"shorts": "#f5f5f7", "pattern": 1, "away_primary": "#0e0f12", "away_secondary": "#14915a", "keeper": "#f2c12e",
		"crest_shape": "shield", "level": 2, "formation": "4-3-3", "tactics": "Balanced", "stadium_name": "Nova Park",
		"stadium_style": "traditional", "capacity": 25000, "league": league, "seed": 1}


## Problems with a design (empty = valid).
static func validate_spec(db: FootballDB, spec: Dictionary, editing := "") -> PackedStringArray:
	var e := PackedStringArray()
	var nm := str(spec.get("name", "")).strip_edges()
	if nm.length() < 3 or nm.length() > 28:
		e.append("The club name needs 3–28 characters.")
	var sh := str(spec.get("short", "")).strip_edges()
	if sh.length() < 2 or sh.length() > 4:
		e.append("The short name needs 2–4 characters.")
	for tid in db.teams:
		if tid == editing:
			continue
		if str(db.teams[tid].get("name", "")).to_lower() == nm.to_lower():
			e.append("A team called %s already exists." % nm)
	if not db.competitions.has(str(spec.get("league", ""))):
		e.append("Choose a league to join.")
	var cap := int(spec.get("capacity", 0))
	if cap < 5000 or cap > MAX_CAPACITY:
		e.append("Capacity must be 5,000–%d." % MAX_CAPACITY)
	if not StadiumStyle.IDS.has(str(spec.get("stadium_style", ""))):
		e.append("Unknown stadium style.")
	return e


static func kit_of(spec: Dictionary) -> Dictionary:
	var k := DBGenerator._kit([spec["primary"], spec["secondary"], spec["shorts"], spec["primary"], int(spec["pattern"])],
		[spec["away_primary"], spec["away_secondary"], spec["away_primary"], 0], str(spec["keeper"]),
		["#f5f5f7", spec["primary"]], str(spec["crest_shape"]), str(spec["short"]).to_upper())
	k["crest"]["fictional"] = true
	return k


static func new_id(db: FootballDB, name: String) -> String:
	var base := "u_" + name.to_lower().replace(" ", "_").left(12).validate_filename()
	var id := base
	var n := 2
	while db.teams.has(id) or db.stadiums.has("st_" + id):
		id = "%s%d" % [base, n]
		n += 1
	return id


## Builds the club inside `db`; returns its team id ("" + errors if invalid).
static func create(db: FootballDB, spec: Dictionary) -> String:
	if not validate_spec(db, spec).is_empty():
		return ""
	var tid := new_id(db, str(spec["name"]))
	var league := str(spec["league"])
	var comp: Dictionary = db.competitions[league]
	var nation := "abn"
	for other in comp.get("teams", []):
		if db.teams.has(str(other)):
			nation = str(db.teams[str(other)].get("nation", nation))
			break
	var sid := "st_" + tid
	db.stadiums[sid] = {"id": sid, "name": str(spec["stadium_name"]).strip_edges(), "city": str(spec.get("city", spec["name"])),
		"nation": nation, "capacity": int(spec["capacity"]), "style": str(spec["stadium_style"]), "fictional": true}
	db.teams[tid] = {"id": tid, "kind": "club", "name": str(spec["name"]).strip_edges(), "short_name": str(spec["short"]).strip_edges().to_upper(),
		"nation": nation, "league": league, "city": str(spec.get("city", spec["name"])), "stadium": sid,
		"formation": str(spec["formation"]), "tactics": str(spec["tactics"]), "fictional": true, "custom": true,
		"data_source": "f27-custom", "squad": {"starting": [], "bench": [], "reserves": []}, "captain": "", "takers": {}}
	db.team_order.append(tid)
	db.kits[tid] = kit_of(spec)
	_ensure_source(db)
	# Squad: same 23 positional slots as the shipped clubs.
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([tid, int(spec.get("seed", 1))])
	var used := {}
	for pid in db.players:
		used[(db.players[pid] as PlayerRecord).full_name()] = true
	var next_id := [db.next_player_number()]
	var numbers := {}
	var level: float = LEVELS[clampi(int(spec["level"]), 0, LEVELS.size() - 1)][1]
	var squad := []
	for i in DBGenerator.SQUAD_POSITIONS.size():
		var depth := 0.0 if i in [0, 3, 4, 7, 9, 11, 13, 14, 17, 19, 21] else (-4.0 if i in [1, 5, 8, 10, 12, 15, 16, 18, 20, 22] else -9.0)
		var nat := DBGenerator._pick_nation(rng, nation)
		var r := DBGenerator._make_player(rng, db, next_id, used, nat, DBGenerator.SQUAD_POSITIONS[i], level + depth)
		r.club_id = tid
		r.data_source = "f27-custom"
		r.shirt_number = DBGenerator._shirt_number(rng, r.primary_position(), numbers)
		squad.append(r.id)
	db.teams[tid]["squad"]["reserves"] = squad
	db.auto_pick(tid)
	var teams: Array = comp.get("teams", [])
	if not teams.has(tid):
		teams.append(tid)
	comp["teams"] = teams
	return tid


## Re-design an existing custom club (name, colours, crest, stadium); the
## squad and league stay.
static func update(db: FootballDB, tid: String, spec: Dictionary) -> PackedStringArray:
	var e := validate_spec(db, spec, tid)
	if not e.is_empty():
		return e
	var t := db.team(tid)
	t["name"] = str(spec["name"]).strip_edges()
	t["short_name"] = str(spec["short"]).strip_edges().to_upper()
	t["formation"] = str(spec["formation"])
	t["tactics"] = str(spec["tactics"])
	db.kits[tid] = kit_of(spec)
	var st: Dictionary = db.stadiums.get(str(t.get("stadium", "")), {})
	st["name"] = str(spec["stadium_name"]).strip_edges()
	st["capacity"] = int(spec["capacity"])
	st["style"] = str(spec["stadium_style"])
	return e


## The design of an existing custom club, for editing.
static func spec_of(db: FootballDB, tid: String) -> Dictionary:
	var t := db.team(tid)
	var k: Dictionary = db.kits.get(tid, {})
	var st: Dictionary = db.stadiums.get(str(t.get("stadium", "")), {})
	var h: Dictionary = k.get("home", {})
	var a: Dictionary = k.get("away", {})
	return {"name": t.get("name", ""), "short": t.get("short_name", ""), "city": t.get("city", ""), "primary": h.get("primary", "#ffffff"),
		"secondary": h.get("secondary", "#000000"), "shorts": h.get("shorts", "#ffffff"), "pattern": int(h.get("pattern", 0)),
		"away_primary": a.get("primary", "#000000"), "away_secondary": a.get("secondary", "#ffffff"),
		"keeper": k.get("keeper", {}).get("primary", "#f2c12e"), "crest_shape": k.get("crest", {}).get("shape", "shield"),
		"level": 2, "formation": t.get("formation", "4-3-3"), "tactics": t.get("tactics", "Balanced"),
		"stadium_name": st.get("name", ""), "stadium_style": st.get("style", "traditional"), "capacity": int(st.get("capacity", 20000)),
		"league": t.get("league", ""), "seed": 1}


## Deletes a custom club and its players (shipped clubs cannot be removed).
static func remove(db: FootballDB, tid: String) -> bool:
	if not tid.begins_with("u_") or not db.teams.has(tid):
		return false
	for pid in db.squad_ids(tid):
		db.players.erase(pid)
		db.appearances.erase(pid)
	for cid in db.competitions:
		(db.competitions[cid].get("teams", []) as Array).erase(tid)
	db.stadiums.erase(str(db.teams[tid].get("stadium", "")))
	db.teams.erase(tid)
	db.kits.erase(tid)
	db.team_order.erase(tid)
	return true


static func custom_ids(db: FootballDB) -> Array:
	return db.team_order.filter(func(id: String) -> bool: return id.begins_with("u_"))


static func _ensure_source(db: FootballDB) -> void:
	var srcs: Array = db.meta.get("sources", [])
	for s in srcs:
		if str(s.get("id", "")) == "f27-custom":
			return
	srcs.append({"id": "f27-custom", "name": "Custom clubs created in FOOTBALL 27", "licence": "User-created content",
		"season": str(db.meta.get("season", "")), "retrieved": str(db.meta.get("reference_date", "")),
		"description": "Clubs designed by the player; squads generated by the FOOTBALL 27 generator."})
	db.meta["sources"] = srcs
