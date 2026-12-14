extends TestBase
## Football database: shipped data validity and labelling, player records,
## attributes with real gameplay effects, team conversion and set-piece roles,
## squad editing (auto-pick, swap, transfer), CSV / JSON import and export
## with provenance checks, appearance data, and in-match substitutions.

const DT := 1.0 / 120.0


func _db() -> FootballDB:
	return FootballDB.load_dir(FootballDB.BASE_DIR)


func test_shipped_database_is_valid_and_labelled() -> void:
	var db := _db()
	check(db != null, "base database loads")
	var errs := db.validate()
	check(errs.is_empty(), "base database validates (%s)" % "; ".join(errs.slice(0, 3)))
	check(db.clubs().size() >= 14 and db.national_teams().size() >= 4, "14 clubs and 4 national teams")
	check(db.players.size() >= 300, "300+ players (%d)" % db.players.size())
	check(db.competitions.size() >= 4, "leagues, continental and international competitions")
	var internal := true
	for id in db.players:
		if (db.players[id] as PlayerRecord).rating_source != "internal":
			internal = false
	check(internal, "every shipped rating is labelled internal")
	check(str(db.meta.get("rating_note", "")).contains("not official"), "meta states ratings are not official")
	var fictional := true
	for id in db.teams:
		fictional = fictional and bool(db.teams[id].get("fictional", false))
	for id in db.nations:
		fictional = fictional and bool(db.nations[id].get("fictional", false))
	check(fictional, "all shipped teams and nations are fictional")
	var src: Array = db.meta.get("sources", [])
	check(src.size() >= 1 and str(src[0].get("season", "")) != "" and str(src[0].get("retrieved", "")) != "", "source, season and date recorded")
	# Determinism of the generator.
	var a := DBGenerator.build()
	var b := DBGenerator.build()
	check(JSON.stringify((a.players["P00042"] as PlayerRecord).to_dict()) == JSON.stringify((b.players["P00042"] as PlayerRecord).to_dict()), "generator is deterministic")
	check(JSON.stringify((a.players["P00042"] as PlayerRecord).to_dict()) == JSON.stringify((db.players["P00042"] as PlayerRecord).to_dict()), "shipped files match the generator")
	done()


func test_player_record_fields_and_overall() -> void:
	var db := _db()
	var r: PlayerRecord = db.players["P00010"]
	for k in ["id", "first_name", "last_name", "nationality", "date_of_birth", "height_cm", "weight_kg", "preferred_foot",
			"positions", "shirt_number", "overall", "potential", "attributes"]:
		check(r.to_dict().has(k), "record has %s" % k)
	check(r.attributes.size() == PlayerRecord.ATTR_KEYS.size(), "all %d attributes present" % PlayerRecord.ATTR_KEYS.size())
	var copy := PlayerRecord.from_dict(r.to_dict())
	check(JSON.stringify(copy.to_dict()) == JSON.stringify(r.to_dict()), "record round-trips through a dictionary")
	var t := PlayerRecord.new()
	t.date_of_birth = "2000-08-02"
	check(t.age("2026-08-01") == 25 and t.age("2026-08-02") == 26, "age changes on the birthday")
	# Overall weights the position's key skills.
	var s := PlayerRecord.from_dict({"id": "X", "positions": ["ST"], "attributes": {"finishing": 95}})
	var c := PlayerRecord.from_dict({"id": "Y", "positions": ["CB"], "attributes": {"finishing": 95}})
	check(s.overall > c.overall, "finishing raises a striker's overall more than a centre-back's")
	check(s.rating_at("ST") > s.rating_at("CB"), "rating depends on the role")
	var a := r.to_attributes()
	check(a.pace == r.attr("sprint_speed") and a.crossing == r.attr("crossing") and a.gk_kicking == r.attr("gk_kicking"), "database ratings drive PlayerAttributes")
	check(a.left_footed == (r.preferred_foot == "left") and a.weak_foot == r.weak_foot, "foot and weak foot carried over")
	done()


# ------------------------------------------------------------------ attribute effects
func _shot_spread(attrs: PlayerAttributes, kind: int, from: Vector3, ball_off: Vector3, opp_at: Vector3 = Vector3.INF, target := Vector3.INF) -> float:
	var dirs: Array[Vector3] = []
	for i in 60:
		var ball := Ball.new()
		ball.world = BallWorld.create_stadium()
		var ctx := SimContext.new(ball, 1000 + i)
		var p := FootballPlayer.new()
		p.setup(FootballPlayer.Role.OUTFIELD, 0, attrs, "K", 9)
		p.position = from
		p.facing = Vector3(1, 0, 0)
		ctx.add_player(p)
		if opp_at != Vector3.INF:
			var o := FootballPlayer.new()
			o.setup(FootballPlayer.Role.OUTFIELD, 1, PlayerAttributes.new(), "O", 4)
			o.position = opp_at
			ctx.add_player(o)
		ball.state.set_state(from + ball_off + Vector3(0, BallPhysics.RADIUS, 0))
		var req := KickRequest.make(kind, 0.7, Vector3(1, 0, 0))
		if target != Vector3.INF:
			req = req.with_target(target)
		var res := KickPlanner.plan(p, req, ctx)
		dirs.append(res.velocity.normalized())
		p.free()
	var mean := Vector3.ZERO
	for d in dirs:
		mean += d
	mean /= dirs.size()
	var s := 0.0
	for d in dirs:
		s += (d - mean).length_squared()
	return sqrt(s / dirs.size())


func _attrs(over: Dictionary) -> PlayerAttributes:
	var a := PlayerAttributes.new()
	for k in over:
		a.set(k, over[k])
	return a


func test_new_attributes_change_gameplay() -> void:
	var far := Vector3(FieldDims.HALF_LENGTH - 27.0, 0, 0)
	var near := Vector3(FieldDims.HALF_LENGTH - 11.0, 0, 0)
	var ahead := Vector3(0.45, 0, 0)
	# Long shots: matter from range, not close in.
	var ls_lo := _shot_spread(_attrs({"long_shots": 30, "finishing": 70}), KickRequest.Kind.SHOT, far, ahead)
	var ls_hi := _shot_spread(_attrs({"long_shots": 95, "finishing": 70}), KickRequest.Kind.SHOT, far, ahead)
	check(ls_hi < ls_lo * 0.75, "long shots: 27 m shots far more accurate (%.4f vs %.4f)" % [ls_hi, ls_lo])
	var cl_lo := _shot_spread(_attrs({"long_shots": 30, "finishing": 70}), KickRequest.Kind.SHOT, near, ahead)
	var cl_hi := _shot_spread(_attrs({"long_shots": 95, "finishing": 70}), KickRequest.Kind.SHOT, near, ahead)
	near_eq(cl_hi, cl_lo, "long shots do not change 11 m finishing")
	# Crossing.
	var wide := Vector3(FieldDims.HALF_LENGTH - 14.0, 0, -28.0)
	var cr_lo := _shot_spread(_attrs({"crossing": 30}), KickRequest.Kind.CROSS, wide, ahead, Vector3.INF, Vector3(FieldDims.HALF_LENGTH - 8.0, 0, 0))
	var cr_hi := _shot_spread(_attrs({"crossing": 95}), KickRequest.Kind.CROSS, wide, ahead, Vector3.INF, Vector3(FieldDims.HALF_LENGTH - 8.0, 0, 0))
	check(cr_hi < cr_lo * 0.75, "crossing: deliveries more accurate (%.4f vs %.4f)" % [cr_hi, cr_lo])
	# Composure: only under pressure.
	var opp := Vector3(FieldDims.HALF_LENGTH - 26.0, 0, 0.9)
	var cp_lo := _shot_spread(_attrs({"composure": 25}), KickRequest.Kind.SHOT, far, ahead, opp)
	var cp_hi := _shot_spread(_attrs({"composure": 95}), KickRequest.Kind.SHOT, far, ahead, opp)
	check(cp_hi < cp_lo * 0.85, "composure: steadier with a defender close (%.4f vs %.4f)" % [cp_hi, cp_lo])
	# Weak foot: ball on the left of a right-footed player.
	var left_side := Vector3(0.3, 0, -0.35)   # facing +X, the player's left is -Z
	var wf_strong := _shot_spread(_attrs({"weak_foot": 3}), KickRequest.Kind.SHOT, far, -left_side + Vector3(0.6, 0, 0))
	var wf_weak := _shot_spread(_attrs({"weak_foot": 1}), KickRequest.Kind.SHOT, far, left_side)
	var wf_five := _shot_spread(_attrs({"weak_foot": 5}), KickRequest.Kind.SHOT, far, left_side)
	check(wf_weak > wf_five * 1.25, "weak foot 1★ less accurate than 5★ on the weaker side (%.4f vs %.4f)" % [wf_weak, wf_five])
	check(wf_strong > 0.0, "strong-foot reference computed")
	var lp := FootballPlayer.new()
	lp.setup(FootballPlayer.Role.OUTFIELD, 0, _attrs({"left_footed": true}), "L", 3)
	lp.facing = Vector3(1, 0, 0)
	check(not KickPlanner.uses_weak_foot(lp, Vector3(0.3, 0, -0.35)) and KickPlanner.uses_weak_foot(lp, Vector3(0.3, 0, 0.35)), "a left-footer's weak side is his right")
	lp.free()
	# Agility: turning.
	var turned := []
	for ag in [30, 95]:
		var ctx := SimContext.new(Ball.new(), 1)
		ctx.ball.world = BallWorld.create_stadium()
		var p := FootballPlayer.new()
		p.setup(FootballPlayer.Role.OUTFIELD, 0, _attrs({"agility": ag}), "A", 7)
		p.facing = Vector3(1, 0, 0)
		ctx.add_player(p)
		ctx.ball.state.set_state(Vector3(30, 0.11, 30))
		p.move_intent = Vector3(-1, 0, 0.05).normalized()
		for i in 12:
			p.integrate(DT)
		turned.append(p.facing.angle_to(Vector3(1, 0, 0)))
		p.free()
	check(turned[1] > turned[0] * 1.2, "agility: turns faster (%.2f vs %.2f rad in 0.1 s)" % [turned[1], turned[0]])
	# Jumping, balance, strength helpers used by headers / duels.
	check(_attrs({"jumping": 95}).jump_peak() > _attrs({"jumping": 30}).jump_peak() + 0.2, "jumping: higher header jump")
	check(_attrs({"balance": 95}).contact_weight() > _attrs({"balance": 30}).contact_weight(), "balance: holds ground in contact")
	# Interceptions: a loose ball between two equidistant players goes to the reader.
	for iv in [[1, false], [95, true]]:
		var ctx2 := SimContext.new(Ball.new(), 2)
		ctx2.ball.world = BallWorld.create_stadium()
		var passer := FootballPlayer.new()
		passer.setup(FootballPlayer.Role.OUTFIELD, 0, PlayerAttributes.new(), "Pa", 6)
		passer.position = Vector3(-20, 0, 0)
		ctx2.add_player(passer)
		var mate := FootballPlayer.new()
		mate.setup(FootballPlayer.Role.OUTFIELD, 0, PlayerAttributes.new(), "M", 8)
		mate.position = Vector3(0, 0, -0.75)
		mate.facing = Vector3(0, 0, 1)
		ctx2.add_player(mate)
		var thief := FootballPlayer.new()
		thief.setup(FootballPlayer.Role.OUTFIELD, 1, _attrs({"interceptions": iv[0]}), "T", 4)
		thief.position = Vector3(0, 0, 0.82)   # 7 cm further away than the team-mate
		thief.facing = Vector3(0, 0, -1)
		ctx2.add_player(thief)
		ctx2.possession.last_touch = passer
		ctx2.ball.state.set_state(Vector3(0, 0.11, 0))
		ctx2.tick(DT)
		var got := ctx2.possession.holder
		check((got == thief) == iv[1], "interceptions %d: %s wins the loose ball" % [iv[0], "defender" if iv[1] else "team-mate"])
		for q in [passer, mate, thief]:
			q.free()
	done()


func near_eq(a: float, b: float, msg: String) -> void:
	check(absf(a - b) <= maxf(a, b) * 0.02 + 1e-6, "%s (%.4f vs %.4f)" % [msg, a, b])


func test_marking_attribute_tightens_marking() -> void:
	var dists := []
	for mk in [25, 95]:
		var m := AISim.build(3, {})
		var ctx: SimContext = m["ctx"]
		var brain := ctx.brains[1] as TeamBrain
		var defender: FootballPlayer = null
		var attacker: FootballPlayer = null
		for p in ctx.players:
			if p.team_id == 1 and p.formation_slot == 2:
				defender = p
			if p.team_id == 0 and p.formation_slot == 10:
				attacker = p
		defender.attributes = _attrs({"marking": mk})
		attacker.position = Vector3(30, 0, 4)
		ctx.ball.state.set_state(Vector3(10, 0.11, 0))
		brain.marks = {defender: attacker}
		# The marking spot itself (base_position blends it 75 % with the shape position).
		var shape := brain.base_position(defender, false)
		var spot := (brain.base_position(defender, true) - shape * 0.25) / 0.75
		dists.append((spot - attacker.position).length())
	check(dists[1] < dists[0] - 0.2, "marking: good marker stays closer (%.2f vs %.2f m)" % [dists[1], dists[0]])
	done()


# ------------------------------------------------------------------ teams in matches
func test_team_data_roles_and_takers() -> void:
	var db := _db()
	var td := db.team_data("c_mer")
	check(td.attributes.size() == 11 and td.player_names.size() == 11, "XI converted")
	check((td.starter_records[0] as PlayerRecord).is_keeper(), "slot 1 is the keeper")
	check(td.bench_records.size() == 9, "9 on the bench")
	check(td.primary_color == FootballDB.col(db.kits["c_mer"]["home"]["primary"]), "home kit from kits.json")
	check(td.captain_id != "" and str(td.takers.get("penalty", "")) != "", "captain and takers")
	var playable := 0
	for tid in db.team_order:
		var t2 := db.team_data(tid)
		if t2.attributes.size() == 11 and (t2.starter_records[0] as PlayerRecord).is_keeper() and t2.stadium_style in StadiumStyle.IDS:
			playable += 1
	check(playable == db.team_order.size(), "every team (clubs and national sides) is playable with a home ground (%d/%d)" % [playable, db.team_order.size()])
	check(ClubLibrary.count() == db.team_order.size(), "match setup lists every team")
	var ball := Ball.new()
	ball.world = BallWorld.create_stadium()
	var ctx := SimContext.new(ball, 4)
	var rules := MatchRules.new(ctx, 300.0)
	var away := db.team_data("c_har")
	MatchFactory.build(ctx, rules, [td, away], [Formation.create(td.formation_id), Formation.create(away.formation_id)] as Array[Formation])
	for p in ctx.players:
		p.controller = null
	var pen_id := str(td.takers["penalty"])
	var on_pitch := false
	for p in ctx.players:
		if p.player_id == pen_id:
			on_pitch = true
			check("penalty" in p.set_piece_roles, "penalty taker flagged on the player")
			check(not p.appearance.is_empty() and absf(p.height_scale - db.player(pen_id).height_scale()) < 0.001, "appearance and height applied")
	if on_pitch:
		rules.begin(0)
		rules._begin_play()
		rules.award(MatchRules.Restart.PENALTY, 0, Vector3(FieldDims.HALF_LENGTH - 11.0, 0, 0))
		check(rules._choose_taker() != null and rules._choose_taker().player_id == pen_id, "designated taker takes the penalty")
	# Heights differ → head heights differ.
	var hs := {}
	for p in ctx.players:
		hs[snappedf(p.head_position().y, 0.01)] = true
	check(hs.size() > 5, "players have different head heights (%d)" % hs.size())
	done()


func test_squad_editing() -> void:
	var db := _db()
	var before := db.squad_ids("c_mer").size()
	db.teams["c_mer"]["formation"] = "3-5-2"
	db.auto_pick("c_mer")
	var f := Formation.create("3-5-2")
	var xi: Array = db.squad_part("c_mer", "starting")
	check(xi.size() == 11 and db.player(str(xi[0])).is_keeper(), "auto-pick: 11 with a keeper first")
	var cbs := 0
	for i in 11:
		if f.role(i) == "CB" and "CB" in db.player(str(xi[i])).positions:
			cbs += 1
	check(cbs == 3, "auto-pick: three natural centre-backs in a back three")
	check(db.validate().is_empty(), "valid after auto-pick")
	# Swap XI <-> bench.
	var a := str(xi[5])
	var b := str(db.squad_part("c_mer", "bench")[3])
	check(db.swap("c_mer", a, b), "swap succeeds")
	check(db.squad_part("c_mer", "starting")[5] == b and db.squad_part("c_mer", "bench").has(a), "players exchanged places")
	# Transfer a starter: replaced in the XI, joins the other club's reserves.
	var star := str(db.squad_part("c_mer", "starting")[9])
	check(db.transfer(star, "c_har") == "", "transfer accepted")
	check(db.player(star).club_id == "c_har" and db.squad_part("c_har", "reserves").has(star), "player at his new club")
	check(db.squad_ids("c_mer").size() == before - 1 and db.squad_part("c_mer", "starting").size() == 11, "old club still fields 11")
	check(db.validate().is_empty(), "valid after transfer (%s)" % "; ".join(db.validate().slice(0, 2)))
	# Release and re-sign a free agent.
	check(db.transfer(star, "") == "" and db.free_agents().has(star), "released as a free agent")
	check(db.transfer(star, "c_mer") == "" and db.player(star).club_id == "c_mer", "free agent signed")
	# Limits.
	var small := "c_mon"
	var refused := ""
	for id in db.squad_ids(small).duplicate():
		var msg := db.transfer(str(id), "")
		if msg != "":
			refused = msg
			break
	check(refused.contains("fewer than"), "cannot strip a squad below %d" % FootballDB.MIN_SQUAD)
	check(db.validate().is_empty(), "still valid")
	done()


# ------------------------------------------------------------------ import / export
func test_csv_export_import_round_trip() -> void:
	var db := _db()
	var dir := "user://test_db_csv"
	check(DBCsv.export_csv(db, dir) == OK, "CSV export")
	for f in ["players", "appearances", "teams", "squads", "kits", "nations", "stadiums", "competitions", "sources"]:
		check(FileAccess.file_exists(dir + "/%s.csv" % f), "%s.csv written" % f)
	var rep := DBCsv.import_dir(_db(), dir)
	check((rep["errors"] as PackedStringArray).is_empty(), "re-import is clean (%s)" % "; ".join((rep["errors"] as PackedStringArray).slice(0, 3)))
	var db2: FootballDB = rep["db"]
	var same := true
	for id in db.players:
		if JSON.stringify((db.players[id] as PlayerRecord).to_dict()) != JSON.stringify((db2.players[id] as PlayerRecord).to_dict()):
			same = false
	check(same, "players identical after CSV round trip")
	check(JSON.stringify(db.teams) == JSON.stringify(db2.teams) and JSON.stringify(db.appearances) == JSON.stringify(db2.appearances), "teams and appearances identical")
	# JSON export / import too.
	check(DBCsv.export_json(db, "user://test_db_json") == OK, "JSON export")
	var rep2 := DBCsv.import_dir(_db(), "user://test_db_json")
	check((rep2["errors"] as PackedStringArray).is_empty(), "JSON import clean")
	done()


func _write(path: String, lines: Array) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	for l in lines:
		f.store_line(str(l))
	f.close()


func test_import_updates_and_provenance() -> void:
	var dir := "user://test_db_update"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	var base := _db()
	var st_id := ""
	for id in base.squad_part("c_mer", "starting"):
		if base.player(str(id)).primary_position() == "ST":
			st_id = str(id)
	var old: PlayerRecord = base.players[st_id]
	# Ratings / formation update with a documented source.
	_write(dir + "/sources.csv", ["id,name,licence,season,retrieved,url,description",
		"my-edit,My squad update,Own work,2026/27,2026-12-11,,manual ratings edit"])
	_write(dir + "/players.csv", ["id,finishing,long_shots,data_source", "%s,97,96,my-edit" % st_id])
	_write(dir + "/teams.csv", ["id,formation,tactics,data_source", "c_mer,4-4-2,Counter-attack,my-edit"])
	var rep := DBCsv.import_dir(base, dir)
	check((rep["errors"] as PackedStringArray).is_empty(), "documented update accepted (%s)" % "; ".join((rep["errors"] as PackedStringArray).slice(0, 2)))
	var db: FootballDB = rep["db"]
	check(db.player(st_id).attr("finishing") == 97 and db.player(st_id).overall > old.overall, "striker's ratings changed and overall recomputed (%d -> %d)" % [old.overall, db.player(st_id).overall])
	check(db.teams["c_mer"]["formation"] == "4-4-2" and db.teams["c_mer"]["tactics"] == "Counter-attack", "formation and tactics changed")
	check(db.player("P00010").first_name == base.player("P00010").first_name, "untouched players unchanged")
	# No provenance → rejected.
	var dir2 := "user://test_db_noprov"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir2))
	_write(dir2 + "/players.csv", ["id,first_name,data_source", "P00011,Someone,"])
	var rep2 := DBCsv.import_dir(_db(), dir2)
	check(not (rep2["errors"] as PackedStringArray).is_empty(), "record without a source is rejected")
	# Source without licence / date → rejected.
	_write(dir2 + "/sources.csv", ["id,name,licence,season,retrieved", "web,Some site,,2026/27,"])
	_write(dir2 + "/players.csv", ["id,first_name,data_source", "P00011,Someone,web"])
	var rep3 := DBCsv.import_dir(_db(), dir2)
	check(" ".join(rep3["errors"]).contains("licence"), "source without licence is rejected")
	# Invalid values → rejected, nothing applied to the caller's database.
	_write(dir2 + "/sources.csv", ["id,name,licence,season,retrieved", "web,Some site,CC0,2026/27,2026-12-11"])
	_write(dir2 + "/players.csv", ["id,positions,data_source", "P00011,XX,web"])
	var base4 := _db()
	var rep4 := DBCsv.import_dir(base4, dir2)
	check(" ".join(rep4["errors"]).contains("unknown position"), "invalid position is rejected")
	check(base4.player("P00011").primary_position() != "XX", "the source database is never modified by a rejected import")
	# A new player + squad change via squads.csv.
	var dir3 := "user://test_db_squad"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir3))
	_write(dir3 + "/sources.csv", ["id,name,licence,season,retrieved", "my-edit,Own,Own work,2026/27,2026-12-11"])
	_write(dir3 + "/players.csv", ["id,first_name,last_name,nationality,date_of_birth,height_cm,weight_kg,preferred_foot,weak_foot,positions,shirt_number,rating_source,data_source,finishing",
		"P90001,Nova,Testerson,abn,2001-05-05,181,76,right,3,ST,45,internal,my-edit,80"])
	var b5 := _db()
	var res: Array = b5.squad_part("c_mer", "reserves")
	var rows := ["team_id,player_id,part,order"]
	var parts := ["starting", "bench", "reserves"]
	for part in parts:
		var arr: Array = b5.squad_part("c_mer", part)
		for i in arr.size():
			rows.append("c_mer,%s,%s,%d" % [arr[i], part, i + 1])
	rows.append("c_mer,P90001,reserves,%d" % (res.size() + 1))
	_write(dir3 + "/squads.csv", rows)
	var rep5 := DBCsv.import_dir(b5, dir3)
	check((rep5["errors"] as PackedStringArray).is_empty(), "new player added through squads.csv (%s)" % "; ".join((rep5["errors"] as PackedStringArray).slice(0, 2)))
	check((rep5["db"] as FootballDB).player("P90001") != null and (rep5["db"] as FootballDB).player("P90001").club_id == "c_mer", "new player joined the club")
	done()


func test_appearance_data() -> void:
	var ap := {"look_seed": 77, "ethnicity": "african", "skin": "skin_african_young", "hair": "afro01", "hair_color": "#101010", "eye": "brown", "beard": 2}
	var l := CharacterLook.from_appearance(ap, false, 1.05, 26.0)
	check(l.hair == "afro01" and l.skin == "skin_african_young" and l.beard_style == 2 and l.ethnicity == "african", "appearance fields applied")
	check(absf(l.height_scale - 1.05) < 0.001, "height from the database")
	var lean := CharacterLook.from_appearance(ap, false, 1.0, 20.0)
	check(float(l.build["body_heavy"]) > float(lean.build["body_heavy"]), "heavier build for a higher BMI")
	check(CharacterLook.validate_appearance(ap, "x").is_empty(), "valid appearance passes")
	check(CharacterLook.validate_appearance({"hair": "mohawk9"}, "x").size() == 1, "unknown hairstyle reported")
	var db := _db()
	var seen := {}
	for id in db.appearances:
		seen[JSON.stringify(db.appearances[id])] = true
	check(seen.size() == db.appearances.size(), "every player has a distinct appearance")
	done()


# ------------------------------------------------------------------ substitutions
func test_substitutions() -> void:
	var db := _db()
	var home := db.team_data("c_mer")
	var away := db.team_data("c_har")
	var ball := Ball.new()
	ball.world = BallWorld.create_stadium()
	var ctx := SimContext.new(ball, 6)
	var rules := MatchRules.new(ctx, 300.0)
	MatchFactory.build(ctx, rules, [home, away], [Formation.create(home.formation_id), Formation.create(away.formation_id)] as Array[Formation])
	for p in ctx.players:
		p.controller = null
	var subs := Substitutions.new(rules, ctx, [home, away])
	subs.ai_teams = [false, false]
	rules.begin(0)
	rules._begin_play()
	var out_p: FootballPlayer = null
	for p in ctx.players:
		if p.team_id == 0 and p.formation_slot == 9:
			out_p = p
	out_p.stamina = 0.3
	out_p.yellow_cards = 1
	var outfield_sub: PlayerRecord = null
	var keeper_sub: PlayerRecord = null
	for r: PlayerRecord in subs.bench[0]:
		if r.is_keeper():
			keeper_sub = r
		elif outfield_sub == null:
			outfield_sub = r
	check(subs.request(0, out_p, keeper_sub) != "", "keeper cannot replace an outfield player")
	check(subs.request(0, out_p, outfield_sub) == "", "substitution requested")
	subs.update(DT)
	check(out_p.player_id != outfield_sub.id, "not made while the ball is in play")
	rules.award(MatchRules.Restart.THROW_IN, 1, Vector3(0, 0, FieldDims.HALF_WIDTH))
	subs.update(DT)
	check(out_p.player_id == outfield_sub.id and out_p.display_name == outfield_sub.display_name(), "made at the stoppage")
	check(out_p.stamina == 1.0 and out_p.yellow_cards == 0, "fresh legs, no inherited card")
	check(out_p.attributes.finishing == outfield_sub.attr("finishing"), "substitute's own ratings")
	check(subs.used[0] == 1 and not subs.bench[0].has(outfield_sub), "counted and off the bench")
	# Limit of five.
	var n := 1
	for p in ctx.players:
		if p.team_id == 0 and p.role == FootballPlayer.Role.OUTFIELD and p != out_p:
			for r: PlayerRecord in subs.bench[0]:
				if not r.is_keeper():
					if subs.request(0, p, r) == "":
						subs.update(DT)
						n += 1
					break
	check(subs.used[0] == 5, "five substitutions made (%d)" % subs.used[0])
	var last: PlayerRecord = null
	for r: PlayerRecord in subs.bench[0]:
		last = r
	check(last == null or subs.request(0, out_p, last).contains("all 5"), "a sixth is refused")
	# Computer manager changes tired players late on.
	subs.ai_teams = [false, true]
	rules.game_time = 70.0 * 60.0
	for p in ctx.players:
		if p.team_id == 1 and p.formation_slot == 6:
			p.stamina = 0.2
	subs.update(DT)
	subs.update(DT)
	check(subs.used[1] >= 1, "computer manager substitutes a tired player")
	done()
