extends TestBase
## Broadcast presentation: camera framing maths, camera gantries, replay
## recording / interpolation / restore, highlight clips and files, the
## commentary line picker and the procedural audio.

const DT := 1.0 / 120.0


func _match(with_ai := true, seed_value := 9) -> Array:
	var ball := Ball.new()
	ball.world = BallWorld.create_stadium()
	var ctx := SimContext.new(ball, seed_value)
	var rules := MatchRules.new(ctx, 600.0)
	var teams := [ClubLibrary.make(0), ClubLibrary.make(1)]
	var fs: Array[Formation] = [Formation.create("4-3-3"), Formation.create("4-4-2")]
	MatchFactory.build(ctx, rules, teams, fs)
	if not with_ai:
		for p in ctx.players:
			p.controller = null
	rules.begin(0)
	rules._begin_play()
	return [ctx, rules]


func test_camera_modes_frame_the_play() -> void:
	var focus := Vector3(20.0, 0.0, -5.0)
	var ppos := Vector3(18.0, 0.0, -4.0)
	for m in CameraRig.Mode.size():
		for h in [0.0, 0.5, 1.0]:
			var fr := CameraRig.frame(m, focus, ppos, Vector3(6, 0, 1), 8.0, h, 0.5, 1)
			var pos: Vector3 = fr["pos"]
			var look: Vector3 = fr["look"]
			var fov: float = fr["fov"]
			var mode_id: String = CameraRig.MODE_IDS[m]
			check(pos.y > 0.5, "%s camera above the grass (h=%.1f, y=%.1f)" % [mode_id, h, pos.y])
			check(pos.distance_to(look) > 2.0, "%s camera looks at a point away from itself" % mode_id)
			between(fov, 8.0, 75.0, "%s field of view" % mode_id)
			# The look point stays near the action (all modes except the wide view).
			if m != CameraRig.Mode.WIDE:
				check(Vector2(look.x - focus.x, look.z - focus.z).length() < 20.0, "%s looks near the focus" % mode_id)
	# Height / distance settings move the broadcast camera.
	var lo := CameraRig.frame(CameraRig.Mode.BROADCAST, focus, ppos, Vector3.ZERO, 0.0, 0.0, 0.0, 1)
	var hi := CameraRig.frame(CameraRig.Mode.BROADCAST, focus, ppos, Vector3.ZERO, 0.0, 1.0, 1.0, 1)
	check((hi["pos"] as Vector3).y > (lo["pos"] as Vector3).y + 5.0, "height setting raises the camera")
	check((hi["pos"] as Vector3).z > (lo["pos"] as Vector3).z + 3.0, "distance setting moves it back")
	# Tele uses a long lens; the dynamic camera widens when the ball is fast.
	var tele := CameraRig.frame(CameraRig.Mode.TELE, focus, ppos, Vector3.ZERO, 0.0, 0.5, 0.5, 1)
	check(float(tele["fov"]) < 25.0, "tele camera uses a long lens (fov %.1f)" % float(tele["fov"]))
	var slow := CameraRig.frame(CameraRig.Mode.DYNAMIC, focus, ppos, Vector3.ZERO, 0.0, 0.5, 0.5, 1)
	var fast := CameraRig.frame(CameraRig.Mode.DYNAMIC, focus, ppos, Vector3(25, 0, 0), 0.0, 0.5, 0.5, 1)
	check(float(fast["fov"]) > float(slow["fov"]), "dynamic camera widens with ball speed")
	done()


func test_camera_gantries_see_the_pitch() -> void:
	for id in StadiumStyle.IDS:
		var s := StadiumStyle.preset(id)
		for want in [Vector2(FieldDims.HALF_WIDTH + 95.0, 34.0), Vector2(FieldDims.HALF_WIDTH + 40.0, 42.0)]:
			var g := s.gantry(want.x, want.y)
			check(g.x >= FieldDims.HALF_WIDTH + 6.0, "%s gantry behind the touchline (z %.1f)" % [id, g.x])
			check(s._sees_pitch(g), "%s gantry at (%.1f, %.1f) sees both touchlines" % [id, g.x, g.y])
			var c := s._clear_world(g.x)
			check(g.y > c.x and g.y < c.y, "%s gantry in open air (floor %.1f ceiling %.1f y %.1f)" % [id, c.x, c.y, g.y])
	done()


func test_replay_records_interpolates_and_restores() -> void:
	var m := _match()
	var ctx: SimContext = m[0]
	var rec := ReplayRecorder.new()
	for i in 600:   # 5 s
		ctx.tick(DT)
		rec.record(ctx.time, DT, ctx.players, ctx.ball)
	near(float(rec.frames.size()), 5.0 * ReplayRecorder.RATE, 2.0, "60 Hz recording")
	var fr := rec.ordered()
	check(fr[0][0] < fr[fr.size() - 1][0], "frames in time order")
	# Sampling between two frames interpolates positions.
	var a: PackedFloat32Array = fr[100]
	var b: PackedFloat32Array = fr[101]
	var mid := ReplayRecorder.sample(fr, (a[0] + b[0]) * 0.5)
	var pa := ReplayRecorder.player_pos(a, 3)
	var pb := ReplayRecorder.player_pos(b, 3)
	near(ReplayRecorder.player_pos(mid, 3).distance_to((pa + pb) * 0.5), 0.0, 0.001, "midpoint interpolation")
	near(ReplayRecorder.ball_pos(ReplayRecorder.sample(fr, -5.0)).distance_to(ReplayRecorder.ball_pos(fr[0])), 0.0, 1e-5, "sample clamps before the clip")
	# Applying an old frame and restoring the live snapshot is exact.
	var live := ReplayRecorder.capture(ctx.time, ctx.players, ctx.ball)
	var live_pos: Array = ctx.players.map(func(p: FootballPlayer) -> Vector3: return p.position)
	var live_ball := ctx.ball.state.position
	ReplayRecorder.apply(fr[10], ctx.players, ctx.ball)
	check(ctx.players[5].position.distance_to(live_pos[5]) > 0.01 or ctx.players[9].position.distance_to(live_pos[9]) > 0.01, "old frame moves players")
	ReplayRecorder.apply(live, ctx.players, ctx.ball)
	var worst := 0.0
	for i in ctx.players.size():
		worst = maxf(worst, ctx.players[i].position.distance_to(live_pos[i]))
	near(worst, 0.0, 1e-4, "live state restored exactly")
	near(ctx.ball.state.position.distance_to(live_ball), 0.0, 1e-4, "ball restored")
	# The simulation still runs after a replay.
	for i in 120:
		ctx.tick(DT)
	check(ctx.time > live[0], "simulation continues")
	done()


func test_ring_buffer_and_highlight_clips() -> void:
	var m := _match()
	var ctx: SimContext = m[0]
	var rec := ReplayRecorder.new()
	var marked := false
	for i in int(26.0 / DT):   # longer than the buffer
		ctx.tick(DT)
		rec.record(ctx.time, DT, ctx.players, ctx.ball)
		if not marked and ctx.time >= 12.0:
			marked = true
			rec.mark("save", "Test save", 10, ctx.time, 0, 3)
	check(rec.frames.size() <= int(ReplayRecorder.BUFFER_SECONDS * ReplayRecorder.RATE), "buffer is bounded")
	near(rec.oldest_time(), ctx.time - ReplayRecorder.BUFFER_SECONDS, 0.1, "buffer keeps the last 20 s")
	check(rec.clips.size() == 1, "marked moment became a clip (%d)" % rec.clips.size())
	var clip: Array = rec.clips[0]["frames"]
	var t0 := ReplayRecorder.frame_time(clip[0])
	var t1 := ReplayRecorder.frame_time(clip[clip.size() - 1])
	near(t1 - t0, ReplayRecorder.CLIP_BEFORE + ReplayRecorder.CLIP_AFTER, 0.05, "clip covers 6 s before to 1.5 s after")
	# Pack / unpack round trip (saved highlights).
	var back := ReplayRecorder.unpack_clips(ReplayRecorder.pack_clips(rec.clips))
	check(back.size() == 1 and (back[0]["frames"] as Array).size() == clip.size(), "clip survives pack / unpack")
	var f0: PackedFloat32Array = back[0]["frames"][7]
	var g0: PackedFloat32Array = clip[7]
	check(f0 == g0, "frame data identical after unpack")
	# Reel limits: goals are never dropped.
	var r2 := ReplayRecorder.new()
	for i in ReplayRecorder.MAX_CLIPS + 4:
		r2._add_clip({"kind": "goal" if i % 3 == 0 else "save", "frames": clip, "label": str(i), "minute": i, "time": 0.0})
	var goals := 0
	for c in r2.clips:
		goals += 1 if c["kind"] == "goal" else 0
	check(r2.clips.size() == ReplayRecorder.MAX_CLIPS, "reel capped at %d clips" % ReplayRecorder.MAX_CLIPS)
	check(goals == 7, "all 7 goals kept (%d)" % goals)
	done()


func test_highlights_file_round_trip() -> void:
	var m := _match()
	var ctx: SimContext = m[0]
	var rec := ReplayRecorder.new()
	for i in int(9.0 / DT):
		ctx.tick(DT)
		rec.record(ctx.time, DT, ctx.players, ctx.ball)
		if i == int(4.0 / DT):
			rec.mark("goal", "Goal — Test", 5, ctx.time, 0, 2)
	rec.flush(ctx.time)
	var dir := "user://test_highlights"
	var path := HighlightsStore.save({"home": 0, "away": 1, "stadium": "german", "home_color": Color.RED, "db": RefCounted.new()},
		"Alpha", "Beta", [1, 0], rec.clips, dir)
	check(path != "" and FileAccess.file_exists(path), "highlights saved")
	var list := HighlightsStore.list(dir)
	check(list.size() >= 1 and int(list[0]["clips"]) == 1, "listed with its clip count")
	var d := HighlightsStore.load_file(path)
	check(not d.is_empty(), "file loads")
	check(str((d["config"] as Dictionary).get("stadium", "")) == "german" and not (d["config"] as Dictionary).has("db"), "config kept, objects dropped")
	check((d["clips"] as Array).size() == 1 and str(d["clips"][0]["kind"]) == "goal", "clip restored")
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(dir)
	done()


func test_commentary_avoids_repetition_and_paces_itself() -> void:
	var c := Commentary.new(1234)
	var ctx := {"player": "Ana Test", "team": "Alpha FC", "opp": "Beta", "score": "ALP 1, BET 0", "minute": 12, "keeper": "Kim"}
	var bank_size := (Commentary.LINES["goal"] as Array).size()
	var seen := {}
	var prev := ""
	var t := 0.0
	for i in 40:
		t += 10.0
		var line := c.say("goal", t, ctx)
		check(line != "", "goals are always commented")
		check(not line.contains("{"), "placeholders filled: " + line)
		check(line != prev, "no immediate repeat")
		seen[line] = int(seen.get(line, 0)) + 1
		prev = line
	check(seen.size() == bank_size, "every goal line used over 40 goals (%d of %d)" % [seen.size(), bank_size])
	# A repeat needs most of the bank in between.
	var c2 := Commentary.new(99)
	var order := []
	for i in 24:
		order.append(c2.say("save", float(i) * 10.0, ctx))
	var min_gap := 999
	for i in order.size():
		for j in range(i + 1, order.size()):
			if order[j] == order[i]:
				min_gap = mini(min_gap, j - i)
				break
	check(min_gap >= (Commentary.LINES["save"] as Array).size() - 2, "a save line returns only after %d others (min gap %d)" % [(Commentary.LINES["save"] as Array).size() - 3, min_gap])
	# Pacing: a low-priority line right after another is suppressed; a goal is not.
	var c3 := Commentary.new(5)
	check(c3.say("shot", 100.0, ctx) != "", "shot commented")
	check(c3.say("corner", 101.0, ctx) == "", "corner one second later stays quiet")
	check(c3.say("goal", 101.5, ctx) != "", "goal always interrupts")
	for ev in Commentary.LINES:
		for l in Commentary.LINES[ev]:
			check(not str(l).contains(" he ") and not str(l).contains(" his "), "line avoids gendered pronouns: " + str(l))
	done()


func test_procedural_audio_is_valid() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1
	var sounds := {"ooh": AudioSynth.ooh(rng), "applause": AudioSynth.applause(rng), "chant": AudioSynth.chant(rng),
		"crowd_hot": AudioSynth.crowd_hot(rng), "step": AudioSynth.step(rng), "tackle": AudioSynth.tackle(rng), "pa": AudioSynth.pa_chime()}
	for k in sounds:
		var s: PackedFloat32Array = sounds[k]
		var peak := 0.0
		var energy := 0.0
		var finite := true
		for v in s:
			if is_nan(v) or is_inf(v):
				finite = false
			peak = maxf(peak, absf(v))
			energy += v * v
		var rms := sqrt(energy / maxf(s.size(), 1))
		check(finite, k + " has finite samples")
		between(peak, 0.05, 1.6, k + " peak level")
		check(rms > 0.005, "%s is audible (rms %.3f)" % [k, rms])
	var music := AudioSynth.music(rng)
	near(float(music.size()) / AudioSynth.RATE, 4 * 4 * 60.0 / 110.0, 0.05, "music loop is 4 bars at 110 bpm")
	var q := music.slice(0, 2000)
	var tail := music.slice(music.size() - 2000)
	var jump := absf(music[0] - music[music.size() - 1])
	check(jump < 0.3, "music loop seam is smooth (%.3f)" % jump)
	check(q.size() == 2000 and tail.size() == 2000, "slices")
	done()
