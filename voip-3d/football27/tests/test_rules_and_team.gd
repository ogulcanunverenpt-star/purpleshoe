extends TestBase


func test_goal_detection() -> void:
	var r := BallPhysics.RADIUS
	var hl := FieldDims.HALF_LENGTH
	check(not FieldDims.is_goal(Vector3(hl, 0.5, 0), r, 1), "ball on the line is not a goal")
	check(not FieldDims.is_goal(Vector3(hl + r * 0.9, 0.5, 0), r, 1), "ball partly over the line is not a goal")
	check(FieldDims.is_goal(Vector3(hl + r + 0.01, 0.5, 0), r, 1), "ball wholly over the line is a goal")
	check(not FieldDims.is_goal(Vector3(hl + 0.5, 0.5, 4.0), r, 1), "outside the post is not a goal")
	check(not FieldDims.is_goal(Vector3(hl + 0.5, 2.6, 0.0), r, 1), "over the bar is not a goal")
	check(FieldDims.is_goal(Vector3(-hl - 0.5, 0.5, -2.0), r, -1), "left goal works")
	check(not FieldDims.is_goal(Vector3(-hl - 0.5, 0.5, -2.0), r, 1), "wrong side is not a goal")
	done()


func test_out_of_play() -> void:
	var r := BallPhysics.RADIUS
	check(not FieldDims.is_out_of_play(Vector3(0, 0, FieldDims.HALF_WIDTH), r), "ball on the touchline is in play")
	check(FieldDims.is_out_of_play(Vector3(0, 0, FieldDims.HALF_WIDTH + 0.2), r), "ball over the touchline is out")
	done()


func test_penalty_area() -> void:
	check(FieldDims.is_inside_penalty_area(Vector3(45, 0, 5), 1), "inside right box")
	check(not FieldDims.is_inside_penalty_area(Vector3(30, 0, 5), 1), "outside right box")
	check(not FieldDims.is_inside_penalty_area(Vector3(45, 0, 5), -1), "not in left box")
	done()


func test_formations_valid() -> void:
	for id in ["4-3-3", "4-4-2"]:
		var f := Formation.create(id)
		check(f.slots.size() == 11, "%s has 11 slots" % id)
		check(f.roles.size() == 11, "%s has 11 roles" % id)
		for side in [1, -1]:
			for ball in [Vector3.ZERO, Vector3(40, 0, 20), Vector3(-40, 0, -20)]:
				var gk := f.world_position(0, side, ball, false)
				for i in 11:
					var p := f.world_position(i, side, ball, i % 2 == 0)
					check(absf(p.x) <= FieldDims.HALF_LENGTH and absf(p.z) <= FieldDims.HALF_WIDTH, "%s slot %d on pitch" % [id, i])
					if i > 0:
						check(p.x * side > gk.x * side, "%s outfield slot %d ahead of keeper" % [id, i])
	done()


func test_team_generation_deterministic() -> void:
	var a := TeamData.generate("Northbridge Athletic", "NBA", Color(0.8, 0.1, 0.2), 42, 75.0)
	var b := TeamData.generate("Northbridge Athletic", "NBA", Color(0.8, 0.1, 0.2), 42, 75.0)
	check(a.player_names == b.player_names, "same seed -> same names")
	check(a.attributes.size() == 11, "11 players")
	check(a.attributes[0].gk_diving > a.attributes[5].gk_diving, "keeper has better goalkeeping")
	done()


func test_attribute_effects() -> void:
	var slow := PlayerAttributes.new()
	slow.pace = 40
	var fast := PlayerAttributes.new()
	fast.pace = 95
	check(fast.sprint_speed() > slow.sprint_speed() + 1.0, "pace raises top speed")
	between(fast.sprint_speed(), 8.5, 9.8, "elite sprint speed m/s")
	var calm := PlayerAttributes.new()
	calm.ball_control = 95
	check(calm.max_trap_speed() > slow.max_trap_speed(), "control raises trap speed")
	done()
