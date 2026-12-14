extends SceneTree
## Football database command-line tool (run through tools/db_tool.ps1).
##   generate                      rebuild the shipped fictional base database (res://football27/data/database)
##   validate [--dir=PATH]         check a database folder (default: the active one)
##   export --out=DIR [--format=csv|json] [--dir=PATH]
##   import --in=DIR [--target=user|base]   CSV or JSON folder -> merged, validated, saved
##   revert                        delete the user's edited copy (user://database)
## Paths may be res://football27/, user:// or absolute.

func _initialize() -> void:
	var args := {}
	var cmd := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--"):
			var kv: PackedStringArray = a.trim_prefix("--").split("=", true, 1)
			args[kv[0]] = kv[1] if kv.size() > 1 else "true"
		elif cmd == "":
			cmd = a
	var code := 0
	match cmd:
		"generate":
			var db := DBGenerator.build()
			var errs := db.validate()
			if not errs.is_empty():
				_print_errors(errs)
				code = 1
			else:
				var err := db.save_dir(FootballDB.BASE_DIR)
				print("[db] generated %d players, %d teams, %d competitions -> %s (%s)" % [db.players.size(), db.teams.size(),
					db.competitions.size(), FootballDB.BASE_DIR, error_string(err)])
				code = 0 if err == OK else 1
		"validate":
			var db2 := FootballDB.load_dir(str(args.get("dir", FootballDB.USER_DIR if FootballDB.has_user_copy() else FootballDB.BASE_DIR)))
			if db2 == null:
				code = 1
			else:
				var errs2 := db2.validate()
				_print_errors(errs2)
				print("[db] %s: %d players, %d teams - %s" % [db2.source_dir, db2.players.size(), db2.teams.size(),
					"VALID" if errs2.is_empty() else "%d problem(s)" % errs2.size()])
				code = 0 if errs2.is_empty() else 1
		"export":
			var db3 := FootballDB.load_dir(str(args.get("dir", ""))) if args.has("dir") else FootballDB.load_active()
			var out := str(args.get("out", "user://export"))
			var err3 := DBCsv.export_json(db3, out) if str(args.get("format", "csv")) == "json" else DBCsv.export_csv(db3, out)
			print("[db] exported %s -> %s (%s)" % [db3.source_dir, ProjectSettings.globalize_path(out), error_string(err3)])
			code = 0 if err3 == OK else 1
		"import":
			var target := FootballDB.BASE_DIR if str(args.get("target", "user")) == "base" else FootballDB.USER_DIR
			var base := FootballDB.load_dir(target) if FileAccess.file_exists(target + "/teams.json") else FootballDB.load_dir(FootballDB.BASE_DIR)
			var rep := DBCsv.import_dir(base, str(args.get("in", "")))
			for line in rep["log"]:
				print("[db] " + str(line))
			if not (rep["errors"] as PackedStringArray).is_empty():
				_print_errors(rep["errors"])
				print("[db] import REJECTED - nothing saved")
				code = 1
			else:
				var err4 := (rep["db"] as FootballDB).save_dir(target)
				print("[db] import saved to %s (%s)" % [ProjectSettings.globalize_path(target), error_string(err4)])
				code = 0 if err4 == OK else 1
		"revert":
			var n := DBCsv.delete_user_copy()
			print("[db] removed %d file(s) from %s" % [n, ProjectSettings.globalize_path(FootballDB.USER_DIR)])
		_:
			print("usage: db_tool.ps1 generate | validate [--dir=] | export --out= [--format=csv|json] | import --in= [--target=user|base] | revert")
			code = 2
	quit(code)


func _print_errors(errs: PackedStringArray) -> void:
	for i in mini(errs.size(), 60):
		print("[db] ERROR " + errs[i])
	if errs.size() > 60:
		print("[db] ... %d more" % (errs.size() - 60))
