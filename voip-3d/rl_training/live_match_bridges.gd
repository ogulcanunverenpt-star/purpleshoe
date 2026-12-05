extends Node

const BRIDGE_SCRIPT = preload("res://rl_training/rl_bridge.gd")

var bridges: Dictionary = {}


func setup(game: Node, manager: Node, port: int, host: String) -> bool:
	for team in [manager.TEAM_BLUE, manager.TEAM_RED]:
		var bridge = BRIDGE_SCRIPT.new()
		bridge.live_match = true
		add_child(bridge)
		if not bridge.setup(game, manager, team, "rl", false, port, host):
			bridge.queue_free()
			return not bridges.is_empty()
		bridges[team] = bridge
		bridge.finished.connect(func(): bridges.erase(team))
		print("RL bridge connected for team %d at %s:%d" % [team, host, port])
	return not bridges.is_empty()


func controls(player: CharacterBody3D) -> bool:
	var bridge = bridges.get(player.team)
	return bridge != null and bridge.controls(player)


func input_for(player: CharacterBody3D) -> Dictionary:
	return bridges[player.team].input_for(player)


func try_ball_action(player: CharacterBody3D) -> void:
	bridges[player.team].try_ball_action(player)


func record_script_move(_player: CharacterBody3D, _state: Dictionary) -> void:
	pass


func record_script_action(_actor_name: String, _action: String) -> void:
	pass


func finish() -> void:
	for bridge in bridges.values():
		bridge._finish()
		bridge.queue_free()
