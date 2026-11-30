extends SceneTree
# Headless entry point for RL training. Runs one real match with AI-only teams
# and connects the RL bridge to the Python trainer.
#
# godot --headless --fixed-fps 60 --path voip-3d -s res://rl_training/rl_runner.gd -- \
#   --port=5005 --learner=red --opponent=scripted --mode=rl --minutes=2

const BRIDGE_SCRIPT := "res://rl_training/rl_bridge.gd"
const ACADEMY_SCRIPT := preload("res://rl_training/academy_scenarios.gd")
const MAX_SETUP_FRAMES := 1200

var options := {
	"port": "5005",
	"learner": "red",
	"opponent": "scripted",
	"mode": "rl",
	"minutes": "2",
	"scenario": "match",
}


func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--") and argument.contains("="):
			var parts := argument.substr(2).split("=", true, 1)
			options[parts[0]] = parts[1]
	call_deferred("_run")


func _fail(message: String) -> void:
	push_error(message)
	quit(1)


func _run() -> void:
	var mode := String(options.mode)
	if mode != "rl" and mode != "imitate":
		_fail("Unknown mode: %s" % mode)
		return
	var scenario := String(options.scenario)
	if scenario != "match" and not ACADEMY_SCRIPT.NAMES.has(scenario):
		_fail("Unknown scenario: %s" % scenario)
		return
	if scenario != "match" and String(options.opponent) != "scripted":
		_fail("Academy scenarios require a scripted opponent.")
		return
	var opponent_policy := String(options.opponent) == "policy"
	var minutes := clampi(int(options.minutes), 5, 90)

	var peer := ENetMultiplayerPeer.new()
	if peer.create_server(0, 1) != OK:
		_fail("Could not start the RL match server.")
		return
	root.multiplayer.multiplayer_peer = peer
	var matrix = root.get_node_or_null("MatrixClient")
	if matrix != null:
		matrix.access_token = ""
	var manager = root.get_node("MatchManager")
	var learner_team: int = manager.TEAM_RED
	if String(options.learner) == "blue":
		learner_team = manager.TEAM_BLUE
	manager.ai_only_match = true
	manager.start_server(manager.TEAM_RED, manager.ROLE_PLAYER, "RL", true, minutes, manager.MODE_MATCH, false)
	manager.match_duration_minutes = minutes
	if change_scene_to_file("res://match.tscn") != OK:
		_fail("Could not load the match scene.")
		return
	var game = null
	for _frame in range(MAX_SETUP_FRAMES):
		await process_frame
		game = current_scene.get_node_or_null("FootballMatchController") if current_scene != null else null
		if game != null and game.game_started:
			break
	if game == null or not game.game_started:
		_fail("The AI-only match did not start.")
		return

	var bridge = load(BRIDGE_SCRIPT).new()
	bridge.name = "RLBridge"
	bridge.process_physics_priority = -100
	game.add_child(bridge)
	if not bridge.setup(game, manager, learner_team, mode, opponent_policy, int(options.port)):
		_fail("RL bridge setup failed.")
		return
	if scenario != "match":
		var academy := ACADEMY_SCRIPT.new()
		if not academy.setup(game, manager, learner_team, scenario):
			_fail("Academy scenario setup failed.")
			return
		bridge.academy = academy
		bridge.last_ball_z = game.ball.global_position.z
		bridge.last_owner = game.ball_owner_name
	game.rl_bridge = bridge
	await bridge.finished
	quit(0)
