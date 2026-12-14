extends SceneTree
## Seeded AI-vs-AI match simulations with football metrics (headless, no rendering).
##   run_godot.ps1 -Timeout 900 -- --headless -s res://football27/tests/ai_sim.gd -- --seeds=1,2,3 --seconds=600
## Options: --home-tactics / --away-tactics (TeamTactics.PRESETS), --home-formation /
## --away-formation (Formation.IDS), --difficulty=0..4 (both) or --home-difficulty /
## --away-difficulty, --verbose.
## Rates are normalised to 90 minutes of *simulated playing time* (players
## move in real time; only the match clock is compressed), so they compare
## with real football per 90 minutes.

func _initialize() -> void:
	FootballDB.use_user_override = false   # always the shipped database
	var args := {}
	for a in OS.get_cmdline_user_args():
		var kv: PackedStringArray = a.trim_prefix("--").split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "true"
	var seeds: Array = []
	# PowerShell splits "1,2" into two arguments: use "1+2+3".
	for s in str(args.get("seeds", "1+2+3")).replace(",", "+").split("+"):
		seeds.append(int(s))
	var seconds := float(args.get("seconds", "600"))
	var all: Array = []
	for sd in seeds:
		var m := AISim.run(sd, seconds, args)
		all.append(m)
		print(AISim.format(m))
	if all.size() > 1:
		print(AISim.format(AISim.mean(all)))
	quit()
