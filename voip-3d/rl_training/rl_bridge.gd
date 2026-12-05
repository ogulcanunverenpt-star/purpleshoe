extends Node
# Lock-step bridge between the real match simulation and the Python trainer.
# Every DECISION_TICKS physics frames the bridge sends observations for the
# players it controls and blocks until the trainer replies with actions.
# Character and controller hooks read the stored decisions in between.

signal finished

const DECISION_TICKS := 6
const ACT_NONE := 0
const ACT_PASS := 1
const ACT_SHOT := 2
const ACT_THROUGH := 3
const ACT_TACKLE := 4
const ACT_CROSS := 5
const ACT_DRIBBLE := 6
const SHOT_RANGE := 32.0
const SHOT_GOOD_RANGE := 22.0
const PASS_FORWARD_REWARD := 0.05
const CROSS_MIN_WIDTH := 12.0
const CROSS_WRONG_PENALTY := 0.01
const DRIBBLE_REWARD := 0.01
const RUN_REWARD := 0.01
const RUN_MAX_METERS := 2.0
const DRIBBLE_SPEED := 4.5
const KEEPER_LEARNS := false
const KEEPER_MAX_DEPTH := 12.0
const KEEPER_HALF_WIDTH := 9.0
const KEEPER_OUT_PENALTY := 0.01
const POLICY_ZONE := 8.0
const GOAL_REWARD := 5.0
const KEEPER_CLAIM_REWARD := 0.5
const SIDE_LEARNER := "learner"
const SIDE_OPPONENT := "opponent"

var game: Node
var manager
var mode := "rl"
var learner_team := 1
var opponent_policy := false
var live_match := false
var tick := 0
var match_started := false
var finished_flag := false
var client := StreamPeerTCP.new()
var rx_buffer := ""
var decisions: Dictionary = {}
var pending_ball: Dictionary = {}
var fresh_decision: Dictionary = {}
var executed_ball: Dictionary = {}
var script_index: Dictionary = {}
var samples: Array = []
var last_red := 0
var last_blue := 0
var last_ball_z := 0.0
var last_owner := ""
var pending_bonus := 0.0
var last_field_z: Dictionary = {}
var academy: RefCounted
var episode_outcome := ""


func setup(match_game: Node, match_manager: Node, team: int, run_mode: String, opponent_is_policy: bool, port: int, host: String = "127.0.0.1") -> bool:
	game = match_game
	manager = match_manager
	learner_team = team
	mode = run_mode
	opponent_policy = opponent_is_policy
	last_red = game.red_score
	last_blue = game.blue_score
	last_ball_z = game.ball.global_position.z
	client.connect_to_host(host, port)
	for _i in range(1000):
		client.poll()
		var status := client.get_status()
		if status == StreamPeerTCP.STATUS_CONNECTED:
			return true
		if status == StreamPeerTCP.STATUS_ERROR:
			break
		OS.delay_msec(10)
	push_error("RL bridge could not reach the trainer at %s:%d." % [host, port])
	return false


func controls(player: CharacterBody3D) -> bool:
	if mode != "rl" or finished_flag:
		return false
	if academy != null:
		return academy.controls(player)
	if live_match:
		return player.team == learner_team and not (game._has_human_controller(player) and game._is_player_selected(player))
	if opponent_policy:
		return true
	if player.team != learner_team:
		return false
	# Keeper stays scripted until KEEPER_LEARNS is enabled; field players learn only with possession, beyond the scripted zone.
	if player.role == manager.ROLE_GOALKEEPER:
		return KEEPER_LEARNS
	if not game._team_has_ball_control(learner_team):
		return false
	return game._attack_sign(learner_team) * player.global_position.z > POLICY_ZONE


func input_for(player: CharacterBody3D) -> Dictionary:
	var decision: Dictionary = decisions.get(String(player.name), {})
	var move: Vector2 = decision.get("move", Vector2.ZERO)
	var world_move := Vector3(move.x, 0.0, move.y)
	if player.role == manager.ROLE_GOALKEEPER:
		world_move = _keeper_clamped_move(player, world_move)
	if world_move.length() > 1.0:
		world_move = world_move.normalized()
	return {
		"world_move": world_move,
		"yaw": player.rotation.y,
		"sprint": bool(decision.get("sprint", false)),
		"jump": false,
	}


func _keeper_depth(player: CharacterBody3D) -> float:
	return game.FIELD_HALF_LENGTH + game._attack_sign(player.team) * player.global_position.z


func _keeper_outside_box(player: CharacterBody3D) -> bool:
	return _keeper_depth(player) > KEEPER_MAX_DEPTH or absf(player.global_position.x) > KEEPER_HALF_WIDTH


func _keeper_clamped_move(player: CharacterBody3D, world_move: Vector3) -> Vector3:
	var attack: float = game._attack_sign(player.team)
	if _keeper_depth(player) > KEEPER_MAX_DEPTH and world_move.z * attack > 0.0:
		world_move.z = -attack * 0.8
	if absf(player.global_position.x) > KEEPER_HALF_WIDTH and world_move.x * signf(player.global_position.x) > 0.0:
		world_move.x = -signf(player.global_position.x) * 0.8
	return world_move



func try_ball_action(player: CharacterBody3D) -> void:
	var player_name := String(player.name)
	var fresh := bool(fresh_decision.get(player_name, false))
	fresh_decision[player_name] = false
	var action := int(pending_ball.get(player_name, ACT_NONE))
	pending_ball[player_name] = ACT_NONE
	if game.ball == null or game.ball.freeze or not game.game_started:
		return
	var attack_sign: float = game._attack_sign(player.team)
	if academy == null and fresh and action == ACT_NONE and _can_force_shot(player, attack_sign):
		action = ACT_SHOT
		executed_ball[player_name] = ACT_SHOT
	if action == ACT_NONE:
		return
	if action == ACT_SHOT and game.FIELD_HALF_LENGTH - attack_sign * player.global_position.z > SHOT_RANGE:
		pending_bonus -= 0.02
		return
	if action == ACT_TACKLE:
		var other_team: int = manager.TEAM_RED if player.team == manager.TEAM_BLUE else manager.TEAM_BLUE
		game._try_ai_tackle(player, other_team)
		return
	if player.global_position.distance_to(game.ball.global_position) > 2.25:
		return
	if not game._team_has_ball_control(player.team) or game._ball_carrier(player.team) != player:
		return
	if action == ACT_DRIBBLE:
		_dribble_touch(player, attack_sign)
		return
	var direction := Vector3.ZERO
	var power := 0.65
	var curve := 0.0
	var receiver_name := ""
	var action_name := ""
	if player.role == manager.ROLE_GOALKEEPER:
		action_name = "clearance"
		direction = Vector3(0.0, 0.25, attack_sign)
	elif action == ACT_SHOT:
		if game.FIELD_HALF_LENGTH - attack_sign * player.global_position.z <= SHOT_GOOD_RANGE:
			pending_bonus += 0.02
		action_name = "shot"
		direction = game._ai_shot_direction(player, attack_sign)
		power = 0.8
		curve = signf(player.global_position.x) * attack_sign * 0.4
	elif action == ACT_CROSS:
		if absf(player.global_position.x) < CROSS_MIN_WIDTH:
			pending_bonus -= CROSS_WRONG_PENALTY
			return
		action_name = "cross"
		var box_target := Vector3(-signf(player.global_position.x) * 6.0, 0.0, attack_sign * (game.FIELD_HALF_LENGTH - 8.0))
		direction = box_target - game.ball.global_position
		power = 0.7
	else:
		var receiver: CharacterBody3D = game._best_forward_teammate(player)
		if receiver == null:
			return
		receiver_name = String(receiver.name)
		if action == ACT_THROUGH:
			action_name = "through"
			direction = game._through_target(receiver) - game.ball.global_position
			power = clampf((direction.length() - 6.0) / 16.0, 0.35, 0.82)
		else:
			action_name = "pass"
			direction = (receiver.global_position + receiver.velocity * 0.2) - game.ball.global_position
			power = clampf((direction.length() - 5.0) / 18.0, 0.3, 0.78)
	if player.role != manager.ROLE_GOALKEEPER:
		direction.y = 0.0
	game._handle_ball_action(0, player_name, direction, power, curve, action_name, true, false, receiver_name)


func _can_force_shot(player: CharacterBody3D, attack_sign: float) -> bool:
	if player.role == manager.ROLE_GOALKEEPER or player.team != learner_team:
		return false
	if game.FIELD_HALF_LENGTH - attack_sign * player.global_position.z > SHOT_GOOD_RANGE:
		return false
	if player.global_position.distance_to(game.ball.global_position) > 2.25:
		return false
	return game._team_has_ball_control(player.team) and game._ball_carrier(player.team) == player


func _dribble_touch(player: CharacterBody3D, attack_sign: float) -> void:
	var ball: RigidBody3D = game.ball
	var forward := Vector3(-ball.global_position.x * 0.02, 0.0, attack_sign).normalized()
	var carrier_speed := Vector3(player.velocity.x, 0.0, player.velocity.z).dot(forward)
	ball.linear_velocity = forward * maxf(DRIBBLE_SPEED, carrier_speed + 1.5)
	ball.angular_velocity = Vector3.ZERO
	ball.sleeping = false
	game.ball_owner_name = ""
	game.last_ball_actor_name = String(player.name)
	game.last_kick_control_until = Time.get_ticks_msec() + 350
	game.ai_ball_action_cooldown_until = Time.get_ticks_msec() + 300
	pending_bonus += DRIBBLE_REWARD


func record_script_move(player: CharacterBody3D, state: Dictionary) -> void:
	if mode != "imitate" or player.team != learner_team or tick % DECISION_TICKS != 0:
		return
	var move: Vector3 = state.get("world_move", Vector3.ZERO)
	var move_xz := Vector2(move.x, move.z)
	if move_xz.length() > 1.0:
		move_xz = move_xz.normalized()
	script_index[String(player.name)] = samples.size()
	samples.append({
		"o": _obs(player),
		"m": [move_xz.x, move_xz.y],
		"s": 1 if state.get("sprint", false) else 0,
		"b": ACT_NONE,
	})


func record_script_action(actor_name: String, action: String) -> void:
	if not script_index.has(actor_name):
		return
	var index := int(script_index[actor_name])
	script_index.erase(actor_name)
	if index < samples.size():
		samples[index]["b"] = _action_index(action)


func _action_index(action: String) -> int:
	match action:
		"pass", "clearance":
			return ACT_PASS
		"cross":
			return ACT_CROSS
		"shot", "power_shot":
			return ACT_SHOT
		"through", "lofted_through":
			return ACT_THROUGH
	return ACT_NONE


func _physics_process(delta: float) -> void:
	if finished_flag:
		return
	tick += 1
	if game.game_started:
		match_started = true
	elif match_started:
		_finish()
		return
	if academy != null and match_started:
		episode_outcome = academy.outcome(delta)
		if not episode_outcome.is_empty():
			_finish()
			return
	if mode == "imitate" or not match_started or tick % DECISION_TICKS != 0:
		return
	_decide()


func _decide() -> void:
	var reward := _team_reward()
	var agents := {}
	for child in game.players.get_children():
		var player := child as CharacterBody3D
		if player == null or not controls(player):
			continue
		var agent := {
			"o": _obs(player),
			"side": SIDE_LEARNER if player.team == learner_team else SIDE_OPPONENT,
		}
		if executed_ball.has(String(player.name)):
			agent["x"] = int(executed_ball[String(player.name)])
		agents[String(player.name)] = agent
	executed_ball.clear()
	var reply = _exchange({"type": "step", "r": reward, "agents": agents})
	if reply == null:
		push_error("RL trainer connection lost; returning to scripted AI.")
		_finish()
		return
	decisions.clear()
	var actions: Dictionary = reply.get("a", {})
	for player_name in actions:
		var entry: Dictionary = actions[player_name]
		var move: Array = entry.get("m", [0.0, 0.0])
		decisions[player_name] = {
			"move": Vector2(clampf(float(move[0]), -1.0, 1.0), clampf(float(move[1]), -1.0, 1.0)),
			"sprint": int(entry.get("s", 0)) == 1,
		}
		pending_ball[player_name] = clampi(int(entry.get("b", ACT_NONE)), 0, ACT_DRIBBLE)
		fresh_decision[player_name] = true


func _team_reward() -> float:
	var sign := 1.0 if learner_team == manager.TEAM_RED else -1.0
	var goal_delta := float((game.red_score - last_red) - (game.blue_score - last_blue)) * sign
	last_red = game.red_score
	last_blue = game.blue_score
	var reward := goal_delta * GOAL_REWARD
	var ball_z: float = game.ball.global_position.z
	var attack: float = game._attack_sign(learner_team)
	reward += clampf(attack * (ball_z - last_ball_z), -3.0, 3.0) * 0.01
	last_ball_z = ball_z
	var owner := String(game.ball_owner_name)
	if owner != last_owner and not owner.is_empty():
		var owner_node: CharacterBody3D = game.get_player_node(owner)
		var previous_node: CharacterBody3D = game.get_player_node(last_owner)
		if owner_node != null and owner_node.team == learner_team and owner_node.role == manager.ROLE_GOALKEEPER:
			reward += KEEPER_CLAIM_REWARD
		var previous_is_learner: bool = previous_node != null and previous_node.team == learner_team
		if owner_node != null and owner_node.team == learner_team and previous_is_learner and previous_node != owner_node:
			reward += 0.1
			if attack * (owner_node.global_position.z - previous_node.global_position.z) > 0.0:
				reward += PASS_FORWARD_REWARD
		elif owner_node != null and owner_node.team != learner_team and previous_is_learner:
			reward -= 0.05
	if not owner.is_empty():
		last_owner = owner
	var carrier_node: CharacterBody3D = game.get_player_node(owner) if not owner.is_empty() else null
	if academy == null and carrier_node != null and carrier_node.team == learner_team:
		reward += 0.005
	reward += pending_bonus
	pending_bonus = 0.0
	var has_ball: bool = game._team_has_ball_control(learner_team)
	for child in game.players.get_children():
		var field_player := child as CharacterBody3D
		if field_player == null or field_player.team != learner_team:
			continue
		var name_key := String(field_player.name)
		var z: float = field_player.global_position.z
		var previous_z: float = float(last_field_z.get(name_key, z))
		last_field_z[name_key] = z
		if KEEPER_LEARNS or field_player.role == manager.ROLE_GOALKEEPER:
			continue
		if has_ball and name_key != owner and attack * z > POLICY_ZONE:
			reward += clampf(attack * (z - previous_z), 0.0, RUN_MAX_METERS) * RUN_REWARD
	if KEEPER_LEARNS:
		for child in game.players.get_children():
			var keeper := child as CharacterBody3D
			if keeper != null and keeper.team == learner_team and keeper.role == manager.ROLE_GOALKEEPER and _keeper_outside_box(keeper):
				reward -= KEEPER_OUT_PENALTY
	return reward


func _obs(player: CharacterBody3D) -> Array:
	var field_half_width: float = game.FIELD_HALF_WIDTH
	var field_half_length: float = game.FIELD_HALF_LENGTH
	var attack: float = game._attack_sign(player.team)
	var ball: RigidBody3D = game.ball
	var ball_rel := ball.global_position - player.global_position
	var owner := String(game.ball_owner_name)
	var owner_node: CharacterBody3D = game.get_player_node(owner)
	var owned_by_self := 1.0 if owner == String(player.name) else 0.0
	var owned_by_mate := 1.0 if owner_node != null and owner_node.team == player.team and owned_by_self == 0.0 else 0.0
	var owned_by_opp := 1.0 if owner_node != null and owner_node.team != player.team else 0.0
	var goal := Vector3(0.0, 0.0, attack * field_half_length) - player.global_position
	var nearest_opp := _nearest(player, true)
	var nearest_mate := _nearest(player, false)
	var opp_rel: Vector3 = nearest_opp.global_position - player.global_position if nearest_opp != null else Vector3(30.0, 0.0, 30.0)
	var mate_rel: Vector3 = nearest_mate.global_position - player.global_position if nearest_mate != null else Vector3(30.0, 0.0, 30.0)
	var clock_total := float(manager.match_duration_minutes * 60)
	var score_sign := 1.0 if player.team == manager.TEAM_RED else -1.0
	var score_diff := float(game.red_score - game.blue_score) * score_sign
	var last_actor: CharacterBody3D = game.get_player_node(game.last_ball_actor_name)
	var last_actor_is_mate := 1.0 if last_actor != null and last_actor.team == player.team else 0.0
	return [
		player.global_position.x / field_half_width,
		player.global_position.z / field_half_length,
		player.velocity.x / 8.0,
		player.velocity.z / 8.0,
		1.0 if player.role == manager.ROLE_GOALKEEPER else 0.0,
		attack,
		ball_rel.x / 30.0,
		ball_rel.z / 30.0,
		ball.global_position.y / 3.0,
		ball.linear_velocity.x / 15.0,
		ball.linear_velocity.z / 15.0,
		owned_by_self,
		owned_by_mate,
		owned_by_opp,
		ball_rel.length() / 30.0,
		goal.x / field_half_width,
		goal.z / field_half_length,
		opp_rel.x / 30.0,
		opp_rel.z / 30.0,
		opp_rel.length() / 30.0,
		mate_rel.x / 30.0,
		mate_rel.z / 30.0,
		mate_rel.length() / 30.0,
		clampf(float(game.match_clock) / clock_total, 0.0, 1.0),
		clampf(score_diff / 5.0, -1.0, 1.0),
		1.0 if game.second_half else 0.0,
		score_sign,
		1.0 if player.sprint_active else 0.0,
		1.0 if owner.is_empty() else 0.0,
		last_actor_is_mate,
		absf(goal.z) / field_half_length,
		1.0,
	]


# Nearest opponent when opponents is true, otherwise nearest teammate (excluding player).
func _nearest(player: CharacterBody3D, opponents: bool) -> CharacterBody3D:
	var best: CharacterBody3D = null
	var best_distance := INF
	for child in game.players.get_children():
		var other := child as CharacterBody3D
		if other == null or other == player or (other.team != player.team) != opponents:
			continue
		if academy != null and not other.can_process():
			continue
		var distance := other.global_position.distance_squared_to(player.global_position)
		if distance < best_distance:
			best_distance = distance
			best = other
	return best


func _exchange(message: Dictionary):
	if not _send(message):
		return null
	return _read_message()


func _send(message: Dictionary) -> bool:
	if client.get_status() != StreamPeerTCP.STATUS_CONNECTED:
		return false
	var line := JSON.stringify(message) + "\n"
	return client.put_data(line.to_utf8_buffer()) == OK


func _read_message():
	while true:
		var newline := rx_buffer.find("\n")
		if newline >= 0:
			var line := rx_buffer.substr(0, newline)
			rx_buffer = rx_buffer.substr(newline + 1)
			return JSON.parse_string(line)
		client.poll()
		if client.get_status() != StreamPeerTCP.STATUS_CONNECTED:
			return null
		var available := client.get_available_bytes()
		if available > 0:
			var result := client.get_partial_data(available)
			if result[0] == OK:
				rx_buffer += (result[1] as PackedByteArray).get_string_from_utf8()
		else:
			OS.delay_usec(200)
	return null


func _finish() -> void:
	if finished_flag:
		return
	finished_flag = true
	decisions.clear()
	pending_ball.clear()
	var payload := {"type": "done", "r": _team_reward(), "red": game.red_score, "blue": game.blue_score}
	if academy != null:
		payload["outcome"] = episode_outcome
		if episode_outcome != "goal":
			payload["r"] -= 1.0
	if mode == "imitate":
		payload["samples"] = samples
	_send(payload)
	client.disconnect_from_host()
	finished.emit()
