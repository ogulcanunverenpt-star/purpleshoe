extends SceneTree


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1 or args[0] not in ["rl", "script"]:
		push_error("Expected AI mode: rl or script.")
		quit(1)
		return
	var world = load("res://world.gd").new()
	var actual_rl: bool = world._use_live_rl()
	world.free()
	if actual_rl != (args[0] == "rl"):
		push_error("Match AI mode does not match %s." % args[0])
		quit(1)
		return
	print("PASS match AI mode %s" % args[0])
	quit(0)
