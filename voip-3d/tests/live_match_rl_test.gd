extends SceneTree

const BRIDGE = preload("res://rl_training/rl_bridge.gd")
class FakeGame extends Node:
	var human := false
	var selected := false

	func _has_human_controller(_player: CharacterBody3D) -> bool:
		return human

	func _is_player_selected(_player: CharacterBody3D) -> bool:
		return selected


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var game := FakeGame.new()
	var bridge := BRIDGE.new()
	var player = load("res://character.gd").new()
	bridge.game = game
	bridge.live_match = true
	bridge.learner_team = 0
	player.team = 0
	game.human = true
	game.selected = true
	if bridge.controls(player):
		_fail("RL took control of the human-selected player.")
		return
	game.selected = false
	if not bridge.controls(player):
		_fail("RL did not control an unselected teammate.")
		return
	game.human = false
	game.selected = true
	if not bridge.controls(player):
		_fail("RL did not control an unmanned team.")
		return
	player.team = 1
	if bridge.controls(player):
		_fail("RL controlled the other team's player.")
		return
	bridge.finished_flag = true
	player.team = 0
	if bridge.controls(player):
		_fail("A finished RL bridge still controls players.")
		return
	player.free()
	bridge.free()
	game.free()
	print("PASS live match RL control")
	quit(0)


func _fail(message: String) -> void:
	push_error(message)
	quit(1)
