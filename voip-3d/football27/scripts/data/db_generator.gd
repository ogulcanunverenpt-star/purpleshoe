class_name DBGenerator
extends RefCounted
## Builds the shipped FOOTBALL 27 base database: entirely fictional nations,
## clubs, players, stadiums, kits and crests. Deterministic (fixed seeds), so
## `tools/db_tool.gd generate` always produces the same files.
## All ratings are labelled "internal" (FOOTBALL 27 generated, not official).

const SEASON := "2026/27"
const REFERENCE_DATE := "2026-08-01"

## [id, name, code, name pool]
const NATIONS := [
	["abn", "Albrenn", "ABN", "north"],
	["val", "Valdoria", "VAL", "iberian"],
	["esm", "Estmark", "ESM", "nordic"],
	["crv", "Corvenia", "CRV", "slavic"],
	["srt", "Saranto", "SRT", "italic"],
	["kld", "Kalindor", "KLD", "west_african"],
	["tmr", "Tamaru", "TMR", "east_asian"],
	["nvr", "Nuevara", "NVR", "latin"],
]

const NAME_POOLS := {
	"north": [["Arin", "Callum", "Ewan", "Rory", "Owen", "Tobin", "Elliot", "Reece", "Declan", "Jasper", "Finlay", "Harvey", "Lewis", "Mason", "Nathan", "Theo", "Kieran", "Aiden", "Brandon", "Joel"],
		["Ash", "Brack", "Coll", "Dun", "Fair", "Hal", "Kerr", "Mor", "Pen", "Ros", "Strat", "Thorn", "Wex", "Yar", "Bram", "Cal"],
		["ford", "by", "well", "wick", "ton", "ley", "more", "stead", "worth", "cott", "den", "field"]],
	"iberian": [["Iker", "Mateo", "Dario", "Santi", "Unai", "Alvaro", "Bruno", "Ruben", "Hugo", "Marcos", "Pau", "Adrian", "Nico", "Tomas", "Gael", "Iago", "Leo", "Javi"],
		["Al", "Cas", "Del", "Fer", "Gar", "Lor", "Mar", "Nav", "Or", "Pal", "Rio", "Sal", "Tor", "Val"],
		["cedo", "dales", "eron", "illas", "oyo", "uena", "arro", "ida", "ego", "oza", "era", "ano"]],
	"nordic": [["Jonas", "Lukas", "Mats", "Niklas", "Sven", "Tobias", "Emil", "Felix", "Henrik", "Jannik", "Lasse", "Malte", "Ole", "Rasmus", "Timo", "Bjarne"],
		["Brand", "Eck", "Fal", "Gro", "Hart", "Lind", "Nord", "Ost", "Rein", "Stein", "Wal", "Holm", "Berg"],
		["mann", "er", "strom", "sen", "hoff", "dahl", "gaard", "berg", "stedt", "ke"]],
	"slavic": [["Luka", "Marko", "Ivan", "Filip", "Matej", "Petar", "Dominik", "Tomislav", "Ante", "Bojan", "Nikola", "Stefan", "Dusan", "Goran"],
		["Kov", "Bel", "Hor", "Jur", "Mil", "Pav", "Rad", "Stan", "Vuk", "Zor", "Kras", "Dra"],
		["acic", "ic", "ovic", "evski", "ek", "in", "ar", "enko", "an"]],
	"italic": [["Matteo", "Lorenzo", "Davide", "Federico", "Andrea", "Simone", "Riccardo", "Alessio", "Nicolo", "Gianluca", "Pietro", "Tommaso"],
		["Bel", "Cal", "Fer", "Gal", "Lom", "Mar", "Ros", "San", "Ver", "Tor", "Cor", "Mon"],
		["lini", "etti", "ardi", "ucci", "ari", "oni", "azzo", "ello", "asco", "iero"]],
	"west_african": [["Kofi", "Kwame", "Yaw", "Sekou", "Amadou", "Moussa", "Ibrahim", "Idrissa", "Ousmane", "Seydou", "Kojo", "Bakary", "Ade", "Tunde", "Chidi"],
		["Ba", "Ko", "Ma", "Ndi", "Ou", "Sa", "Ta", "Kou", "Dia", "Tra", "Ade", "Oba"],
		["kite", "ore", "dayo", "mba", "ssou", "ngo", "raore", "le", "bayo", "wusi"]],
	"east_asian": [["Haru", "Ren", "Sora", "Yuto", "Kaito", "Riku", "Daiki", "Sho", "Taiga", "Minato", "Jun", "Kenta"],
		["Aka", "Hiro", "Kawa", "Mori", "Naka", "Saka", "Taka", "Yama", "Fuji", "Oka", "Ishi"],
		["mura", "shita", "moto", "zawa", "hara", "kami", "da", "no", "ta", "gawa"]],
	"latin": [["Thiago", "Gabriel", "Mateus", "Joaquin", "Lucas", "Matias", "Facundo", "Enzo", "Rafael", "Diego", "Emiliano", "Kevin"],
		["Al", "Bor", "Cor", "Est", "Fig", "Mend", "Ped", "Quin", "Rod", "Sil", "Var", "Bal"],
		["varez", "eira", "onte", "osa", "ueira", "anha", "illo", "ado", "ino", "ez"]],
}
## Appearance tendency per name pool (probability of each ethnicity).
const POOL_LOOKS := {
	"north": {"caucasian": 0.7, "african": 0.2, "mixed": 0.1},
	"iberian": {"caucasian": 0.75, "mixed": 0.15, "african": 0.1},
	"nordic": {"caucasian": 0.85, "african": 0.1, "mixed": 0.05},
	"slavic": {"caucasian": 0.95, "mixed": 0.05},
	"italic": {"caucasian": 0.85, "mixed": 0.1, "african": 0.05},
	"west_african": {"african": 0.92, "mixed": 0.08},
	"east_asian": {"asian": 0.95, "mixed": 0.05},
	"latin": {"mixed": 0.45, "caucasian": 0.35, "african": 0.2},
}

## Clubs: [id, name, short, league, quality, formation, tactics, city, stadium name, stadium style, capacity,
##   home [primary, secondary, shorts, socks, pattern], away [primary, secondary, shorts, pattern], keeper, boots [color, accent], crest shape]
const CLUBS := [
	["mer", "FC Meridian", "MER", "abn_pd", 78, "4-3-3", "Possession", "Meridian", "Meridian Park", "english", 61200,
		["#d11a29", "#fafaff", "#fafaff", "#d11a29", 4], ["#1a1c29", "#d11a29", "#1a1c29", 0], "#2bd16a", ["#f2f2f7", "#d11a29"], "shield"],
	["har", "Harbourside Rovers", "HAR", "abn_pd", 74, "4-2-3-1", "Counter-attack", "Harbourside", "The Quayside", "traditional", 38400,
		["#1f5cdb", "#fafaff", "#fafaff", "#1f5cdb", 2], ["#fad933", "#1f5cdb", "#fad933", 5], "#e07a1f", ["#0d0d12", "#33bff2"], "round"],
	["nor", "Northgate Athletic", "NOR", "abn_pd", 72, "4-4-2", "Balanced", "Northgate", "Gatehouse Lane", "traditional", 29700,
		["#1a8c4d", "#0d4024", "#fafaff", "#1a8c4d", 1], ["#f5f5f5", "#1a8c4d", "#f5f5f5", 6], "#9933cc", ["#1a1a1f", "#f2cc33"], "shield"],
	["irv", "Ironvale United", "IRV", "abn_pd", 70, "4-4-2", "Low block", "Ironvale", "Foundry Road", "english", 33100,
		["#f28c1a", "#14141a", "#14141a", "#f28c1a", 3], ["#262b38", "#f28c1a", "#262b38", 2], "#33a6f2", ["#14141a", "#f28c1a"], "diamond"],
	["pos", "Port Solenne", "POS", "abn_pd", 76, "3-5-2", "High press", "Solenne", "Lighthouse Stadium", "international", 52800,
		["#7a33b3", "#d9bf59", "#f0f0e6", "#7a33b3", 5], ["#ebebe0", "#7a33b3", "#ebebe0", 4], "#33cc8c", ["#ebebf2", "#7a33b3"], "round"],
	["lak", "Lakemoor City", "LAK", "abn_pd", 73, "4-3-3", "Balanced", "Lakemoor", "Lakeside Arena", "german", 47500,
		["#73bff2", "#fafaff", "#fafaff", "#73bff2", 6], ["#1f214d", "#73bff2", "#1f214d", 1], "#f24d4d", ["#f7734d", "#fafaff"], "square"],
	["red", "Redcliff Town", "RED", "abn_pd", 68, "5-3-2", "Park the bus", "Redcliff", "Cliff Top Ground", "traditional", 21900,
		["#8c1a1a", "#f2e6cc", "#f2e6cc", "#8c1a1a", 0], ["#e6e6e6", "#8c1a1a", "#8c1a1a", 2], "#33cc33", ["#1a1a1a", "#f2e6cc"], "shield"],
	["kng", "Kingsmere Albion", "KNG", "abn_pd", 71, "4-2-3-1", "Balanced", "Kingsmere", "Royal Mere Park", "english", 35600,
		["#14336b", "#e6c24d", "#fafaff", "#14336b", 0], ["#e6c24d", "#14336b", "#e6c24d", 0], "#e64d99", ["#0d0d10", "#e6c24d"], "diamond"],
	["sie", "CD Sierra Alta", "SIE", "val_pr", 77, "4-3-3", "Possession", "Sierra Alta", "Estadio del Monte", "spanish", 72400,
		["#f5f5f5", "#bf9f40", "#f5f5f5", "#f5f5f5", 0], ["#2b2b4d", "#bf9f40", "#2b2b4d", 0], "#40bf73", ["#f5f5f5", "#bf9f40"], "round"],
	["pue", "Puertoluz CF", "PUE", "val_pr", 75, "4-4-2", "Counter-attack", "Puertoluz", "Estadio Faro", "spanish", 54100,
		["#2659bf", "#d93333", "#2659bf", "#2659bf", 1], ["#f2d933", "#2659bf", "#f2d933", 0], "#f2f2f2", ["#0d0d10", "#d93333"], "shield"],
	["uni", "Union Valmar", "UNI", "val_pr", 72, "4-2-3-1", "High press", "Valmar", "Campo Valmar", "international", 41000,
		["#1a998c", "#fafaff", "#fafaff", "#1a998c", 4], ["#1a1a26", "#1a998c", "#1a1a26", 0], "#f28c33", ["#fafaff", "#1a998c"], "square"],
	["cas", "Deportivo Castellar", "CAS", "val_pr", 70, "3-5-2", "Balanced", "Castellar", "Estadio Muralla", "traditional", 30200,
		["#f2c21a", "#1a1a1a", "#1a1a1a", "#f2c21a", 1], ["#1a1a1a", "#f2c21a", "#1a1a1a", 0], "#3399f2", ["#1a1a1a", "#f2c21a"], "diamond"],
	["ros", "Rosaleda FC", "ROS", "val_pr", 69, "4-4-2", "Low block", "Rosaleda", "Jardin Stadium", "german", 26800,
		["#e6739f", "#1a1a33", "#1a1a33", "#e6739f", 0], ["#f2f2f2", "#e6739f", "#f2f2f2", 6], "#4dd94d", ["#1a1a33", "#e6739f"], "round"],
	["mon", "Montebravo SC", "MON", "val_pr", 67, "5-3-2", "Park the bus", "Montebravo", "Campo del Rio", "training", 9800,
		["#4d8c33", "#f2f2e6", "#f2f2e6", "#4d8c33", 3], ["#262626", "#4d8c33", "#262626", 0], "#d94dd9", ["#262626", "#f2f2e6"], "shield"],
]

const LEAGUES := [
	{"id": "abn_pd", "name": "Albrenn Premier Division", "type": "league", "nation": "abn", "format": "double round-robin"},
	{"id": "val_pr", "name": "Primera Valdora", "type": "league", "nation": "val", "format": "double round-robin"},
]

## National teams: [nation id, formation, tactics, home kit, away kit, keeper, boots, crest shape]
const NATIONALS := [
	["abn", "4-3-3", "Balanced", ["#fafaff", "#14336b", "#14336b", "#fafaff", 0], ["#b31a26", "#fafaff", "#b31a26", 0], "#262626", ["#fafaff", "#14336b"], "shield"],
	["val", "4-2-3-1", "Possession", ["#cc1a26", "#f2c21a", "#14336b", "#cc1a26", 0], ["#f5f5f5", "#cc1a26", "#f5f5f5", 0], "#33cc66", ["#cc1a26", "#f2c21a"], "round"],
	["esm", "4-4-2", "High press", ["#f2d91a", "#1a4dbf", "#1a4dbf", "#f2d91a", 0], ["#1a4dbf", "#f2d91a", "#1a4dbf", 0], "#e64d1a", ["#1a4dbf", "#f2d91a"], "square"],
	["kld", "4-3-3", "Counter-attack", ["#1a8c33", "#f2c21a", "#f5f5f5", "#1a8c33", 3], ["#f5f5f5", "#1a8c33", "#f5f5f5", 0], "#d91a8c", ["#f2c21a", "#1a8c33"], "diamond"],
]

## Squad template: 23 players per club.
const SQUAD_POSITIONS := [["GK"], ["GK"], ["GK"], ["CB"], ["CB"], ["CB"], ["CB"], ["LB", "LWB"], ["LB", "LM"], ["RB", "RWB"], ["RB", "CB"],
	["DM", "CM"], ["DM", "CB"], ["CM", "DM"], ["CM", "AM"], ["CM"], ["AM", "CM"], ["LW", "LM"], ["LW", "ST"], ["RW", "RM"], ["RW", "AM"],
	["ST"], ["ST", "LW"]]
## Rating offsets per position group (relative to the player's level).
const ARCHETYPES := {
	"GK": {"gk_diving": 4, "gk_handling": 3, "gk_reflexes": 5, "gk_positioning": 3, "gk_kicking": -6, "reactions": 2},
	"CB": {"tackling": 6, "marking": 6, "interceptions": 4, "strength": 6, "jumping": 5, "heading": 6, "finishing": -22, "long_shots": -18,
		"dribbling": -12, "crossing": -14, "agility": -10, "curve": -15, "sprint_speed": -6, "acceleration": -8},
	"FB": {"sprint_speed": 4, "acceleration": 4, "stamina": 6, "crossing": 2, "tackling": 1, "marking": 0, "finishing": -18, "heading": -8,
		"long_shots": -12, "strength": -5},
	"DM": {"tackling": 4, "interceptions": 6, "marking": 2, "stamina": 4, "strength": 3, "finishing": -15, "sprint_speed": -6, "dribbling": -6,
		"crossing": -8, "agility": -6},
	"CM": {"short_passing": 4, "long_passing": 3, "stamina": 5, "vision": 0, "finishing": -8, "tackling": -6, "marking": -8, "heading": -8},
	"AM": {"short_passing": 3, "dribbling": 4, "ball_control": 4, "agility": 3, "curve": 2, "tackling": -20, "marking": -22, "strength": -10, "heading": -12},
	"WM": {"crossing": 4, "sprint_speed": 4, "stamina": 4, "tackling": -10, "marking": -12, "heading": -12, "strength": -8},
	"W": {"sprint_speed": 6, "acceleration": 7, "dribbling": 5, "agility": 6, "balance": 4, "tackling": -24, "marking": -26, "interceptions": -20,
		"heading": -14, "strength": -12, "jumping": -6},
	"ST": {"finishing": 7, "shot_power": 4, "heading": 3, "composure": 3, "tackling": -26, "marking": -28, "interceptions": -20, "long_passing": -10,
		"crossing": -10, "stamina": -4},
}


static func build() -> FootballDB:
	var db := FootballDB.new()
	db.meta = {
		"schema_version": FootballDB.SCHEMA_VERSION, "name": "FOOTBALL 27 base database", "database_version": "1.0.0",
		"season": SEASON, "reference_date": REFERENCE_DATE,
		"rating_note": "All ratings are internally generated by FOOTBALL 27. They are not official ratings of any publisher or league.",
		"sources": [{"id": "f27-generated", "name": "FOOTBALL 27 procedural generator (scripts/data/db_generator.gd)",
			"licence": "Original content of this project", "season": SEASON, "retrieved": REFERENCE_DATE,
			"description": "Fictional nations, clubs, players, stadiums, kits and crests. No real-world squad data."}],
	}
	for n in NATIONS:
		db.nations[n[0]] = {"id": n[0], "name": n[1], "code": n[2], "fictional": true, "data_source": "f27-generated"}
	var rng := RandomNumberGenerator.new()
	rng.seed = 270027
	var used_names := {}
	var next_id := [1]
	for c in CLUBS:
		var league := str(c[3])
		var home_nation := "abn" if league == "abn_pd" else "val"
		db.stadiums["st_" + str(c[0])] = {"id": "st_" + str(c[0]), "name": c[8], "city": c[7], "nation": home_nation,
			"capacity": c[10], "style": c[9], "fictional": true}
		var tid := "c_" + str(c[0])
		var t := {"id": tid, "kind": "club", "name": c[1], "short_name": c[2], "nation": home_nation, "league": league,
			"city": c[7], "stadium": "st_" + str(c[0]), "formation": c[5], "tactics": c[6], "fictional": true,
			"data_source": "f27-generated", "squad": {"starting": [], "bench": [], "reserves": []}, "captain": "", "takers": {}}
		db.teams[tid] = t
		db.team_order.append(tid)
		db.kits[tid] = _kit(c[11], c[12], c[13], c[14], c[15], c[2])
		var squad: Array = []
		var numbers := {}
		for i in SQUAD_POSITIONS.size():
			var nat := _pick_nation(rng, home_nation)
			var depth := 0.0 if i in [0, 3, 4, 7, 9, 11, 13, 14, 17, 19, 21] else (-4.0 if i in [1, 5, 8, 10, 12, 15, 16, 18, 20, 22] else -9.0)
			var r := _make_player(rng, db, next_id, used_names, nat, SQUAD_POSITIONS[i], float(c[4]) + depth)
			r.club_id = tid
			r.shirt_number = _shirt_number(rng, r.primary_position(), numbers)
			squad.append(r.id)
		t["squad"]["reserves"] = squad
		db.auto_pick(tid)
	# Make sure every national team can field three keepers.
	for nt in NATIONALS:
		_ensure_keepers(db, str(nt[0]), rng)
	for nt in NATIONALS:
		var nid := str(nt[0])
		var tid2 := "n_" + nid
		var nation_name := str(db.nations[nid]["name"])
		var pool: Array = []
		for pid in db.players:
			if (db.players[pid] as PlayerRecord).nationality == nid:
				pool.append(pid)
		pool.sort_custom(func(a: String, b: String) -> bool: return (db.players[a] as PlayerRecord).overall > (db.players[b] as PlayerRecord).overall)
		var keepers: Array = pool.filter(func(id: String) -> bool: return (db.players[id] as PlayerRecord).is_keeper()).slice(0, 3)
		var outfield: Array = pool.filter(func(id: String) -> bool: return not (db.players[id] as PlayerRecord).is_keeper()).slice(0, 20)
		db.teams[tid2] = {"id": tid2, "kind": "national", "name": nation_name, "short_name": db.nations[nid]["code"], "nation": nid,
			"stadium": _national_stadium(db, nid), "formation": nt[1], "tactics": nt[2], "fictional": true, "data_source": "f27-generated",
			"squad": {"starting": [], "bench": [], "reserves": keepers + outfield}, "captain": "", "takers": {}}
		db.team_order.append(tid2)
		db.kits[tid2] = _kit(nt[3], nt[4], nt[5], nt[6], nt[7], db.nations[nid]["code"])
		db.auto_pick(tid2)
	# Competitions (data only for now).
	for lg in LEAGUES:
		var c2: Dictionary = lg.duplicate()
		c2["season"] = SEASON
		c2["teams"] = db.clubs().filter(func(id: String) -> bool: return db.teams[id]["league"] == lg["id"])
		c2["fictional"] = true
		c2["status"] = "data only (competition mode in development)"
		db.competitions[c2["id"]] = c2
	var ranked: Dictionary = {}
	for lg in LEAGUES:
		var ids: Array = db.competitions[lg["id"]]["teams"].duplicate()
		ids.sort_custom(func(a: String, b: String) -> bool: return db.team_rating(a) > db.team_rating(b))
		ranked[lg["id"]] = ids
	db.competitions["ccc"] = {"id": "ccc", "name": "Continental Champions Cup", "type": "continental_club", "season": SEASON,
		"format": "two groups of three, then semi-finals and final", "teams": ranked["abn_pd"].slice(0, 4) + ranked["val_pr"].slice(0, 2),
		"fictional": true, "status": "data only (competition mode in development)"}
	var nts: Array = db.national_teams()
	db.competitions["nch"] = {"id": "nch", "name": "Nations Championship", "type": "international", "season": SEASON,
		"format": "single round-robin, top two meet in the final", "teams": nts, "fictional": true,
		"status": "data only (competition mode in development)"}
	return db


static func _kit(home: Array, away: Array, keeper: String, boots: Array, crest_shape: String, short: String) -> Dictionary:
	return {
		"home": {"primary": home[0], "secondary": home[1], "trim": home[1], "shorts": home[2], "socks": home[3], "pattern": home[4]},
		"away": {"primary": away[0], "secondary": away[1], "shorts": away[2], "pattern": away[3]},
		"keeper": {"primary": keeper},
		"boots": {"color": boots[0], "accent": boots[1]},
		"crest": {"shape": crest_shape, "primary": home[0], "secondary": home[1], "text": short, "fictional": true},
	}


static func _national_stadium(db: FootballDB, nid: String) -> String:
	var best := ""
	var cap := 0
	for sid in db.stadiums:
		var s: Dictionary = db.stadiums[sid]
		if s["nation"] == nid and int(s["capacity"]) > cap:
			cap = int(s["capacity"])
			best = sid
	if best == "":
		best = "st_n_" + nid
		db.stadiums[best] = {"id": best, "name": "%s National Stadium" % db.nations[nid]["name"], "city": db.nations[nid]["name"] + " City",
			"nation": nid, "capacity": 64000, "style": "international", "fictional": true}
	return best


static func _pick_nation(rng: RandomNumberGenerator, home: String) -> String:
	var r := rng.randf()
	if r < 0.55:
		return home
	if r < 0.67:
		return "esm"
	if r < 0.79:
		return "kld"
	var others := ["abn", "val", "crv", "srt", "tmr", "nvr"]
	others.erase(home)
	return others[rng.randi() % others.size()]


static func _pool_of(nid: String) -> String:
	for n in NATIONS:
		if n[0] == nid:
			return n[3]
	return "north"


static func _make_player(rng: RandomNumberGenerator, db: FootballDB, next_id: Array, used: Dictionary, nat: String, pos: Array, level: float) -> PlayerRecord:
	var r := PlayerRecord.new()
	r.id = "P%05d" % next_id[0]
	next_id[0] += 1
	r.nationality = nat
	var pool: Array = NAME_POOLS[_pool_of(nat)]
	for attempt in 40:
		r.first_name = pool[0][rng.randi() % pool[0].size()]
		r.last_name = str(pool[1][rng.randi() % pool[1].size()]) + str(pool[2][rng.randi() % pool[2].size()])
		if not used.has(r.full_name()):
			break
	used[r.full_name()] = true
	r.positions = PackedStringArray(pos)
	var prim := r.primary_position()
	var grp := PlayerRecord.position_group(prim)
	# Age 17..35, DOB in the year before the reference date.
	var age := clampi(int(round(rng.randfn(26.0, 4.2))), 17, 36)
	if level < 66.0:
		age = clampi(age - 4, 17, 36)
	r.date_of_birth = "%04d-%02d-%02d" % [2026 - age - (1 if rng.randf() < 0.42 else 0), rng.randi_range(1, 12), rng.randi_range(1, 28)]
	var h_mean: float = {"GK": 189.0, "CB": 187.0, "ST": 183.0, "W": 176.0, "WM": 177.0, "AM": 177.0}.get(grp, 180.0)
	r.height_cm = clampi(int(round(rng.randfn(h_mean, 5.0))), 165, 203)
	r.weight_kg = clampi(int(round((r.height_cm - 100) * rng.randf_range(0.86, 1.0) + rng.randfn(0.0, 2.0))), 58, 98)
	var lefty := 0.5 if prim in ["LB", "LW", "LWB", "LM"] else 0.18
	r.preferred_foot = "left" if rng.randf() < lefty else "right"
	r.weak_foot = clampi(int(round(rng.randfn(3.0, 0.8))), 1, 5)
	# Ratings: level + archetype + noise, then shifted so the overall hits the level.
	var lv := level + rng.randfn(0.0, 3.0)
	var arch: Dictionary = ARCHETYPES[grp]
	for k in PlayerRecord.ATTR_KEYS:
		var base := lv
		if k.begins_with("gk_"):
			base = lv - 45.0 if grp != "GK" else lv
		elif grp == "GK":
			base = lv - 28.0
		r.attributes[k] = base + float(arch.get(k, 0)) + rng.randfn(0.0, 4.5)
	var target := lv
	var ov := _raw_rating(r, prim)
	for k in PlayerRecord.ATTR_KEYS:
		r.attributes[k] = clampi(int(round(float(r.attributes[k]) + target - ov)), 15, 96)
	r.overall = r.compute_overall()
	var growth := maxf(0.0, 27.0 - age) * rng.randf_range(0.8, 2.6)
	r.potential = clampi(int(round(r.overall + growth)), r.overall, 94)
	r.rating_source = "internal"
	r.data_source = "f27-generated"
	db.players[r.id] = r
	# Appearance: seed + explicit, editable values; ethnicity follows the name pool.
	var look_seed := rng.randi_range(1, 2000000000)
	var look := CharacterLook.generate(look_seed, grp == "GK")
	var ap := CharacterLook.appearance_of(look)
	var tend: Dictionary = POOL_LOOKS[_pool_of(nat)]
	var x := rng.randf()
	var acc := 0.0
	for eth in tend:
		acc += float(tend[eth])
		if x <= acc:
			ap["ethnicity"] = eth
			break
	if ap["ethnicity"] != look.ethnicity:
		var group: String = ap["ethnicity"] if ap["ethnicity"] != "mixed" else "african"
		var skins: Array = CharacterLook.SKINS[group]
		ap["skin"] = skins[rng.randi() % skins.size()]
		if ap["ethnicity"] in ["african", "asian"] and str(ap["hair_color"]) != "#0f0b09":
			ap["hair_color"] = "#0f0b09"
		if ap["ethnicity"] != "caucasian" and not str(ap["eye"]) in ["brown", "brownlight"]:
			ap["eye"] = "brown"
	db.appearances[r.id] = ap
	return r


static func _raw_rating(r: PlayerRecord, pos: String) -> float:
	var w: Dictionary = PlayerRecord.OVERALL_WEIGHTS[PlayerRecord.position_group(pos)]
	var s := 0.0
	var t := 0.0
	for k in w:
		s += float(r.attributes[k]) * float(w[k])
		t += float(w[k])
	return s / t


static func _shirt_number(rng: RandomNumberGenerator, pos: String, used: Dictionary) -> int:
	var prefs := {"GK": [1, 13, 25, 31], "CB": [4, 5, 6, 15, 23, 26], "LB": [3, 12, 28], "RB": [2, 22, 24], "DM": [6, 16, 18, 21],
		"CM": [8, 14, 16, 20], "AM": [10, 19, 17], "LW": [11, 7, 27], "RW": [7, 17, 29], "ST": [9, 19, 39, 18]}
	for n in prefs.get(pos, []):
		if not used.has(n):
			used[n] = true
			return n
	for n in range(2, 99):
		if not used.has(n) and rng.randf() < 0.5:
			used[n] = true
			return n
	for n in range(2, 99):
		if not used.has(n):
			used[n] = true
			return n
	return 99


## Converts outfield-heavy nations' surplus keepers if a national team lacks three.
static func _ensure_keepers(db: FootballDB, nid: String, _rng: RandomNumberGenerator) -> void:
	var have := 0
	for pid in db.players:
		var r: PlayerRecord = db.players[pid]
		if r.nationality == nid and r.is_keeper():
			have += 1
	if have >= 3:
		return
	var ids := db.players.keys()
	ids.sort()
	for pid in ids:
		if have >= 3:
			break
		var r2: PlayerRecord = db.players[pid]
		if r2.is_keeper() and not r2.nationality in ["abn", "val", "esm", "kld"]:
			r2.nationality = nid   # dual national, chose this country
			have += 1
