class_name Benchmark
extends Node
## Reproducible performance benchmark (added by DebugCapture with --benchmark=S).
## Typical use (see tools/benchmark.ps1): an 11v11 AI-vs-AI match with a fixed
## seed, rendered in a real window at a given resolution and graphics preset.
## After --bench-warmup seconds (loading, kick-off) it records every frame for
## S seconds: wall-clock frame time, CPU/GPU render time, script process and
## physics time, draw calls, memory. Results go to stdout and to --bench-out
## (JSON). Nothing is saved to the player's settings.

var duration := 60.0
var warmup := 10.0
var out_path := ""
var _t := 0.0
var _rec := false
var _done := false
var _last_us := 0
var frame_ms: PackedFloat32Array = []
var gpu_ms: PackedFloat32Array = []
var cpu_ms: PackedFloat32Array = []
var proc_ms: PackedFloat32Array = []
var phys_ms: PackedFloat32Array = []
var draw_calls: PackedInt32Array = []
var spikes := []              # frames over 50 ms: [time s, ms, last event]
var _mem_peak := 0
var _vram_peak := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = 1000
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)


func _process(_dt: float) -> void:
	if _done:
		return
	var now := Time.get_ticks_usec()
	var wall := float(now - _last_us) / 1000.0 if _last_us > 0 else 0.0
	_last_us = now
	_t += wall / 1000.0
	if not _rec:
		if _t >= warmup:
			_rec = true
			_t = 0.0
			print("[bench] recording %.0f s" % duration)
		return
	var vp := get_viewport().get_viewport_rid()
	frame_ms.append(wall)
	if wall > 50.0 and spikes.size() < 40:
		var dc := get_node_or_null("/root/DebugCapture")
		spikes.append([snappedf(_t, 0.01), snappedf(wall, 0.1), str(dc.last_event) if dc != null else ""])
	gpu_ms.append(RenderingServer.viewport_get_measured_render_time_gpu(vp))
	cpu_ms.append(RenderingServer.viewport_get_measured_render_time_cpu(vp) + RenderingServer.get_frame_setup_time_cpu())
	proc_ms.append(Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0)
	phys_ms.append(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0)
	draw_calls.append(int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)))
	_mem_peak = maxi(_mem_peak, OS.get_static_memory_usage())
	_vram_peak = maxi(_vram_peak, int(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)))
	if _t >= duration:
		_finish()


static func _pct(a: PackedFloat32Array, p: float) -> float:
	if a.is_empty():
		return 0.0
	var s := a.duplicate()
	s.sort()
	return s[clampi(int(round(p / 100.0 * (s.size() - 1))), 0, s.size() - 1)]


static func _mean(a: PackedFloat32Array) -> float:
	var t := 0.0
	for v in a:
		t += v
	return t / maxf(1.0, a.size())


func _working_set() -> Array:
	var out := []
	var pid := OS.get_process_id()
	var cmd := "(Get-Process -Id %d).WorkingSet64; (Get-Process -Id %d).PeakWorkingSet64" % [pid, pid]
	var code := OS.execute("powershell.exe", ["-NoProfile", "-NonInteractive", "-Command", cmd], out, true)
	if code != 0 or out.is_empty():
		print("[bench] working-set query failed (code %d)" % code)
		return [0, 0]
	var parts := str(out[0]).strip_edges().split("\n", false)
	return [int(parts[0].strip_edges()), int(parts[1].strip_edges())] if parts.size() >= 2 else [0, 0]


func _finish() -> void:
	_done = true
	var n := frame_ms.size()
	var total := 0.0
	for v in frame_ms:
		total += v
	var over33 := 0
	var over20 := 0
	for v in frame_ms:
		if v > 33.4:
			over33 += 1
		if v > 20.0:
			over20 += 1
	var dc := 0
	for v in draw_calls:
		dc += v
	var ws := _working_set()
	var vp_size := get_viewport().get_visible_rect().size
	var gs := get_node_or_null("/root/GameSettings")
	var mean_frame := total / maxf(1.0, n)
	var mean_gpu := _mean(gpu_ms)
	var mean_cpu := _mean(cpu_ms)
	# Frames are pipelined: the GPU works on frame N while the CPU prepares N+1,
	# so the frame time follows whichever side is slower.
	var bound := "GPU" if mean_gpu >= mean_frame * 0.85 else "CPU"
	var r := {
		"resolution": "%dx%d" % [int(vp_size.x), int(vp_size.y)],
		"render_scale": get_viewport().scaling_3d_scale,
		"quality": int(gs.quality) if gs != null else -1,
		"player_models": int(gs.player_models) if gs != null else -1,
		"vsync": DisplayServer.window_get_vsync_mode() != DisplayServer.VSYNC_DISABLED,
		"gpu": RenderingServer.get_video_adapter_name(),
		"frames": n,
		"seconds": total / 1000.0,
		"avg_fps": 1000.0 / maxf(0.001, mean_frame),
		"frame_ms_mean": mean_frame,
		"frame_ms_p50": _pct(frame_ms, 50), "frame_ms_p95": _pct(frame_ms, 95),
		"frame_ms_p99": _pct(frame_ms, 99), "frame_ms_max": _pct(frame_ms, 100),
		"low1_fps": 1000.0 / maxf(0.001, _pct(frame_ms, 99)),
		"frames_over_20ms": over20, "frames_over_33ms": over33,
		"gpu_ms_mean": mean_gpu, "gpu_ms_p95": _pct(gpu_ms, 95),
		"render_cpu_ms_mean": _mean(cpu_ms), "process_ms_mean": _mean(proc_ms), "physics_ms_mean": _mean(phys_ms),
		"bottleneck": bound,
		"draw_calls_mean": float(dc) / maxf(1.0, n),
		"static_mem_mb_peak": _mem_peak / 1048576.0,
		"vram_mb_peak": _vram_peak / 1048576.0,
		"working_set_mb": ws[0] / 1048576.0, "peak_working_set_mb": ws[1] / 1048576.0,
		"objects": int(Performance.get_monitor(Performance.OBJECT_COUNT)),
		"nodes": int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
		"spikes_over_50ms": spikes,
	}
	print("[bench] RESULT " + JSON.stringify(r))
	print("[bench] %s q%d: avg %.1f fps, p50 %.1f ms, p95 %.1f ms, p99 %.1f ms (1%% low %.0f fps), max %.1f ms, >33ms %d/%d, GPU %.1f ms, render CPU %.1f ms -> %s-bound, RAM %.0f MB (peak %.0f), VRAM %.0f MB" % [
		r["resolution"], r["quality"], r["avg_fps"], r["frame_ms_p50"], r["frame_ms_p95"], r["frame_ms_p99"], r["low1_fps"],
		r["frame_ms_max"], over33, n, mean_gpu, mean_cpu, bound, r["working_set_mb"], r["peak_working_set_mb"], r["vram_mb_peak"]])
	if out_path != "":
		var p := out_path if out_path.is_absolute_path() else ProjectSettings.globalize_path("res://football27/").path_join(out_path)
		DirAccess.make_dir_recursive_absolute(p.get_base_dir())
		var f := FileAccess.open(p, FileAccess.WRITE)
		if f != null:
			f.store_string(JSON.stringify(r, "\t"))
	get_tree().quit()
