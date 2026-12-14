extends SceneTree
## Micro-benchmarks for the hot simulation paths (run via tools/run_godot.ps1).

func _bench(label: String, n: int, f: Callable) -> void:
	var t0 := Time.get_ticks_usec()
	for i in n:
		f.call()
	var per := float(Time.get_ticks_usec() - t0) / n / 1000.0
	print("[bench] %-28s %8.3f ms/call" % [label, per])


func _initialize() -> void:
	var w := BallWorld.create_stadium()
	var s := BallState.new()
	s.set_state(Vector3(30, 0.11, 5), Vector3(25, 4, -3), Vector3(0, 30, 0))
	_bench("BallPhysics.step (world)", 2000, func() -> void: BallPhysics.step(s, 1.0 / 360.0, w))
	_bench("predict 3s@30Hz (world)", 50, func() -> void: BallPhysics.predict(s, 3.0, 1.0 / 30.0, w))
	_bench("ground_pass solve", 50, func() -> void: KickSolver.ground_pass(Vector3.ZERO, Vector3(25, 0, 5), 5.0))
	_bench("lofted solve", 20, func() -> void: KickSolver.lofted(Vector3.ZERO, Vector3(35, 0, 10), 0.6, 8.0))
	_bench("driven shot solve", 20, func() -> void: KickSolver.driven(Vector3(30, 0.11, 5), Vector3(52.5, 0.8, -3), 26.0, 0.0, 9.0))
	_bench("curled shot solve", 20, func() -> void: KickSolver.driven(Vector3(32, 0.11, 10), Vector3(52.5, 1.4, -3.1), 22.0, -45.0, 4.0))
	quit()
