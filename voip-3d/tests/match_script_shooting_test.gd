extends SceneTree


func _initialize() -> void:
	call_deferred("_run")


func _check(condition: bool, message: String) -> bool:
	if not condition:
		push_error(message)
		quit(1)
	return condition


func _run() -> void:
	root.multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	var manager := root.get_node("MatchManager")
	manager.start_server(manager.TEAM_RED, manager.ROLE_PLAYER, "Test", false, 5, manager.MODE_MATCH, false)
	if change_scene_to_file("res://match.tscn") != OK:
		push_error("Could not load match scene.")
		quit(1)
		return
	for _frame in range(5):
		await process_frame
	var world := current_scene
	var game := world.get_node("FootballMatchController")
	var players := world.get_node("players")
	game.set_physics_process(false)
	for player in players.get_children():
		player.set_physics_process(false)
		if player is CharacterBody3D:
			player.global_position = Vector3(30, 0, 40)
	var passer := players.get_node("10105") as CharacterBody3D
	var defender := players.get_node("10000") as CharacterBody3D
	var keeper := players.get_node("10010") as CharacterBody3D
	passer.global_position = Vector3(0, 0, game.FIELD_HALF_LENGTH - 30.0)
	keeper.global_position = Vector3(0, 0, game.FIELD_HALF_LENGTH - 3.0)
	game.ball.global_position = Vector3(0, game.BALL_RADIUS, game.FIELD_HALF_LENGTH - 30.0)
	var clear_shot: Vector3 = game._ai_clear_shot_direction(passer, game._attack_sign(passer.team))
	if not _check(clear_shot != Vector3.ZERO, "AI did not find an open shot at 30 metres."):
		return
	defender.global_position = Vector3(0, 0, game.FIELD_HALF_LENGTH - 27.0)
	if not _check(game._ai_clear_shot_direction(passer, game._attack_sign(passer.team)) == Vector3.ZERO, "AI considered a fully blocked shot open."):
		return
	defender.global_position = Vector3(-1.3, 0, game.FIELD_HALF_LENGTH - 15.0)
	clear_shot = game._ai_clear_shot_direction(passer, game._attack_sign(passer.team))
	if not _check(clear_shot != Vector3.ZERO and clear_shot.x > -0.02, "AI did not find an alternative open shooting lane."):
		return
	defender.global_position = Vector3(30, 0, 40)
	game.ball.global_position.z -= 0.1
	if not _check(game._ai_clear_shot_direction(passer, game._attack_sign(passer.team)) == Vector3.ZERO, "AI considered a shot beyond 30 metres in range."):
		return
	game.ball.global_position.z += 0.1
	game.ball.freeze = false
	game.ball_owner_name = passer.name
	game.game_started = true
	game.kickoff_team = -1
	game.kickoff_delay = 0.0
	game.selected_entity_by_peer[1] = "10108"
	game.try_ai_ball_action(passer)
	if not _check(game.ball_owner_name.is_empty() and game.last_ball_actor_name == passer.name \
			and game.pass_origin_name.is_empty() and game.ball.linear_velocity.z > 0.0, "AI did not take its open 30-metre shot."):
		return
	game.second_half = true
	game.ball.global_position = Vector3(0, game.BALL_RADIUS, -game.FIELD_HALF_LENGTH + 30.0)
	keeper.global_position = Vector3(0, 0, -game.FIELD_HALF_LENGTH + 3.0)
	clear_shot = game._ai_clear_shot_direction(passer, game._attack_sign(passer.team))
	if not _check(clear_shot.z < 0.0, "AI did not find an open shot toward the reversed goal."):
		return
	print("PASS script AI shooting")
	world.queue_free()
	await process_frame
	quit(0)
