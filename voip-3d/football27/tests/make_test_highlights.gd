extends SceneTree
## Writes one highlights file (name contains "f27test") for the Replay Theatre
## flow test; the caller deletes it afterwards.
func _initialize() -> void:
	FootballDB.use_user_override = false
	var ball := Ball.new()
	ball.world = BallWorld.create_stadium()
	var ctx := SimContext.new(ball, 4)
	var rules := MatchRules.new(ctx, 600.0)
	var teams := [ClubLibrary.make(0), ClubLibrary.make(1)]
	var fs: Array[Formation] = [Formation.create(teams[0].formation_id), Formation.create(teams[1].formation_id)]
	MatchFactory.build(ctx, rules, teams, fs)
	rules.begin(0)
	rules._begin_play()
	var rec := ReplayRecorder.new()
	var dt := 1.0 / 120.0
	for i in int(12.0 / dt):
		ctx.tick(dt)
		rec.record(ctx.time, dt, ctx.players, ball)
		if i == int(6.0 / dt):
			rec.mark("chance", "Test chance", 7, ctx.time, 0, 9)
	rec.flush(ctx.time)
	var path := HighlightsStore.save({"home": 0, "away": 1, "stadium": "spanish", "time": "sunset", "weather": "clear", "format": "11v11"},
		"F27test Home", "Away", [0, 0], rec.clips)
	var final_path := path.replace(path.get_file(), "f27test_" + path.get_file())
	DirAccess.rename_absolute(path, final_path)
	print("HIGHLIGHTS_FILE ", ProjectSettings.globalize_path(final_path))
	for p in ctx.players:
		p.free()
	ball.free()
	quit()
