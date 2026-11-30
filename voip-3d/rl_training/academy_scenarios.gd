extends RefCounted

# Adapted training situations inspired by Google Research Football's
# Apache-2.0 licensed academy scenarios, using PurpleShoe's own match physics.
const NAMES := ["empty_goal", "run_to_score_with_keeper", "pass_and_shoot_with_keeper", "3_vs_1_with_keeper"]
const MAX_SECONDS := 20.0

var game: Node
var manager: Node
var learner_team: int
var attackers: Array[CharacterBody3D] = []
var elapsed := 0.0


func setup(match_game: Node, match_manager: Node, team: int, scenario: String) -> bool:
	if not NAMES.has(scenario):
		push_error("Unknown academy scenario: %s" % scenario)
		return false
	game = match_game
	manager = match_manager
	learner_team = team
	var attack: float = game._attack_sign(team)
	var opponents: Array[CharacterBody3D] = []
	var defending_keeper: CharacterBody3D
	for child in game.players.get_children():
		var player := child as CharacterBody3D
		if player == null:
			continue
		if player.team == team and player.role == manager.ROLE_PLAYER:
			attackers.append(player)
		elif player.team != team and player.role == manager.ROLE_PLAYER:
			opponents.append(player)
		elif player.team != team and player.role == manager.ROLE_GOALKEEPER:
			defending_keeper = player
	if attackers.size() < 3 or opponents.is_empty() or defending_keeper == null:
		push_error("Academy scenario requires a full match lineup.")
		return false
	var active_attackers := 1
	if scenario == "pass_and_shoot_with_keeper":
		active_attackers = 2
	elif scenario == "3_vs_1_with_keeper":
		active_attackers = 3
	var active: Array[CharacterBody3D] = []
	for index in range(active_attackers):
		active.append(attackers[index])
	if scenario != "empty_goal":
		active.append(defending_keeper)
	if scenario == "3_vs_1_with_keeper":
		active.append(opponents[0])
	var parking_index := 0
	for child in game.players.get_children():
		var player := child as CharacterBody3D
		if player == null:
			continue
		player.velocity = Vector3.ZERO
		player.match_movement_velocity = Vector3.ZERO
		player.contact_impulse = Vector3.ZERO
		if not active.has(player):
			player.process_mode = Node.PROCESS_MODE_DISABLED
			player.collision_layer = 0
			player.collision_mask = 0
			player.hide()
			# Keep inactive defenders beyond the goal so they do not create offside calls.
			player.global_position = Vector3(float(parking_index * 5), 0.0, attack * (2000.0 if player.team != team else -2000.0))
			parking_index += 1
	attackers.resize(active_attackers)
	var start_z := attack * (46.0 if scenario == "empty_goal" else 32.0)
	_place(attackers[0], Vector3(0.0, 0.0, start_z), attack)
	if active_attackers >= 2:
		_place(attackers[1], Vector3(8.0, 0.0, attack * 36.0), attack)
	if active_attackers >= 3:
		_place(attackers[2], Vector3(-8.0, 0.0, attack * 36.0), attack)
	if scenario != "empty_goal":
		_place(defending_keeper, Vector3(0.0, 0.0, attack * (game.FIELD_HALF_LENGTH - 2.0)), -attack)
	if scenario == "3_vs_1_with_keeper":
		_place(opponents[0], Vector3(0.0, 0.0, attack * 42.0), -attack)
	game.selected_entity_by_peer.clear()
	game.kickoff_team = -1
	game.kickoff_delay = 0.0
	game.set_piece_timer = 0.0
	game._clear_set_piece()
	game._clear_offside_state()
	game.ball.freeze = true
	game.ball.global_position = attackers[0].global_position + Vector3(0.0, game.BALL_RADIUS, attack * game.BALL_CONTROL_OFFSET)
	game.ball.linear_velocity = Vector3.ZERO
	game.ball.angular_velocity = Vector3.ZERO
	game.last_ball_position = game.ball.global_position
	game.last_ball_actor_name = attackers[0].name
	game.ball_owner_name = attackers[0].name
	game.ball.sleeping = false
	game.ball.freeze = false
	return true


func _place(player: CharacterBody3D, position: Vector3, attack: float) -> void:
	player.global_position = position
	player.spawn_position = position
	player.rotation.y = PI if attack > 0.0 else 0.0


func controls(player: CharacterBody3D) -> bool:
	if not attackers.has(player):
		return false
	var closest: CharacterBody3D
	var closest_distance := INF
	for attacker in attackers:
		var distance := attacker.global_position.distance_squared_to(game.ball.global_position)
		if distance < closest_distance:
			closest = attacker
			closest_distance = distance
	var owner: CharacterBody3D = game.get_player_node(game.ball_owner_name)
	return player == (owner if owner != null and attackers.has(owner) else closest)


func outcome(delta: float) -> String:
	elapsed += delta
	if game.goal_celebration_active:
		var learner_score: int = game.red_score if learner_team == manager.TEAM_RED else game.blue_score
		return "goal" if learner_score > 0 else "goal_conceded"
	if game.set_piece_active or game.set_piece_timer > 0.0 or game.ball.freeze:
		return "stoppage"
	var owner: CharacterBody3D = game.get_player_node(game.ball_owner_name)
	if owner != null and owner.team != learner_team:
		return "possession_lost"
	if elapsed >= MAX_SECONDS:
		return "timeout"
	return ""
