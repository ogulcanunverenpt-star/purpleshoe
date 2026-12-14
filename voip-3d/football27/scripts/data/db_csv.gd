class_name DBCsv
extends RefCounted
## CSV / JSON import and export for the football database (see DATABASE.md).
## Export writes one CSV per table. Import merges any subset of those files
## (or the database JSON files) into a copy of a database, checks provenance
## and validates; the caller saves only if there are no errors.

const PLAYER_COLS := ["id", "first_name", "last_name", "known_as", "nationality", "date_of_birth", "height_cm", "weight_kg",
	"preferred_foot", "weak_foot", "positions", "shirt_number", "overall", "potential", "rating_source", "data_source", "club_id"]
const APPEARANCE_COLS := ["player_id", "look_seed", "ethnicity", "skin", "hair", "hair_color", "eye", "brow", "beard"]
const TEAM_COLS := ["id", "kind", "name", "short_name", "nation", "league", "city", "stadium", "formation", "tactics",
	"captain", "penalty_taker", "free_kick_taker", "corner_taker", "data_source"]
const SQUAD_COLS := ["team_id", "player_id", "part", "order"]
const KIT_COLS := ["team_id", "item", "primary", "secondary", "trim", "shorts", "socks", "pattern", "color", "accent", "shape", "text"]
const NATION_COLS := ["id", "name", "code", "data_source"]
const STADIUM_COLS := ["id", "name", "city", "nation", "capacity", "style"]
const COMPETITION_COLS := ["id", "name", "type", "nation", "season", "format", "teams", "status"]
const SOURCE_COLS := ["id", "name", "licence", "season", "retrieved", "url", "description"]


# ------------------------------------------------------------------ export
static func export_csv(db: FootballDB, dir: String) -> Error:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	var rows: Array = []
	var ids := db.players.keys()
	ids.sort()
	for id in ids:
		var r: PlayerRecord = db.players[id]
		var row := [r.id, r.first_name, r.last_name, r.known_as, r.nationality, r.date_of_birth, r.height_cm, r.weight_kg,
			r.preferred_foot, r.weak_foot, ";".join(r.positions), r.shirt_number, r.overall, r.potential, r.rating_source, r.data_source, r.club_id]
		for k in PlayerRecord.ATTR_KEYS:
			row.append(r.attr(k))
		rows.append(row)
	var err := _write(dir + "/players.csv", PLAYER_COLS + PlayerRecord.ATTR_KEYS, rows)
	rows = []
	for id in ids:
		var ap: Dictionary = db.appearances.get(id, {})
		rows.append([id, ap.get("look_seed", 0), ap.get("ethnicity", ""), ap.get("skin", ""), ap.get("hair", ""),
			ap.get("hair_color", ""), ap.get("eye", ""), ap.get("brow", ""), ap.get("beard", 0)])
	err = maxi(err, _write(dir + "/appearances.csv", APPEARANCE_COLS, rows))
	rows = []
	var sq_rows: Array = []
	var kit_rows: Array = []
	for tid in db.team_order:
		var t: Dictionary = db.teams[tid]
		var tk: Dictionary = t.get("takers", {})
		rows.append([tid, t.get("kind", ""), t.get("name", ""), t.get("short_name", ""), t.get("nation", ""), t.get("league", ""),
			t.get("city", ""), t.get("stadium", ""), t.get("formation", ""), t.get("tactics", ""), t.get("captain", ""),
			tk.get("penalty", ""), tk.get("free_kick", ""), tk.get("corner", ""), t.get("data_source", "")])
		for part in ["starting", "bench", "reserves"]:
			var arr: Array = db.squad_part(tid, part)
			for i in arr.size():
				sq_rows.append([tid, arr[i], part, i + 1])
		var k: Dictionary = db.kits.get(tid, {})
		for item in ["home", "away", "keeper", "boots", "crest"]:
			var d: Dictionary = k.get(item, {})
			kit_rows.append([tid, item, d.get("primary", ""), d.get("secondary", ""), d.get("trim", ""), d.get("shorts", ""),
				d.get("socks", ""), (int(d["pattern"]) if d.has("pattern") else ""), d.get("color", ""), d.get("accent", ""), d.get("shape", ""), d.get("text", "")])
	err = maxi(err, _write(dir + "/teams.csv", TEAM_COLS, rows))
	err = maxi(err, _write(dir + "/squads.csv", SQUAD_COLS, sq_rows))
	err = maxi(err, _write(dir + "/kits.csv", KIT_COLS, kit_rows))
	rows = []
	for id in _sorted(db.nations):
		var n: Dictionary = db.nations[id]
		rows.append([id, n.get("name", ""), n.get("code", ""), n.get("data_source", "")])
	err = maxi(err, _write(dir + "/nations.csv", NATION_COLS, rows))
	rows = []
	for id in _sorted(db.stadiums):
		var s: Dictionary = db.stadiums[id]
		rows.append([id, s.get("name", ""), s.get("city", ""), s.get("nation", ""), s.get("capacity", 0), s.get("style", "")])
	err = maxi(err, _write(dir + "/stadiums.csv", STADIUM_COLS, rows))
	rows = []
	for id in _sorted(db.competitions):
		var c: Dictionary = db.competitions[id]
		rows.append([id, c.get("name", ""), c.get("type", ""), c.get("nation", ""), c.get("season", ""), c.get("format", ""),
			";".join(PackedStringArray(c.get("teams", []))), c.get("status", "")])
	err = maxi(err, _write(dir + "/competitions.csv", COMPETITION_COLS, rows))
	rows = []
	for s2 in db.meta.get("sources", []):
		rows.append([s2.get("id", ""), s2.get("name", ""), s2.get("licence", ""), s2.get("season", ""), s2.get("retrieved", ""),
			s2.get("url", ""), s2.get("description", "")])
	err = maxi(err, _write(dir + "/sources.csv", SOURCE_COLS, rows))
	return err as Error


static func export_json(db: FootballDB, dir: String) -> Error:
	return db.save_dir(dir)


static func _sorted(d: Dictionary) -> Array:
	var k := d.keys()
	k.sort()
	return k


static func _write(path: String, header: Array, rows: Array) -> Error:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_csv_line(PackedStringArray(header))
	for r in rows:
		var line := PackedStringArray()
		for v in r:
			line.append(str(v))
		f.store_csv_line(line)
	f.close()
	return OK


# ------------------------------------------------------------------ import
## Reads a CSV with a header row → Array of Dictionaries (column → text).
static func read_csv(path: String) -> Array:
	var out: Array = []
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return out
	var header := f.get_csv_line()
	for i in header.size():
		header[i] = header[i].strip_edges().trim_prefix("﻿")
	while not f.eof_reached():
		var line := f.get_csv_line()
		if line.size() == 1 and line[0].strip_edges() == "":
			continue
		var row := {}
		for i in mini(line.size(), header.size()):
			row[header[i]] = line[i].strip_edges()
		out.append(row)
	return out


## Merges the files found in `dir` into a copy of `base`.
## Returns {"db": FootballDB, "errors": PackedStringArray, "log": PackedStringArray}.
static func import_dir(base: FootballDB, dir: String) -> Dictionary:
	var db := base.duplicate_db()
	var errors := PackedStringArray()
	var msgs := PackedStringArray()
	if dir == "" or not DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(dir)):
		errors.append("import folder not found: %s" % dir)
		return {"db": db, "errors": errors, "log": msgs}
	var touched_players := {}
	var touched_teams := {}
	# --- sources first (provenance for everything else)
	var srcs: Array = _rows(dir, "sources", msgs)
	var meta_sources: Array = db.meta.get("sources", [])
	for s in srcs:
		var sid := str(s.get("id", ""))
		if sid == "":
			continue
		var found := false
		for i in meta_sources.size():
			if meta_sources[i]["id"] == sid:
				meta_sources[i] = _merge(meta_sources[i], s)
				found = true
		if not found:
			meta_sources.append(s)
	db.meta["sources"] = meta_sources
	# --- nations, stadiums, competitions
	for n in _rows(dir, "nations", msgs):
		var id := str(n.get("id", ""))
		if id != "":
			db.nations[id] = _merge(db.nations.get(id, {"fictional": false}), n)
	for s in _rows(dir, "stadiums", msgs):
		var id2 := str(s.get("id", ""))
		if id2 != "":
			var st := _merge(db.stadiums.get(id2, {}), s)
			st["capacity"] = int(st.get("capacity", 0))
			db.stadiums[id2] = st
	for c in _rows(dir, "competitions", msgs):
		var id3 := str(c.get("id", ""))
		if id3 != "":
			var comp := _merge(db.competitions.get(id3, {}), c)
			if comp.get("teams") is String:
				comp["teams"] = Array(str(comp["teams"]).split(";", false))
			db.competitions[id3] = comp
	# --- players (biography + ratings); club moves handled after squads
	var club_moves := {}
	for row in _rows(dir, "players", msgs):
		var id4 := str(row.get("id", ""))
		if id4 == "":
			errors.append("players: row without id")
			continue
		if str(row.get("data_source", "")) == "":
			errors.append("players: row %s has no data_source — every imported row must name its source (sources.csv)" % id4)
		var cur: PlayerRecord = db.players.get(id4)
		var d := cur.to_dict() if cur != null else {"id": id4, "attributes": {}, "club_id": ""}
		var old_club := str(d.get("club_id", ""))
		for k in row:
			var v = row[k]
			if str(v) == "" and k != "known_as" and k != "club_id":
				continue
			if k in PlayerRecord.ATTR_KEYS:
				d["attributes"][k] = int(v)
			elif k == "positions":
				d["positions"] = Array(str(v).split(";", false))
			elif k in ["height_cm", "weight_kg", "weak_foot", "shirt_number", "overall", "potential"]:
				d[k] = int(v)
			elif k in PLAYER_COLS:
				d[k] = v
		var ratings_changed := false
		for k in PlayerRecord.ATTR_KEYS:
			if row.has(k) and str(row[k]) != "":
				ratings_changed = true
		if str(row.get("overall", "")) == "" and ratings_changed:
			d["overall"] = 0   # recomputed from the attributes
		var r := PlayerRecord.from_dict(d)
		r.club_id = old_club
		db.players[id4] = r
		touched_players[id4] = true
		if row.has("club_id") and str(row["club_id"]) != old_club:
			club_moves[id4] = str(row["club_id"])
	for row in _rows(dir, "appearances", msgs):
		var pid := str(row.get("player_id", ""))
		if pid == "":
			continue
		var ap: Dictionary = db.appearances.get(pid, {}).duplicate()
		for k in row:
			if k == "player_id" or (str(row[k]) == "" and k != "hair"):
				continue
			ap[k] = int(row[k]) if k in ["look_seed", "beard"] else row[k]
		db.appearances[pid] = ap
	# --- teams
	for row in _rows(dir, "teams", msgs):
		var tid := str(row.get("id", ""))
		if tid == "":
			errors.append("teams: row without id")
			continue
		if str(row.get("data_source", "")) == "":
			errors.append("teams: row %s has no data_source — every imported row must name its source (sources.csv)" % tid)
		var t: Dictionary = db.teams.get(tid, {"id": tid, "kind": "club", "squad": {"starting": [], "bench": [], "reserves": []}, "takers": {}})
		for k in row:
			if str(row[k]) == "":
				continue
			match k:
				"penalty_taker": t["takers"]["penalty"] = row[k]
				"free_kick_taker": t["takers"]["free_kick"] = row[k]
				"corner_taker": t["takers"]["corner"] = row[k]
				_: t[k] = row[k]
		if not db.teams.has(tid):
			db.team_order.append(tid)
		db.teams[tid] = t
		touched_teams[tid] = true
	# --- kits
	for row in _rows(dir, "kits", msgs):
		var tid2 := str(row.get("team_id", ""))
		var item := str(row.get("item", ""))
		if tid2 == "" or item == "":
			continue
		var k: Dictionary = db.kits.get(tid2, {})
		var d2: Dictionary = k.get(item, {})
		for col in row:
			if col in ["team_id", "item"] or str(row[col]) == "":
				continue
			d2[col] = int(row[col]) if col == "pattern" else row[col]
		k[item] = d2
		db.kits[tid2] = k
	# --- squads: rebuild the lists of every team present in squads.csv
	var sq_rows: Array = _rows(dir, "squads", msgs)
	var new_squads := {}
	for row in sq_rows:
		var tid3 := str(row.get("team_id", ""))
		var part := str(row.get("part", "reserves"))
		if not part in ["starting", "bench", "reserves"]:
			errors.append("squads: unknown part '%s'" % part)
			continue
		if not new_squads.has(tid3):
			new_squads[tid3] = {"starting": [], "bench": [], "reserves": []}
		new_squads[tid3][part].append([int(row.get("order", 999)), str(row.get("player_id", ""))])
	for tid4 in new_squads:
		if not db.teams.has(tid4):
			errors.append("squads: unknown team %s" % tid4)
			continue
		var sq := {}
		for part2 in ["starting", "bench", "reserves"]:
			var lst: Array = new_squads[tid4][part2]
			lst.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
			sq[part2] = lst.map(func(e: Array) -> String: return e[1])
		db.teams[tid4]["squad"] = sq
		touched_teams[tid4] = true
		if str(db.teams[tid4].get("kind", "club")) == "club":
			# Previous members not listed any more become free agents; listed players join.
			for pid2 in db.players:
				var r2: PlayerRecord = db.players[pid2]
				if r2.club_id == tid4:
					r2.club_id = ""
			for part3 in sq:
				for pid3 in sq[part3]:
					if db.players.has(pid3):
						for other in db.clubs():
							if other != tid4 and not new_squads.has(other):
								for part4 in ["starting", "bench", "reserves"]:
									(db.teams[other]["squad"][part4] as Array).erase(pid3)
						(db.players[pid3] as PlayerRecord).club_id = tid4
	# --- remaining club changes from players.csv → transfers
	for pid4 in club_moves:
		var r3: PlayerRecord = db.players[pid4]
		if new_squads.has(club_moves[pid4]) or new_squads.has(r3.club_id):
			continue
		var msg := db.transfer(pid4, club_moves[pid4])
		if msg != "":
			errors.append("%s: transfer to '%s' failed: %s" % [pid4, club_moves[pid4], msg])
		else:
			msgs.append("%s moved to %s" % [pid4, club_moves[pid4] if club_moves[pid4] != "" else "free agency"])
	for tid5 in touched_teams:
		db._fix_roles(tid5)
	# --- provenance: every imported record names a documented source
	var known := {}
	for s in db.meta.get("sources", []):
		known[str(s.get("id", ""))] = s
	for pid5 in touched_players:
		var r4: PlayerRecord = db.players[pid5]
		errors.append_array(_check_source(known, r4.data_source, "player %s data_source" % pid5))
		if r4.rating_source != "internal":
			errors.append_array(_check_source(known, r4.rating_source, "player %s rating_source" % pid5))
	for tid6 in touched_teams:
		errors.append_array(_check_source(known, str(db.teams[tid6].get("data_source", "")), "team %s data_source" % tid6))
	errors.append_array(db.validate())
	msgs.append("merged %d player(s), %d team(s) from %s" % [touched_players.size(), touched_teams.size(), dir])
	return {"db": db, "errors": errors, "log": msgs}


static func _check_source(known: Dictionary, sid: String, what: String) -> PackedStringArray:
	var e := PackedStringArray()
	if sid == "":
		e.append("%s is empty — every imported record must name its source (sources.csv)" % what)
	elif not known.has(sid):
		e.append("%s '%s' is not listed in sources.csv" % [what, sid])
	else:
		var s: Dictionary = known[sid]
		for f in ["licence", "season", "retrieved"]:
			if str(s.get(f, "")) == "":
				e.append("source '%s' has no %s" % [sid, f])
	return e


## Rows of `name`.csv, or of `name`.json (database format) if there is no CSV.
static func _rows(dir: String, name: String, msgs: PackedStringArray) -> Array:
	var csv := dir + "/" + name + ".csv"
	if FileAccess.file_exists(csv):
		var rows := read_csv(csv)
		msgs.append("%s.csv: %d row(s)" % [name, rows.size()])
		return rows
	var js := dir + "/" + name + ".json"
	if not FileAccess.file_exists(js):
		return []
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(js))
	var out: Array = []
	match name:
		"players":
			for d in (data if data is Array else []):
				var row := {}
				for k in d:
					if k == "attributes":
						for ak in d[k]:
							row[ak] = str(d[k][ak])
					elif k == "positions":
						row[k] = ";".join(PackedStringArray(d[k]))
					else:
						row[k] = str(d[k])
				out.append(row)
		"appearances":
			if data is Dictionary:
				for pid in data:
					var row2 := {"player_id": pid}
					for k in data[pid]:
						row2[k] = str(data[pid][k])
					out.append(row2)
		"teams":
			for d in (data if data is Array else []):
				var row3 := {}
				for k in d:
					if k == "takers":
						row3["penalty_taker"] = str(d[k].get("penalty", ""))
						row3["free_kick_taker"] = str(d[k].get("free_kick", ""))
						row3["corner_taker"] = str(d[k].get("corner", ""))
					elif k != "squad":
						row3[k] = str(d[k])
				out.append(row3)
		"squads":
			pass
		"kits":
			if data is Dictionary:
				for tid in data:
					for item in data[tid]:
						var row4 := {"team_id": tid, "item": item}
						for k in data[tid][item]:
							row4[k] = str(data[tid][item][k])
						out.append(row4)
		"sources":
			pass
		_:
			for d in (data if data is Array else []):
				var row5 := {}
				for k in d:
					row5[k] = ";".join(PackedStringArray(d[k])) if d[k] is Array else str(d[k])
				out.append(row5)
	if name == "squads" or name == "sources":
		# Squads and sources come from teams.json / meta.json in JSON form.
		if name == "squads" and FileAccess.file_exists(dir + "/teams.json"):
			var tl: Variant = JSON.parse_string(FileAccess.get_file_as_string(dir + "/teams.json"))
			for t in (tl if tl is Array else []):
				for part in ["starting", "bench", "reserves"]:
					var arr: Array = t.get("squad", {}).get(part, [])
					for i in arr.size():
						out.append({"team_id": str(t["id"]), "player_id": str(arr[i]), "part": part, "order": str(i + 1)})
		if name == "sources" and FileAccess.file_exists(dir + "/meta.json"):
			var m: Variant = JSON.parse_string(FileAccess.get_file_as_string(dir + "/meta.json"))
			if m is Dictionary:
				for s in m.get("sources", []):
					out.append(s)
	msgs.append("%s.json: %d row(s)" % [name, out.size()])
	return out


static func _merge(base: Dictionary, row: Dictionary) -> Dictionary:
	var d := base.duplicate(true)
	for k in row:
		if str(row[k]) != "":
			d[k] = row[k]
	return d


## Removes the user's edited database (the shipped one is used again).
static func delete_user_copy() -> int:
	var n := 0
	for f in FootballDB.FILES:
		var p: String = FootballDB.USER_DIR + "/" + str(f)
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
			n += 1
	return n
