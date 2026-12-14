extends SceneTree
## Headless unit-test runner.
##   Godot --headless --path . -s res://football27/tests/run_tests.gd
## Runs every test_* method of every script in SUITES; exit code = failures.
## A test passes only if it completed (reached its final assertion count with
## no failures) — a runtime script error aborts the method before `done()`
## would be reached, so every test ends by calling done().

const SUITES := [
	"res://football27/tests/test_ball_physics.gd",
	"res://football27/tests/test_kick_solver.gd",
	"res://football27/tests/test_rules_and_team.gd",
	"res://football27/tests/test_player_and_ai.gd",
	"res://football27/tests/test_match.gd",
	"res://football27/tests/test_characters.gd",
	"res://football27/tests/test_stadium.gd",
	"res://football27/tests/test_ai.gd",
	"res://football27/tests/test_database.gd",
	"res://football27/tests/test_presentation.gd",
	"res://football27/tests/test_broadcast.gd",
	"res://football27/tests/test_modes.gd",
	"res://football27/tests/test_audit.gd",
]

var failures := 0
var passes := 0


func _initialize() -> void:
	FootballDB.use_user_override = false   # always the shipped database
	var t0 := Time.get_ticks_msec()
	var only := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--suite="):
			only = arg.trim_prefix("--suite=")
	for path in SUITES:
		if only != "" and not path.contains(only):
			continue
		var script: GDScript = load(path)
		if script == null or not script.can_instantiate():
			print("  FAIL  %s did not compile" % path)
			failures += 1
			continue
		var suite: Object = script.new()
		for m in script.get_script_method_list():
			var mname: String = m["name"]
			if not mname.begins_with("test_"):
				continue
			suite.set("current_failures", 0)
			suite.set("checks", 0)
			suite.set("completed", false)
			suite.call(mname)
			var f: int = suite.get("current_failures")
			var n: int = suite.get("checks")
			var completed: bool = suite.get("completed")
			if f == 0 and n > 0 and completed:
				passes += 1
				print("  PASS  %s::%s (%d checks)" % [path.get_file(), mname, n])
			else:
				failures += 1
				var why := "" if completed else " (aborted by a script error)"
				print("  FAIL  %s::%s%s" % [path.get_file(), mname, why])
	print("\n%d passed, %d failed (%d ms)" % [passes, failures, Time.get_ticks_msec() - t0])
	quit(failures)
