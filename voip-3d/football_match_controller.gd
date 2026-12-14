extends Node

enum AIState { PRESS, COVER, ATTACK_RUN, DRIBBLE }

const BALL_SCENE = preload("res://footballsoccer_ball.glb")
const GOAL_SCENE = preload("res://football_goal.glb")
const MATCH_AUDIO_SCRIPT = preload("res://football_match_audio.gd")
const MATCH_BALL_SCRIPT = preload("res://match_ball.gd")
const FOOTBALL_MODEL_UTILS = preload("res://football_model_utils.gd")
const DEFANS_ROLE_SCRIPT = preload("res://defans.gd")
const ORTASAHA_ROLE_SCRIPT = preload("res://ortasaha.gd")
const HUCUM_ROLE_SCRIPT = preload("res://hucum.gd")
const KALECI_ROLE_SCRIPT = preload("res://kaleci.gd")
const GOAL_NET_SETTLE_TIME := 1.2
const GOAL_NET_DAMP := 6.0
const FIELD_HALF_WIDTH := 34.0
const FIELD_HALF_LENGTH := 52.5
const BOUNDARY_WALL_HEIGHT := 24.0
const GOAL_HALF_WIDTH := 3.66
const GOAL_HEIGHT := 2.44
const PENALTY_AREA_HALF_WIDTH := 20.15
const PENALTY_AREA_DEPTH := 16.5
const SIX_YARD_DEPTH := 5.5
const SHOT_DIVE_DEPTH := 35.0
# Dive starts this many seconds before the ball arrives (dive animation takes ~0.72 s).
const KEEPER_DIVE_LEAD := 0.55
# Keeper reach is the lateral distance to the predicted crossing point, clamped to what a dive covers.
const KEEPER_REACH_MIN := 0.6
const KEEPER_REACH_MAX := 2.2
const KEEPER_HIGH_BALL_HEIGHT := 1.15
const KEEPER_GRAVITY := 9.8
const PENALTY_SPOT_DISTANCE := 11.0
const PENALTY_ARC_RADIUS := 9.15
const CENTER_CIRCLE_RADIUS := 9.15
const KICKOFF_CIRCLE_MARGIN := 0.35
const FREE_KICK_DEFENDER_DISTANCE := 10.0
const FREE_KICK_WALL_NEAR_AREA := 10.0
const CORNER_ARC_RADIUS := 1.0
const BALL_RADIUS := 0.11
const BALL_START := Vector3(0.0, BALL_RADIUS, 0.0)
const RED_GOAL_LINE_Z := -FIELD_HALF_LENGTH
const BLUE_GOAL_LINE_Z := FIELD_HALF_LENGTH
const BALL_LAYER := 4
const TACKLE_SPEED := 9.0
# Contact happens when the tackling foot reaches the ball in the animation (CR7 slide ~0.5 s, Soccer Tackle ~0.8 s).
const SLIDE_TACKLE_CONTACT_DELAY := 0.5
const FALL_TACKLE_CONTACT_DELAY := 1.3  # Soccer clip: foot reaches the ball; the victim falls from the same moment.
# Match the CR7 slide clip length (1.767 s) so the whole slide plays.
const SLIDE_TACKLE_DURATION := 1.767
const FALL_TACKLE_DURATION := 2.533
const PLAYER_SEPARATION := 0.9
const BALL_CONTROL_DISTANCE := 0.9
const BALL_CONTROL_OFFSET := 0.65
const DRIBBLE_LEAD_PER_SPEED := 0.07
const DRIBBLE_LEAD_MAX := 0.8
const BALL_CONTROL_STIFFNESS := 20.0
const POWER_SHOT_WINDUP := 0.45
# Keeper goal-kick clearance power cap: full charge would otherwise send the ball ~90 m.
const GOAL_KICK_MAX_POWER := 0.68
const TEAM_BLUE_COLOR := Color(0.08, 0.34, 0.95)
const TEAM_RED_COLOR := Color(0.9, 0.08, 0.12)

@onready var players: Node3D = $"../players"
@onready var ground: CSGBox3D = $"../CSGBox3D"
@onready var match_environment: Node3D = $"../MatchEnvironment"

var ball: RigidBody3D
var goal_nets: Dictionary = {}
var blue_score := 0
var red_score := 0
var match_clock := 300.0
var second_half := false
var game_started := false
var kickoff_delay := 0.0
var goal_celebration_active := false
var celebration_tweens: Array[Tween] = []
var set_piece_timer := 0.0
var set_piece_active := false
var set_piece_taker_name := ""
var set_piece_direction := Vector3.FORWARD
var set_piece_kind := ""
var set_piece_wall: Dictionary = {}
var set_piece_formation: Dictionary = {}
var foul_cooldown_until := 0
var pending_foul: Dictionary = {}
var restart_position := BALL_START
var ball_curve := 0.0
# Knuckleball (free kicks only): server-side flutter applied while the ball is in flight.
const KNUCKLE_FREQ := 2.6
const KNUCKLE_LATERAL_ACCEL := 55.0
const KNUCKLE_VERTICAL_ACCEL := 22.0
var knuckle_pending := false
var knuckle_in_flight := false
var knuckle_time := 0.0
var knuckle_side := 1.0
var knuckle_phase := 0.0
var kickoff_team := -1
var kickoff_wait := 0.0
var last_ball_actor_name := ""
var sync_timer := 0.0
var clock_sync_timer := 0.0
var last_ball_position := BALL_START
var diving_peers: Dictionary = {}
var contact_cooldowns: Dictionary = {}
var match_rng := RandomNumberGenerator.new()
var selected_entity_by_peer: Dictionary = {}
var controller_input_by_peer: Dictionary = {}
var possession_selection_revision_by_peer: Dictionary = {}
var local_possession_selection_revision := 0
var offside_team := -1
var offside_candidates: Dictionary = {}
var local_selected_entity: CharacterBody3D
var cross_run_assignments: Dictionary = {}
var ai_action_cooldowns: Dictionary = {}
var ai_tackle_cooldowns: Dictionary = {}
var ai_keeper_dive_cooldowns: Dictionary = {}
var ai_ball_action_cooldown_until := 0
var last_kick_control_until := 0
var last_kicker_collision: PhysicsBody3D
var ball_owner_name := ""
# Optional RL bridge (voip-3d/rl_training/rl_bridge.gd). Null during normal play.
var rl_bridge: Node = null
var pending_power_shots: Dictionary = {}
var ball_action_serial := 0
var first_touch_cooldowns: Dictionary = {}
var ball_trap_player := ""
var ball_trap_time := 0.0
var remote_ball_speed := 0.0
var match_audio: Node
var last_ball_sound_at := 0
var local_q_held := false
var local_q_used_for_through := false
var pass_origin_name := ""
var pass_receiver_name := ""
var pass_selection_until := 0
var local_g_held := false
var waiting_label: Label
var scoreboard_home_score: Label
var scoreboard_away_score: Label
var scoreboard_clock: Label
var action_label: Label
var match_end_label: Label
var power_bar: ProgressBar
var aim_indicator: MeshInstance3D
var aim_indicator_mesh: ImmediateMesh
var aim_indicator_material: StandardMaterial3D

func _ready():
	match_rng.randomize()
	match_clock = float(MatchManager.match_duration_minutes * 60)
	MatchManager.match_state_changed.connect(_on_match_state_changed)
	MatchManager.role_selection_rejected.connect(_on_role_selection_rejected)
	match_environment.visible = true
	ground.visible = false
	goal_nets[MatchManager.TEAM_BLUE] = _fit_goal(MatchManager.TEAM_BLUE)
	goal_nets[MatchManager.TEAM_RED] = _fit_goal(MatchManager.TEAM_RED)
	_build_boundary_walls()
	_build_ball()
	match_audio = MATCH_AUDIO_SCRIPT.new()
	add_child(match_audio)
	_build_hud()
	_build_aim_indicator()
	_on_match_state_changed(MatchManager.match_ready)

func _fit_goal(team: int) -> Array[Node3D]:
	var goal_name := "BlueGoal" if team == MatchManager.TEAM_BLUE else "RedGoal"
	var goal := match_environment.get_node_or_null(goal_name)

	if goal == null:
		push_error("Match scene is missing %s." % goal_name)
		return []
	var frame := goal.find_child("Rectangle001_post_0", true, false) as MeshInstance3D
	if frame == null:
		push_error("%s is missing its frame mesh." % goal_name)
		return []
	var root_inverse: Transform3D = goal.global_transform.affine_inverse()
	var frame_bounds := _get_transformed_aabb(frame.get_aabb(), root_inverse * frame.global_transform)
	if frame_bounds.size.x <= 0.0 or frame_bounds.size.y <= 0.0:
		push_error("%s has invalid goal frame bounds." % goal_name)
		return []
	var outward_sign := 1.0 if team == MatchManager.TEAM_BLUE else -1.0
	var goal_z := FIELD_HALF_LENGTH * outward_sign
	var scale_x: float = GOAL_HALF_WIDTH * 2.0 / frame_bounds.size.x
	var scale_y: float = GOAL_HEIGHT / frame_bounds.size.y
	goal.rotation.y = PI if outward_sign > 0.0 else 0.0
	goal.scale = Vector3(scale_x, scale_y, scale_x)
	goal.position = Vector3(0.0, 0.0, goal_z)
	goal.force_update_transform()
	frame.force_update_transform()
	var scaled_frame_bounds := _get_transformed_aabb(frame.get_aabb(), frame.global_transform)
	goal.global_position += Vector3(
		0.0,
		-scaled_frame_bounds.position.y,
		goal_z - scaled_frame_bounds.get_center().z
	)
	goal.force_update_transform()
	frame.force_update_transform()
	var net_parts: Array[Node3D] = []
	for mesh in goal.find_children("*", "MeshInstance3D", true, false):
		if mesh.name.to_lower().contains("rope"):
			net_parts.append(mesh as Node3D)
	if net_parts.is_empty():
		push_error("%s contains no net mesh parts." % goal_name)
	return net_parts

func _get_transformed_aabb(bounds: AABB, transform: Transform3D) -> AABB:
	var min_point := Vector3(INF, INF, INF)
	var max_point := Vector3(-INF, -INF, -INF)
	for x in [0, 1]:
		for y in [0, 1]:
			for z in [0, 1]:
				var corner := bounds.position + bounds.size * Vector3(x, y, z)
				var point := transform * corner
				min_point = min_point.min(point)
				max_point = max_point.max(point)
	return AABB(min_point, max_point - min_point)

func _build_pitch():
	ground.position = Vector3(0, -0.5, 0)
	ground.size = Vector3(FIELD_HALF_WIDTH * 2.0, 1.0, FIELD_HALF_LENGTH * 2.0)
	var turf = StandardMaterial3D.new()
	turf.albedo_color = Color(0.08, 0.22, 0.13)
	turf.roughness = 1.0
	ground.material = turf

	var line_material = StandardMaterial3D.new()
	line_material.albedo_color = Color(0.91, 0.91, 0.84)
	line_material.roughness = 0.9
	_add_line("TouchlineLeft", Vector3(-FIELD_HALF_WIDTH, 0.012, 0), Vector3(0.12, 0.025, FIELD_HALF_LENGTH * 2.0), line_material)
	_add_line("TouchlineRight", Vector3(FIELD_HALF_WIDTH, 0.012, 0), Vector3(0.12, 0.025, FIELD_HALF_LENGTH * 2.0), line_material)
	_add_line("EndlineNear", Vector3(0, 0.012, -FIELD_HALF_LENGTH), Vector3(FIELD_HALF_WIDTH * 2.0, 0.025, 0.12), line_material)
	_add_line("EndlineFar", Vector3(0, 0.012, FIELD_HALF_LENGTH), Vector3(FIELD_HALF_WIDTH * 2.0, 0.025, 0.12), line_material)
	_add_line("HalfwayLine", Vector3(0, 0.012, 0), Vector3(FIELD_HALF_WIDTH * 2.0, 0.025, 0.12), line_material)
	_add_circle("CenterCircle", Vector3(0, 0.025, 0), 9.15, 64, line_material)
	_add_spot("CenterSpot", Vector3(0, 0.025, 0), 0.12, line_material)
	for sign in [-1.0, 1.0]:
		var goal_z = sign * (FIELD_HALF_LENGTH - PENALTY_AREA_DEPTH)
		var penalty_box_center_z = sign * (FIELD_HALF_LENGTH - PENALTY_AREA_DEPTH * 0.5)
		var six_yard_top_z = sign * (FIELD_HALF_LENGTH - SIX_YARD_DEPTH)
		var six_yard_center_z = sign * (FIELD_HALF_LENGTH - SIX_YARD_DEPTH * 0.5)
		var penalty_spot_z = sign * (FIELD_HALF_LENGTH - PENALTY_SPOT_DISTANCE)
		_add_line("PenaltyBoxTop%s" % sign, Vector3(0, 0.012, goal_z), Vector3(PENALTY_AREA_HALF_WIDTH * 2.0, 0.025, 0.12), line_material)
		_add_line("PenaltyBoxLeft%s" % sign, Vector3(-PENALTY_AREA_HALF_WIDTH, 0.012, penalty_box_center_z), Vector3(0.12, 0.025, PENALTY_AREA_DEPTH), line_material)
		_add_line("PenaltyBoxRight%s" % sign, Vector3(PENALTY_AREA_HALF_WIDTH, 0.012, penalty_box_center_z), Vector3(0.12, 0.025, PENALTY_AREA_DEPTH), line_material)
		_add_line("SixYardTop%s" % sign, Vector3(0, 0.012, six_yard_top_z), Vector3(18.32, 0.025, 0.12), line_material)
		_add_line("SixYardLeft%s" % sign, Vector3(-9.16, 0.012, six_yard_center_z), Vector3(0.12, 0.025, SIX_YARD_DEPTH), line_material)
		_add_line("SixYardRight%s" % sign, Vector3(9.16, 0.012, six_yard_center_z), Vector3(0.12, 0.025, SIX_YARD_DEPTH), line_material)
		_add_spot("PenaltySpot%s" % sign, Vector3(0, 0.025, penalty_spot_z), 0.12, line_material)
		var arc_start := asin((PENALTY_AREA_DEPTH - PENALTY_SPOT_DISTANCE) / PENALTY_ARC_RADIUS)
		_add_arc("PenaltyArc%s" % sign, Vector3(0, 0.025, penalty_spot_z), PENALTY_ARC_RADIUS, arc_start, PI - arc_start, 40, -sign, line_material)
	for side in [-1.0, 1.0]:
		for end_sign in [-1.0, 1.0]:
			_add_corner_arc(
				"CornerArc%s_%s" % [side, end_sign],
				Vector3(side * FIELD_HALF_WIDTH, 0.025, end_sign * FIELD_HALF_LENGTH),
				CORNER_ARC_RADIUS,
				side,
				end_sign,
				16,
				line_material
			)

func _add_line(node_name: String, position: Vector3, size: Vector3, material: Material):
	var instance = MeshInstance3D.new()
	instance.name = node_name
	var box = BoxMesh.new()
	box.size = size
	instance.mesh = box
	instance.material_override = material
	instance.position = position
	add_child(instance)

func _add_circle(node_name: String, position: Vector3, radius: float, point_count: int, material: Material):
	var points := PackedVector3Array()
	for index in range(point_count + 1):
		var angle = TAU * float(index) / point_count
		points.append(Vector3(cos(angle) * radius, 0.0, sin(angle) * radius))
	var mesh = ImmediateMesh.new()
	mesh.surface_begin(Mesh.PRIMITIVE_LINE_STRIP, material)
	for point in points:
		mesh.surface_add_vertex(point)
	mesh.surface_end()
	var instance = MeshInstance3D.new()
	instance.name = node_name
	instance.mesh = mesh
	instance.position = position
	add_child(instance)

func _add_spot(node_name: String, position: Vector3, radius: float, material: Material):
	var instance := MeshInstance3D.new()
	instance.name = node_name
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = 0.025
	mesh.radial_segments = 16
	instance.mesh = mesh
	instance.material_override = material
	instance.position = position
	add_child(instance)

func _add_arc(node_name: String, position: Vector3, radius: float, start_angle: float, end_angle: float, point_count: int, forward_sign: float, material: Material):
	var mesh := ImmediateMesh.new()
	mesh.surface_begin(Mesh.PRIMITIVE_LINE_STRIP, material)
	for index in range(point_count + 1):
		var angle := lerpf(start_angle, end_angle, float(index) / point_count)
		mesh.surface_add_vertex(Vector3(cos(angle) * radius, 0.0, sin(angle) * radius * forward_sign))
	mesh.surface_end()
	var instance := MeshInstance3D.new()
	instance.name = node_name
	instance.mesh = mesh
	instance.position = position
	add_child(instance)

func _add_corner_arc(node_name: String, corner: Vector3, radius: float, side: float, end_sign: float, point_count: int, material: Material):
	var mesh := ImmediateMesh.new()
	mesh.surface_begin(Mesh.PRIMITIVE_LINE_STRIP, material)
	for index in range(point_count + 1):
		var angle: float = PI * 0.5 * float(index) / point_count
		mesh.surface_add_vertex(Vector3(-side * cos(angle) * radius, 0.0, -end_sign * sin(angle) * radius))
	mesh.surface_end()
	var instance := MeshInstance3D.new()
	instance.name = node_name
	instance.mesh = mesh
	instance.position = corner
	add_child(instance)

func _build_goals():
	_add_goal(MatchManager.TEAM_RED, RED_GOAL_LINE_Z, -PI / 2.0)
	_add_goal(MatchManager.TEAM_BLUE, BLUE_GOAL_LINE_Z, PI / 2.0)

func _add_goal(defending_team: int, goal_z: float, rotation_y: float):
	var goal = GOAL_SCENE.instantiate() as Node3D
	goal.name = "BlueGoal" if defending_team == MatchManager.TEAM_BLUE else "RedGoal"
	goal.position = Vector3(0, 0, goal_z)
	goal.rotation.y = rotation_y
	goal.scale = Vector3(3.66, 1.22, 1.7)
	for imported_camera in goal.find_children("*", "Camera3D", true, false):
		imported_camera.queue_free()
	for imported_light in goal.find_children("*", "Light3D", true, false):
		imported_light.queue_free()
	add_child(goal)
	var bounds = _get_visual_bounds(goal)
	if bounds.size.x <= 0.0 or bounds.size.y <= 0.0 or bounds.size.z <= 0.0:
		push_error("The goal model has invalid visual bounds.")
		return
	goal.scale = Vector3(
		2.0 / bounds.size.x,
		GOAL_HEIGHT / bounds.size.y,
		(GOAL_HALF_WIDTH * 2.0) / bounds.size.z
	)
	goal.position.y = -bounds.position.y * goal.scale.y
	goal.position.z = goal_z + signf(goal_z) * bounds.end.x * goal.scale.x
	var net := goal.find_child("Plane", true, false) as Node3D
	if net == null:
		push_error("The goal model is missing its net mesh node.")
	else:
		goal_nets[defending_team] = net
	_add_goal_frame(defending_team, goal_z)

func _get_visual_bounds(root: Node3D) -> AABB:
	var found := false
	var combined := AABB()
	var root_inverse = root.global_transform.affine_inverse()
	for child in root.find_children("*", "VisualInstance3D", true, false):
		var visual = child as VisualInstance3D
		var relative_transform = root_inverse * visual.global_transform
		var bounds = visual.get_aabb() * relative_transform
		if found:
			combined = combined.merge(bounds)
		else:
			combined = bounds
			found = true
	return combined

func _add_goal_frame(defending_team: int, goal_z: float):
	var color = TEAM_BLUE_COLOR if defending_team == MatchManager.TEAM_BLUE else TEAM_RED_COLOR
	var frame_material = StandardMaterial3D.new()
	frame_material.albedo_color = Color(0.9, 0.92, 0.87)
	frame_material.metallic = 0.28
	frame_material.roughness = 0.36
	var field_sign = 1.0 if goal_z < 0 else -1.0
	var outward_sign = signf(goal_z)
	_add_goal_bar("GoalPostL%s" % defending_team, Vector3(-GOAL_HALF_WIDTH, GOAL_HEIGHT * 0.5, goal_z), Vector3(0.16, GOAL_HEIGHT, 0.16), frame_material, true, false)
	_add_goal_bar("GoalPostR%s" % defending_team, Vector3(GOAL_HALF_WIDTH, GOAL_HEIGHT * 0.5, goal_z), Vector3(0.16, GOAL_HEIGHT, 0.16), frame_material, true, false)
	_add_goal_bar("GoalCrossbar%s" % defending_team, Vector3(0, GOAL_HEIGHT, goal_z), Vector3(GOAL_HALF_WIDTH * 2.0, 0.16, 0.16), frame_material, true, false)
	_add_goal_bar("GoalBackStop%s" % defending_team, Vector3(0, GOAL_HEIGHT * 0.5, goal_z + outward_sign * 5.0), Vector3(GOAL_HALF_WIDTH * 2.0 + 1.0, GOAL_HEIGHT + 0.4, 0.2), _invisible_material())
	for side in [-1.0, 1.0]:
		_add_goal_bar("NetSide%s_%s" % [defending_team, side], Vector3(side * GOAL_HALF_WIDTH, GOAL_HEIGHT * 0.5, goal_z + outward_sign * 2.5), Vector3(0.08, GOAL_HEIGHT, 5.0), _invisible_material())
	_add_goal_bar("NetRoof%s" % defending_team, Vector3(0, GOAL_HEIGHT, goal_z + outward_sign * 2.5), Vector3(GOAL_HALF_WIDTH * 2.0, 0.08, 5.0), _invisible_material())
	var area_material = StandardMaterial3D.new()
	area_material.albedo_color = color
	area_material.emission_enabled = true
	area_material.emission = color * 0.35
	area_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	#_add_goal_bar("GoalTeamMarker%s" % defending_team, Vector3(0, 0.035, goal_z + field_sign * 5.2), Vector3(7.0, 0.03, 0.12), area_material, false)

func _invisible_material() -> StandardMaterial3D:
	var material = StandardMaterial3D.new()
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = Color(0.0, 0.0, 0.0, 0.0)
	return material

func _add_goal_bar(node_name: String, position: Vector3, size: Vector3, material: Material, with_collision := true, show_visual := true):
	var mesh_instance = MeshInstance3D.new()
	mesh_instance.name = node_name
	var mesh = BoxMesh.new()
	mesh.size = size
	mesh_instance.mesh = mesh
	mesh_instance.material_override = material
	mesh_instance.position = position
	mesh_instance.visible = show_visual
	add_child(mesh_instance)
	if not with_collision:
		return
	var body = StaticBody3D.new()
	body.name = "%sCollision" % node_name
	body.position = position
	var shape = CollisionShape3D.new()
	var box = BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	add_child(body)

func _build_boundary_walls():
	_add_wall(Vector3(-FIELD_HALF_WIDTH - 0.15, BOUNDARY_WALL_HEIGHT * 0.5, 0), Vector3(0.3, BOUNDARY_WALL_HEIGHT, FIELD_HALF_LENGTH * 2.0))
	_add_wall(Vector3(FIELD_HALF_WIDTH + 0.15, BOUNDARY_WALL_HEIGHT * 0.5, 0), Vector3(0.3, BOUNDARY_WALL_HEIGHT, FIELD_HALF_LENGTH * 2.0))

func _add_wall(position: Vector3, size: Vector3):
	var body = StaticBody3D.new()
	body.position = position
	body.collision_layer = 1
	var physics_material := PhysicsMaterial.new()
	physics_material.friction = 0.2
	physics_material.bounce = 0.85
	body.physics_material_override = physics_material
	var shape = CollisionShape3D.new()
	var box = BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	add_child(body)

func _build_ball():
	ball = MATCH_BALL_SCRIPT.new()
	ball.name = "MatchBall"
	ball.mass = 0.43
	ball.gravity_scale = 1.0
	ball.linear_damp = 0.04
	ball.angular_damp = 0.14
	ball.continuous_cd = true
	ball.contact_monitor = true
	ball.max_contacts_reported = 8
	ball.collision_layer = BALL_LAYER
	ball.collision_mask = 1 | 2
	ball.can_sleep = false
	var physics_material = PhysicsMaterial.new()
	physics_material.friction = 0.18
	physics_material.bounce = 0.7
	ball.physics_material_override = physics_material
	var collision = CollisionShape3D.new()
	var sphere = SphereShape3D.new()
	sphere.radius = BALL_RADIUS
	collision.shape = sphere
	ball.add_child(collision)
	var visual = BALL_SCENE.instantiate() as Node3D
	visual.name = "BallVisual"
	ball.add_child(visual)
	ball.position = BALL_START
	ball.freeze = true
	ball.body_entered.connect(_on_ball_body_entered)
	ball.fast_pitch_bounce.connect(_on_fast_pitch_bounce)
	add_child(ball)
	var visual_bounds := _get_visual_bounds(visual)
	var visual_diameter := maxf(visual_bounds.size.x, maxf(visual_bounds.size.y, visual_bounds.size.z))
	if visual_diameter <= 0.0:
		push_error("Match ball model has invalid visual bounds.")
		ball.queue_free()
		ball = null
		return
	visual.scale = Vector3.ONE * (BALL_RADIUS * 2.0 / visual_diameter)

func _build_hud():
	if DisplayServer.get_name() == "headless":
		return
	var hud = CanvasLayer.new()
	hud.name = "MatchHUD"
	add_child(hud)
	var scoreboard_panel := PanelContainer.new()
	scoreboard_panel.name = "TVScoreboard"
	scoreboard_panel.anchor_left = 0.0
	scoreboard_panel.anchor_right = 0.0
	scoreboard_panel.offset_left = 24.0
	scoreboard_panel.offset_top = 22.0
	scoreboard_panel.offset_right = 540.0
	scoreboard_panel.offset_bottom = 88.0
	var scoreboard_style := StyleBoxFlat.new()
	scoreboard_style.bg_color = Color(0.035, 0.055, 0.085, 0.94)
	scoreboard_style.border_width_left = 5
	scoreboard_style.border_color = Color(0.93, 0.16, 0.2, 1.0)
	scoreboard_style.set_corner_radius_all(8)
	scoreboard_style.content_margin_left = 16.0
	scoreboard_style.content_margin_right = 16.0
	scoreboard_style.content_margin_top = 8.0
	scoreboard_style.content_margin_bottom = 8.0
	scoreboard_panel.add_theme_stylebox_override("panel", scoreboard_style)
	hud.add_child(scoreboard_panel)

	var scoreboard_row := HBoxContainer.new()
	scoreboard_row.add_theme_constant_override("separation", 12)
	scoreboard_panel.add_child(scoreboard_row)
	scoreboard_row.add_child(_make_score_label("HUMAN", 17, Color(1.0, 0.38, 0.38)))
	scoreboard_home_score = _make_score_label("0", 30, Color.WHITE)
	scoreboard_row.add_child(scoreboard_home_score)
	scoreboard_row.add_child(_make_score_label("-", 24, Color(0.72, 0.78, 0.86)))
	scoreboard_away_score = _make_score_label("0", 30, Color.WHITE)
	scoreboard_row.add_child(scoreboard_away_score)
	scoreboard_row.add_child(_make_score_label("ROBOT", 17, Color(0.35, 0.68, 1.0)))
	var clock_separator := _make_score_label("|", 22, Color(0.47, 0.54, 0.64))
	scoreboard_row.add_child(clock_separator)
	scoreboard_clock = _make_score_label("05:00", 23, Color(1.0, 0.82, 0.38))
	scoreboard_row.add_child(scoreboard_clock)

	var outv_panel := PanelContainer.new()
	outv_panel.name = "OUTVBadge"
	outv_panel.anchor_left = 1.0
	outv_panel.anchor_right = 1.0
	outv_panel.offset_left = -156.0
	outv_panel.offset_top = 22.0
	outv_panel.offset_right = -24.0
	outv_panel.offset_bottom = 78.0
	var outv_style := StyleBoxFlat.new()
	outv_style.bg_color = Color(0.035, 0.055, 0.085, 0.94)
	outv_style.border_width_bottom = 3
	outv_style.border_color = Color(0.2, 0.78, 0.6, 1.0)
	outv_style.set_corner_radius_all(8)
	outv_style.content_margin_left = 12.0
	outv_style.content_margin_right = 12.0
	outv_panel.add_theme_stylebox_override("panel", outv_style)
	hud.add_child(outv_panel)
	var outv_label := _make_score_label("OUTV", 27, Color.WHITE)
	outv_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	outv_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	outv_panel.add_child(outv_label)
	waiting_label = Label.new()
	waiting_label.anchor_left = 0.5
	waiting_label.anchor_top = 0.5
	waiting_label.anchor_right = 0.5
	waiting_label.anchor_bottom = 0.5
	waiting_label.offset_left = -280
	waiting_label.offset_top = -55
	waiting_label.offset_right = 280
	waiting_label.offset_bottom = 55
	waiting_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	waiting_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	waiting_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	waiting_label.add_theme_font_size_override("font_size", 28)
	hud.add_child(waiting_label)
	action_label = Label.new()
	action_label.anchor_left = 0.5
	action_label.anchor_top = 1.0
	action_label.anchor_right = 0.5
	action_label.anchor_bottom = 1.0
	action_label.offset_left = -370
	action_label.offset_top = -48
	action_label.offset_right = 370
	action_label.offset_bottom = -18
	action_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	action_label.add_theme_font_size_override("font_size", 16)
	hud.add_child(action_label)
	power_bar = ProgressBar.new()
	power_bar.anchor_left = 0.5
	power_bar.anchor_top = 1.0
	power_bar.anchor_right = 0.5
	power_bar.anchor_bottom = 1.0
	power_bar.offset_left = -145
	power_bar.offset_top = -88
	power_bar.offset_right = 145
	power_bar.offset_bottom = -68
	power_bar.max_value = 1.5
	power_bar.show_percentage = false
	power_bar.visible = false
	hud.add_child(power_bar)
	match_end_label = Label.new()
	match_end_label.anchor_left = 0.5
	match_end_label.anchor_top = 0.3
	match_end_label.anchor_right = 0.5
	match_end_label.anchor_bottom = 0.3
	match_end_label.offset_left = -300
	match_end_label.offset_right = 300
	match_end_label.offset_bottom = 80
	match_end_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	match_end_label.add_theme_font_size_override("font_size", 48)
	match_end_label.visible = false
	hud.add_child(match_end_label)
	hud.add_child(MatchManager.make_plaza_button())
	_update_scoreboard()

func _make_score_label(label_text: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = label_text
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	return label


func request_ball_action(direction: Vector3, power: float, curve: float, action: String, actor_name: String = ""):
	if not game_started:
		return
	var local_id = multiplayer.get_unique_id()
	if actor_name.is_empty():
		var selected := get_local_selected_player()
		if selected == null:
			return
		actor_name = selected.name
	if multiplayer.is_server():
		_handle_ball_action(local_id, actor_name, direction, power, curve, action)
	else:
		request_action.rpc_id(1, actor_name, direction, power, curve, action)

func can_local_shoot() -> bool:
	if not game_started or ball == null:
		return false
	var player := get_local_selected_player()
	if player == null or player.role != MatchManager.ROLE_PLAYER or player.global_position.distance_to(ball.global_position) > 2.7:
		return false
	return _player_has_action_control(player)

func get_local_selected_player() -> CharacterBody3D:
	if is_instance_valid(local_selected_entity):
		return local_selected_entity
	return null

func select_nearest_local_player() -> void:
	var team := MatchManager.local_team()
	if team < 0 or ball == null:
		return
	var nearest: CharacterBody3D
	var nearest_distance := INF
	var current := get_local_selected_player()
	for child in players.get_children():
		var candidate := child as CharacterBody3D
		if candidate == null or candidate == current or candidate.team != team \
				or candidate.role != MatchManager.ROLE_PLAYER or candidate.controller_peer_id != multiplayer.get_unique_id():
			continue
		var distance := candidate.global_position.distance_squared_to(ball.global_position)
		if distance < nearest_distance:
			nearest = candidate
			nearest_distance = distance
	if nearest:
		_set_local_selection(nearest)

func select_pass_receiver_or_nearest() -> void:
	if ball_owner_name.is_empty() and Time.get_ticks_msec() < pass_selection_until:
		var receiver := get_player_node(pass_receiver_name) as CharacterBody3D
		if receiver != null and receiver != get_local_selected_player() \
				and receiver.team == MatchManager.local_team() \
				and receiver.controller_peer_id == multiplayer.get_unique_id():
			_set_local_selection(receiver)
			return
	select_nearest_local_player()

func select_local_keeper() -> void:
	var team := MatchManager.local_team()
	for child in players.get_children():
		var candidate := child as CharacterBody3D
		if candidate and candidate.team == team and candidate.role == MatchManager.ROLE_GOALKEEPER:
			_set_local_selection(candidate)
			return

func _set_local_selection(player: CharacterBody3D, notify_server := true) -> void:
	if player.controller_peer_id != multiplayer.get_unique_id() or player.team != MatchManager.local_team():
		return
	if local_selected_entity == player:
		return
	cross_run_assignments.erase(player.name)
	if is_instance_valid(local_selected_entity):
		local_selected_entity._set_local_selected(false)
	local_selected_entity = player
	local_selected_entity._set_local_selected(true)
	if multiplayer.is_server():
		var peer_id := multiplayer.get_unique_id()
		selected_entity_by_peer[peer_id] = player.name
		controller_input_by_peer.erase(peer_id)
	elif notify_server:
		request_entity_selection.rpc_id(1, player.name, local_possession_selection_revision)

func _has_human_controller(player: CharacterBody3D) -> bool:
	var peer_id: int = player.controller_peer_id
	return MatchManager.team_for_peer(peer_id) == player.team \
			and (peer_id == multiplayer.get_unique_id() or multiplayer.get_peers().has(peer_id))

func _select_possession_holder(player: CharacterBody3D, ball_touch := false) -> void:
	if not _has_human_controller(player):
		return
	var peer_id: int = player.controller_peer_id
	var revision := int(possession_selection_revision_by_peer.get(peer_id, 0)) + 1
	possession_selection_revision_by_peer[peer_id] = revision
	if selected_entity_by_peer.get(peer_id, "") != player.name:
		selected_entity_by_peer[peer_id] = player.name
		controller_input_by_peer.erase(peer_id)
		cross_run_assignments.erase(player.name)
	if peer_id == multiplayer.get_unique_id():
		local_possession_selection_revision = revision
		_set_local_selection(player)
	else:
		select_possession_holder.rpc_id(peer_id, String(player.name), revision, ball_touch)

@rpc("authority", "call_remote", "reliable")
func select_possession_holder(player_name: String, revision: int, ball_touch: bool) -> void:
	var player := get_player_node(player_name) as CharacterBody3D
	if player == null or player.controller_peer_id != multiplayer.get_unique_id() or player.team != MatchManager.local_team():
		push_error("Cannot select possession holder: %s" % player_name)
		return
	local_possession_selection_revision = revision
	if ball_touch:
		ball_owner_name = ""
		last_ball_actor_name = player_name
	_set_local_selection(player, false)

@rpc("any_peer", "call_remote", "reliable")
func request_entity_selection(entity_name: String, revision := 0) -> void:
	if not multiplayer.is_server():
		return
	var peer_id := multiplayer.get_remote_sender_id()
	if revision != int(possession_selection_revision_by_peer.get(peer_id, 0)):
		return
	var entity := get_player_node(entity_name) as CharacterBody3D
	if entity == null or entity.controller_peer_id != peer_id or entity.team != MatchManager.team_for_peer(peer_id):
		return
	selected_entity_by_peer[peer_id] = entity_name
	cross_run_assignments.erase(entity_name)
	controller_input_by_peer.erase(peer_id)

func submit_controller_input(player: CharacterBody3D, move: Vector2, yaw: float, sprint: bool, jump: bool, contain := false) -> void:
	if not is_instance_valid(player) or player.controller_peer_id != multiplayer.get_unique_id() or player.team != MatchManager.local_team():
		return
	var state := {"move": move.limit_length(1.0), "yaw": yaw, "sprint": sprint, "jump": jump, "contain": contain}
	if multiplayer.is_server():
		selected_entity_by_peer[multiplayer.get_unique_id()] = player.name
		controller_input_by_peer[multiplayer.get_unique_id()] = state
	else:
		submit_controller_input_rpc.rpc_id(1, player.name, state)

@rpc("any_peer", "call_remote", "unreliable_ordered")
func submit_controller_input_rpc(entity_name: String, state: Dictionary) -> void:
	if not multiplayer.is_server():
		return
	var peer_id := multiplayer.get_remote_sender_id()
	var entity := get_player_node(entity_name) as CharacterBody3D
	if entity == null or entity.controller_peer_id != peer_id or entity.team != MatchManager.team_for_peer(peer_id) or selected_entity_by_peer.get(peer_id, "") != entity_name:
		return
	var move: Vector2 = state.get("move", Vector2.ZERO)
	controller_input_by_peer[peer_id] = {
		"move": move.limit_length(1.0),
		"yaw": float(state.get("yaw", entity.rotation.y)),
		"sprint": bool(state.get("sprint", false)),
		"jump": bool(state.get("jump", false)),
		"contain": bool(state.get("contain", false))
	}

func server_input_for(player: CharacterBody3D) -> Dictionary:
	if not multiplayer.is_server():
		return {}
	var peer_id: int = player.controller_peer_id
	if set_piece_active and player.name == set_piece_taker_name:
		return {"world_move": Vector3.ZERO, "yaw": player.rotation.y}
	if set_piece_active and (set_piece_wall.has(player.name) or set_piece_formation.has(player.name)):
		return {"world_move": Vector3.ZERO, "yaw": player.rotation.y}
	if rl_bridge != null and rl_bridge.controls(player):
		return {}
	if selected_entity_by_peer.get(peer_id, "") != player.name:
		return {}
	return controller_input_by_peer.get(peer_id, {"move": Vector2.ZERO, "yaw": player.rotation.y})

func can_local_clear(player: CharacterBody3D) -> bool:
	return is_instance_valid(player) and player.global_position.distance_to(ball.global_position) <= 2.7 and can_player_clear(player)

func can_player_clear(player: CharacterBody3D) -> bool:
	for candidate in players.get_children():
		var opponent := candidate as CharacterBody3D
		if opponent == null or opponent.role != MatchManager.ROLE_PLAYER or opponent.team == player.team:
			continue
		if opponent.global_position.distance_to(player.global_position) <= 1.75:
			return true
	return false

func _team_has_ball_control(team: int) -> bool:
	var owner := get_player_node(ball_owner_name) as CharacterBody3D
	if owner != null:
		return owner.team == team
	var nearest := _nearest_player_to_ball()
	return nearest != null and nearest.team == team and nearest.global_position.distance_to(ball.global_position) <= 2.7

func _player_has_action_control(player: CharacterBody3D) -> bool:
	if not ball_owner_name.is_empty():
		return ball_owner_name == player.name
	if _team_has_ball_control(player.team):
		return true
	return _player_last_touched_free_ball(player)

func _player_last_touched_free_ball(player: CharacterBody3D) -> bool:
	return ball_owner_name.is_empty() and last_ball_actor_name == player.name \
			and player.global_position.distance_to(ball.global_position) <= BALL_CONTROL_DISTANCE

func update_player_dribble(player: CharacterBody3D, _movement: Vector3, _delta: float) -> void:
	if not multiplayer.is_server() or ball == null or ball.freeze or set_piece_active:
		return
	if player.role != MatchManager.ROLE_PLAYER or (not _is_player_selected(player) and not player.is_ai):
		return
	if player.name == last_ball_actor_name and Time.get_ticks_msec() < last_kick_control_until:
		return
	if ball_owner_name.is_empty():
		if ball.global_position.y > player.global_position.y + 1.0 or ball.linear_velocity.length() > 14.0 \
			or player.global_position.distance_to(ball.global_position) > BALL_CONTROL_DISTANCE \
			or _nearest_player_to_ball() != player:
			return
		if _handle_offside_involvement(player):
			return
		ball_owner_name = player.name
		ball_trap_time = 0.0
		last_ball_actor_name = player.name
		_select_possession_holder(player, true)
	elif ball_owner_name != player.name:
		return
	if player.global_position.distance_to(ball.global_position) > 2.7 or ball.global_position.y > player.global_position.y + 1.2:
		ball_owner_name = ""
		return
	var forward := -player.global_transform.basis.z
	forward.y = 0.0
	# Lead the ball ahead of the foot in proportion to running speed, so it is pushed forward instead of glued to the boot.
	var horizontal_speed := Vector2(player.velocity.x, player.velocity.z).length()
	var lead := BALL_CONTROL_OFFSET + clampf(horizontal_speed * DRIBBLE_LEAD_PER_SPEED, 0.0, DRIBBLE_LEAD_MAX)
	var target := player.global_position + forward.normalized() * lead
	var correction := target - ball.global_position
	correction.y = 0.0
	var horizontal := (correction * BALL_CONTROL_STIFFNESS + Vector3(player.velocity.x, 0.0, player.velocity.z)).limit_length(18.0)
	ball.linear_velocity.x = horizontal.x
	ball.linear_velocity.z = horizontal.z
	ball.sleeping = false

func _nearest_player_to_ball(team := -1) -> CharacterBody3D:
	if ball == null:
		return null
	var nearest: CharacterBody3D
	var nearest_distance := INF
	for child in players.get_children():
		var candidate := child as CharacterBody3D
		if candidate == null:
			continue
		if team >= 0 and candidate.team != team:
			continue
		var distance := candidate.global_position.distance_squared_to(ball.global_position)
		if distance < nearest_distance:
			nearest = candidate
			nearest_distance = distance
	return nearest

func _is_player_selected(player: CharacterBody3D) -> bool:
	return selected_entity_by_peer.get(player.controller_peer_id, "") == player.name

func ai_input_for(player: CharacterBody3D, delta: float) -> Dictionary:
	if rl_bridge != null and rl_bridge.controls(player):
		return rl_bridge.input_for(player)
	var state := _script_input_for(player, delta)
	if rl_bridge != null:
		rl_bridge.record_script_move(player, state)
	return state

func _script_input_for(player: CharacterBody3D, _delta: float) -> Dictionary:
	if ball == null:
		return {}
	if kickoff_team >= 0 and ball.freeze and not set_piece_active:
		return {"world_move": Vector3.ZERO, "yaw": player.rotation.y, "sprint": false}
	var target := player.global_position
	var attack_sign := _attack_sign(player.team)
	var role_ai = _role_ai_for(player)
	if player.role == MatchManager.ROLE_GOALKEEPER:
		target = role_ai.keeper_target(player, attack_sign)
	elif set_piece_active and set_piece_kind == "throw_in" and player.name != set_piece_taker_name:
		target = _throw_in_target(player, attack_sign)
	elif _is_aerial_ball_chaser(player):
		# Run under a high ball so the header logic can fire on contact.
		target = Vector3(ball.global_position.x, 0.0, ball.global_position.z)
	else:
		var cross_target: Dictionary = cross_run_assignments.get(player.name, {})
		if cross_target.get("kind", "") == "receive" and (pass_receiver_name != player.name or not ball_owner_name.is_empty()):
			cross_run_assignments.erase(player.name)
			cross_target = {}
		if not cross_target.is_empty() and int(cross_target.get("expires", 0)) > Time.get_ticks_msec():
			var landing: Vector3 = _ai_press_target(player, attack_sign) if cross_target.get("kind", "") == "receive" else cross_target.position
			if cross_target.get("kind", "") == "receive" or player.global_position.distance_to(landing) > 1.2:
				target = landing
			else:
				cross_run_assignments.erase(player.name)
		else:
			cross_run_assignments.erase(player.name)
			var teammate_on_ball := _ball_carrier(player.team)
			var state := _ai_tactical_state(player)
			match state:
				AIState.DRIBBLE:
					target = _ai_dribble_target(player, attack_sign)
				AIState.ATTACK_RUN:
					target = role_ai.support_position(player, teammate_on_ball, attack_sign)
					target = _ai_support_target(player, teammate_on_ball, target, attack_sign)
				AIState.PRESS:
					target = _ai_press_target(player, attack_sign)
				AIState.COVER:
					target = role_ai.defensive_position(player, attack_sign)
					target = _ai_marking_target(player, target, attack_sign)
			target.x = clampf(target.x, -FIELD_HALF_WIDTH + 1.0, FIELD_HALF_WIDTH - 1.0)
			target.z = clampf(target.z, -FIELD_HALF_LENGTH + 1.0, FIELD_HALF_LENGTH - 1.0)
	target.y = 0.0
	var direction := target - player.global_position
	direction.y = 0.0
	var target_distance := direction.length()
	var movement := direction.normalized() * minf(target_distance / 2.0, 1.0) if target_distance > 0.1 else Vector3.ZERO
	if player.role == MatchManager.ROLE_PLAYER:
		movement += _teammate_avoidance(player)
		movement = movement.limit_length(1.0)
	var jump: bool = player.role == MatchManager.ROLE_PLAYER and _ai_should_jump_for_ball(player)
	if movement.length_squared() < 0.01:
		return {"world_move": Vector3.ZERO, "yaw": player.rotation.y, "sprint": false, "jump": jump}
	var yaw := atan2(-movement.x, -movement.z)
	return {"world_move": movement, "yaw": yaw, "sprint": target_distance > 6.0, "jump": jump}

func _ai_should_jump_for_ball(player: CharacterBody3D) -> bool:
	if not game_started or set_piece_active or ball.freeze or not ball_owner_name.is_empty() or _is_player_selected(player):
		return false
	var projected := ball.global_position + ball.linear_velocity * 0.25
	projected.y -= 0.5 * float(ProjectSettings.get_setting("physics/3d/default_gravity")) * 0.25 * 0.25
	var horizontal := Vector2(projected.x - player.global_position.x, projected.z - player.global_position.z)
	var height := projected.y - player.global_position.y
	return horizontal.length() < 1.5 and height > 2.0 and height < 3.2 and ball.linear_velocity.y < 1.0

func _ai_tactical_state(player: CharacterBody3D) -> AIState:
	var moving_loose_ball := ball_owner_name.is_empty() and (ball.linear_velocity.length() > 4.0 or ball.global_position.y > 1.0)
	if not ball_owner_name.is_empty() and _team_has_ball_control(player.team):
		return AIState.DRIBBLE if _ball_carrier(player.team) == player else AIState.ATTACK_RUN
	var press_position := ball.global_position
	if moving_loose_ball:
		press_position += Vector3(ball.linear_velocity.x, 0.0, ball.linear_velocity.z) * 0.3
	var carrier := get_player_node(ball_owner_name) as CharacterBody3D
	if _ai_press_candidate(player.team, press_position, carrier) == player:
		return AIState.PRESS
	return AIState.COVER

func _ai_press_candidate(team: int, position: Vector3, carrier: CharacterBody3D) -> CharacterBody3D:
	var nearest: CharacterBody3D
	var nearest_distance := INF
	var goal_side: CharacterBody3D
	var goal_side_distance := INF
	for child in players.get_children():
		var candidate := child as CharacterBody3D
		if candidate == null or candidate.team != team or candidate.role != MatchManager.ROLE_PLAYER:
			continue
		if carrier != null and carrier.team != team and _is_player_selected(candidate):
			continue
		var distance := candidate.global_position.distance_to(position)
		if distance < nearest_distance:
			nearest = candidate
			nearest_distance = distance
		if carrier != null and carrier.team != team \
				and _attack_sign(team) * (candidate.global_position.z - carrier.global_position.z) < 0.0 \
				and distance < goal_side_distance:
			goal_side = candidate
			goal_side_distance = distance
	if goal_side != null and goal_side_distance <= nearest_distance + 4.0:
		return goal_side
	return nearest

func _flat_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()

# Throw-in: the two outfield teammates nearest the ball chase it; everyone else spreads into open lanes.
func _is_throw_in_chaser(player: CharacterBody3D) -> bool:
	var my_distance := _flat_distance(player.global_position, ball.global_position)
	var closer := 0
	for child in players.get_children():
		var mate := child as CharacterBody3D
		if mate == null or mate == player or mate.team != player.team or mate.role != MatchManager.ROLE_PLAYER or mate.name == set_piece_taker_name:
			continue
		if _flat_distance(mate.global_position, ball.global_position) < my_distance:
			closer += 1
	return closer < 2

func _throw_in_target(player: CharacterBody3D, attack_sign: float) -> Vector3:
	var ball_flat := Vector3(ball.global_position.x, 0.0, ball.global_position.z)
	if _is_throw_in_chaser(player):
		return ball_flat
	var slot := 0
	for child in players.get_children():
		var mate := child as CharacterBody3D
		if mate == player:
			break
		if mate != null and mate.team == player.team and mate.role == MatchManager.ROLE_PLAYER and mate.name != set_piece_taker_name:
			slot += 1
	var lane := float(slot % 5) - 2.0
	var depth := 10.0 + float(slot / 5) * 6.0
	return Vector3(
		clampf(ball_flat.x * 0.5 + lane * 8.0, -FIELD_HALF_WIDTH + 1.0, FIELD_HALF_WIDTH - 1.0),
		0.0,
		clampf(ball_flat.z + attack_sign * depth, -FIELD_HALF_LENGTH + 1.0, FIELD_HALF_LENGTH - 1.0)
	)

# Aerial ball: the outfield player nearest its ground position runs under it.
func _is_aerial_ball_chaser(player: CharacterBody3D) -> bool:
	if set_piece_active or ball == null or ball.freeze or not ball_owner_name.is_empty() or ball.global_position.y < 0.9:
		return false
	var ball_flat := Vector3(ball.global_position.x, 0.0, ball.global_position.z)
	return _nearest_field_player(ball_flat, player.team) == player

func _ball_carrier(team: int) -> CharacterBody3D:
	var owner := get_player_node(ball_owner_name) as CharacterBody3D
	if owner != null and owner.team == team:
		return owner
	return _nearest_player_to_ball(team)

func _ai_press_target(player: CharacterBody3D, attack_sign: float) -> Vector3:
	var owner := get_player_node(ball_owner_name) as CharacterBody3D
	if owner != null and owner.team != player.team:
		var predicted: Vector3 = owner.global_position + owner.velocity * 0.2
		var own_goal := Vector3(0.0, 0.0, -attack_sign * FIELD_HALF_LENGTH)
		return predicted + (own_goal - predicted).normalized() * 1.0
	var horizontal_velocity := Vector3(ball.linear_velocity.x, 0.0, ball.linear_velocity.z)
	var distance: float = player.global_position.distance_to(ball.global_position)
	var lookahead := clampf(distance / maxf(player.SPRINT_SPEED + horizontal_velocity.length(), 1.0), 0.0, 1.0)
	return ball.global_position + horizontal_velocity * lookahead

func _ai_marking_target(player: CharacterBody3D, formation_target: Vector3, attack_sign: float) -> Vector3:
	var carrier := get_player_node(ball_owner_name) as CharacterBody3D
	if carrier == null or carrier.team == player.team:
		return formation_target
	var presser := _ai_press_candidate(player.team, ball.global_position, carrier)
	var marked: CharacterBody3D
	var best_distance := 14.0
	for child in players.get_children():
		var opponent := child as CharacterBody3D
		if opponent == null or opponent == carrier or opponent.team == player.team or opponent.role != MatchManager.ROLE_PLAYER:
			continue
		if attack_sign * opponent.global_position.z > 10.0:
			continue
		var distance := formation_target.distance_to(opponent.global_position)
		if distance >= best_distance:
			continue
		var closest_defender: CharacterBody3D
		var closest_distance := INF
		for teammate_child in players.get_children():
			var teammate := teammate_child as CharacterBody3D
			if teammate == null or teammate.team != player.team or teammate.role != MatchManager.ROLE_PLAYER \
					or teammate == presser or _is_player_selected(teammate):
				continue
			var teammate_distance := teammate.global_position.distance_squared_to(opponent.global_position)
			if teammate_distance < closest_distance:
				closest_distance = teammate_distance
				closest_defender = teammate
		if closest_defender == player:
			best_distance = distance
			marked = opponent
	if marked == null:
		return formation_target
	var own_goal := Vector3(0.0, 0.0, -attack_sign * FIELD_HALF_LENGTH)
	return marked.global_position + (own_goal - marked.global_position).normalized() * 2.0

func _ai_support_target(player: CharacterBody3D, carrier: CharacterBody3D, formation_target: Vector3, attack_sign: float) -> Vector3:
	if carrier == null:
		return formation_target
	var opposing_team := MatchManager.TEAM_RED if player.team == MatchManager.TEAM_BLUE else MatchManager.TEAM_BLUE
	var best := formation_target
	var best_score := -INF
	var offside_limit := maxf(0.0, _offside_line_progress(player.team) - 0.75)
	for offset: float in [0.0, -4.0, 4.0]:
		var target := formation_target + Vector3(offset, 0.0, 0.0)
		target.x = clampf(target.x, -FIELD_HALF_WIDTH + 1.0, FIELD_HALF_WIDTH - 1.0)
		if attack_sign * target.z > offside_limit:
			target.z = attack_sign * offside_limit
		var space := _nearest_player_distance(opposing_team, target)
		var lane := _ai_pass_lane_clearance(player, target)
		var carrier_distance := target.distance_to(carrier.global_position)
		var score := minf(space, 12.0) * 0.55 + minf(lane, 6.0) * 0.4 - absf(offset) * 0.15
		score -= maxf(6.0 - carrier_distance, 0.0) * 1.5
		if score > best_score:
			best = target
			best_score = score
	return best

func _teammate_avoidance(player: CharacterBody3D) -> Vector3:
	var avoidance := Vector3.ZERO
	for child in players.get_children():
		var teammate := child as CharacterBody3D
		if teammate == null or teammate == player or teammate.team != player.team:
			continue
		var offset := player.global_position - teammate.global_position
		offset.y = 0.0
		var distance := offset.length()
		if distance >= 2.5:
			continue
		if distance < 0.01:
			offset = Vector3.RIGHT if String(player.name) < String(teammate.name) else Vector3.LEFT
		else:
			offset /= distance
		avoidance += offset * (1.0 - distance / 2.5)
	return avoidance.limit_length(1.0)

func _ai_dribble_target(player: CharacterBody3D, attack_sign: float) -> Vector3:
	var enemy_goal := Vector3(0.0, 0.0, attack_sign * FIELD_HALF_LENGTH)
	var dist_to_goal := player.global_position.distance_to(enemy_goal)
	var is_wide := absf(player.global_position.x) > 15.0
	var other_team := MatchManager.TEAM_RED if player.team == MatchManager.TEAM_BLUE else MatchManager.TEAM_BLUE
	
	var target := enemy_goal
	
	# 1. KANAT OYUNCUSU MANTIĞI (Sıfıra inme veya İçe Kat Etme - Cut Inside)
	if is_wide:
		if dist_to_goal > 20.0:
			# Çizgiye paralel hızla sıfıra in (Byline run)
			target = Vector3(signf(player.global_position.x) * (FIELD_HALF_WIDTH - 3.5), 0.0, attack_sign * (FIELD_HALF_LENGTH - 8.0))
		else:
			# Ceza sahası yan çizgisine geldiyse içe kat et (Cut-back / Plase açısı)
			target = Vector3(signf(player.global_position.x) * 11.0, 0.0, attack_sign * (FIELD_HALF_LENGTH - 11.0))
	# 2. MERKEZ HÜCUM MANTIĞI (Ceza sahasına sızma)
	elif dist_to_goal > 18.0:
		target = Vector3(player.global_position.x * 0.6, 0.0, attack_sign * (FIELD_HALF_LENGTH - 14.0))
	
	# 3. RAKİP EKARTASYONU (Çalım / Boş Koridora Kaçış)
	var nearest_opponent := _nearest_player_to_ball(other_team)
	if nearest_opponent != null and nearest_opponent.global_position.distance_to(player.global_position) < 5.5:
		var toward_opponent := nearest_opponent.global_position - player.global_position
		toward_opponent.y = 0.0
		var left := Vector3(-toward_opponent.z, 0.0, toward_opponent.x).normalized()
		var right := -left
		var left_space := _nearest_player_distance(other_team, player.global_position + left * 4.5)
		var right_space := _nearest_player_distance(other_team, player.global_position + right * 4.5)
		var evade_dir := left if left_space >= right_space else right
		target = player.global_position + (target - player.global_position).normalized() * 4.0 + evade_dir * 3.5
		
	target.x = clampf(target.x, -FIELD_HALF_WIDTH + 2.0, FIELD_HALF_WIDTH - 2.0)
	target.z = clampf(target.z, -FIELD_HALF_LENGTH + 2.0, FIELD_HALF_LENGTH - 2.0)
	return target

func _nearest_player_distance(team: int, position: Vector3) -> float:
	var nearest_distance := INF
	for child in players.get_children():
		var candidate := child as CharacterBody3D
		if candidate == null or candidate.team != team or candidate.role != MatchManager.ROLE_PLAYER:
			continue
		nearest_distance = minf(nearest_distance, candidate.global_position.distance_to(position))
	return nearest_distance

var _defans_ai
var _ortasaha_ai
var _hucum_ai
var _kaleci_ai

func _role_ai_for(player: CharacterBody3D):
	if _defans_ai == null:
		_defans_ai = DEFANS_ROLE_SCRIPT.new(self)
		_ortasaha_ai = ORTASAHA_ROLE_SCRIPT.new(self)
		_hucum_ai = HUCUM_ROLE_SCRIPT.new(self)
		_kaleci_ai = KALECI_ROLE_SCRIPT.new(self)
	if player.role == MatchManager.ROLE_GOALKEEPER:
		return _kaleci_ai
	var slot := maxi(player.field_slot, 0)
	if slot <= 3:
		return _defans_ai
	if slot <= 6:
		return _ortasaha_ai
	return _hucum_ai

func _try_ai_keeper_dive(player: CharacterBody3D, attack_sign: float) -> void:
	if not multiplayer.is_server() or _is_player_selected(player) or not _ball_threatens_own_goal(player):
		return
	if ball.linear_velocity.z * attack_sign >= -1.0:
		return
	var time_to_keeper := (player.global_position.z - ball.global_position.z) / ball.linear_velocity.z
	if time_to_keeper < 0.0 or time_to_keeper > KEEPER_DIVE_LEAD:
		return
	var intercept_x := ball.global_position.x + ball.linear_velocity.x * time_to_keeper
	if absf(intercept_x) > GOAL_HALF_WIDTH + 0.8:
		return
	if int(ai_keeper_dive_cooldowns.get(player.name, 0)) > Time.get_ticks_msec():
		return
	ai_keeper_dive_cooldowns[player.name] = Time.get_ticks_msec() + 1800
	diving_peers[player.name] = Time.get_ticks_msec() + 750
	var plan := _keeper_dive_plan(player)
	broadcast_keeper_dive.rpc(player.name, _dive_local_side(player, plan.side), plan.reach, plan.high)

func try_ai_ball_action(player: CharacterBody3D) -> void:
	if not multiplayer.is_server() or not game_started or ball == null:
		return
	if kickoff_team >= 0 and ball.freeze:
		return
	if rl_bridge != null and rl_bridge.controls(player):
		rl_bridge.try_ball_action(player)
		return
	var other_team := MatchManager.TEAM_RED if player.team == MatchManager.TEAM_BLUE else MatchManager.TEAM_BLUE
	if _is_player_selected(player):
		var selected_input := server_input_for(player)
		if bool(selected_input.get("contain", false)) and not _team_has_ball_control(player.team):
			_try_contain_poke(player, other_team)
		return
	var owner := get_player_node(ball_owner_name)
	if owner != null and owner.team == other_team:
		_try_ai_tackle(player, other_team)
		return
	if player.role == MatchManager.ROLE_PLAYER and ball_owner_name != String(player.name):
		return
	if player.global_position.distance_to(ball.global_position) > 2.25 or not _team_has_ball_control(player.team):
		return
	if _ball_carrier(player.team) != player:
		return
	if ai_ball_action_cooldown_until > Time.get_ticks_msec():
		return
	if int(ai_action_cooldowns.get(player.name, 0)) > Time.get_ticks_msec():
		return

	var attack_sign := _attack_sign(player.team)
	var goal_distance := absf(attack_sign * FIELD_HALF_LENGTH - ball.global_position.z)
	var direction := Vector3.ZERO
	var action := ""
	var receiver_name := ""
	var power := 0.65
	var curve := 0.0

	if player.role == MatchManager.ROLE_GOALKEEPER:
		action = "clearance"
		direction = Vector3(match_rng.randf_range(-0.55, 0.55), 0.25, attack_sign)
	else:
		var receiver := _best_forward_teammate(player)
		var roll := match_rng.randf()
		var is_wide := absf(player.global_position.x) > 15.5
		var cross_receiver := _best_cross_teammate(player) if goal_distance < 26.0 and is_wide else null
		
		var shot_direction := _ai_clear_shot_direction(player, attack_sign)
		if shot_direction != Vector3.ZERO:
			action = "shot"
			direction = shot_direction
			power = clampf(0.55 + (goal_distance / 35.0), 0.58, 0.92)
			curve = signf(player.global_position.x) * attack_sign * 0.55
		# 1. ORTA VARYASYONLARI (Yüksek Orta veya Yerden Cut-Back)
		elif cross_receiver != null and (goal_distance < 14.0 or _has_nearby_opponent(player, 4.0) or roll < 0.65):
			receiver = cross_receiver
			var lead_pos := receiver.global_position + receiver.velocity * 0.28
			direction = lead_pos - ball.global_position
			direction.y = 0.0
			if goal_distance < 11.0 and absf(receiver.global_position.x) < 10.0:
				# Sıfıra inildiyse penaltı noktasına yerden sert pas (FIFA Cut-Back)
				action = "pass"
				power = 0.72
			else:
				# Klasik kavisli orta
				action = "cross"
				power = clampf(direction.length() / 28.0, 0.48, 0.88)
				curve = -signf(player.global_position.x) * attack_sign * 0.45
				
		# 2. ŞUT VARYASYONLARI (Plase Şut / Sert Şut / Uzaktan Şut)
		elif goal_distance < 27.0 and absf(player.global_position.x) < 24.0:
			var shot_chance := clampf(0.45 + (26.0 - goal_distance) * 0.03, 0.35, 0.90)
			if goal_distance < 15.0 or roll < shot_chance:
				direction = _ai_shot_direction(player, attack_sign)
				if goal_distance > 19.0 and not _has_nearby_opponent(player, 3.5) and match_rng.randf() < 0.4:
					action = "power_shot"
					power = 0.85
				else:
					action = "shot"
					power = clampf(0.55 + (goal_distance / 35.0), 0.58, 0.92)
					# Uzak köşeye plase falso (Finesse Shot)
					curve = signf(player.global_position.x) * attack_sign * 0.55
					
		# 3. HÜCUM PAS VE VERKAÇ VARYASYONLARI
		if action.is_empty() and receiver != null:
			var dist_to_rec := player.global_position.distance_to(receiver.global_position)
			var rec_progress := attack_sign * (receiver.global_position.z - player.global_position.z)
			var under_pressure := _has_nearby_opponent(player, 5.5)
			
			if rec_progress > 5.0 and dist_to_rec > 14.0 and goal_distance > 22.0 and match_rng.randf() < 0.38:
				# Savunma arkasına havadan ara pas (L1+Üçgen / Q+W)
				action = "lofted_through"
				var target := _through_target(receiver)
				direction = target - ball.global_position
				power = clampf(direction.length() / 32.0, 0.45, 0.85)
			elif rec_progress > 3.0 and (under_pressure or match_rng.randf() < 0.45):
				# Yerden ara pas (Through Ball)
				action = "through"
				var target := _through_target(receiver)
				direction = target - ball.global_position
				power = clampf((direction.length() - 6.0) / 16.0, 0.35, 0.82)
			elif under_pressure or match_rng.randf() < 0.55:
				# Kısa pas + Verkaç koşusu (Give and Go)
				action = "pass"
				direction = (receiver.global_position + receiver.velocity * 0.2) - ball.global_position
				power = clampf((direction.length() - 5.0) / 18.0, 0.3, 0.78)
				# Pası veren oyuncu boş alana kaçsın (1-2 Verkaç)
				if goal_distance < 38.0 and not _is_player_selected(player):
					var run_spot := player.global_position + Vector3(match_rng.randf_range(-4.0, 4.0), 0.0, attack_sign * 10.0)
					cross_run_assignments[String(player.name)] = {"position": run_spot, "expires": Time.get_ticks_msec() + 2200}

		if action in ["through", "lofted_through"] and receiver != null:
			var run_target := _through_target(receiver)
			if not _is_player_selected(receiver):
				cross_run_assignments[String(receiver.name)] = {"position": run_target, "expires": Time.get_ticks_msec() + 2600}
		if action in ["pass", "through", "lofted_through", "cross"] and receiver != null:
			receiver_name = String(receiver.name)

	if action.is_empty():
		return
	ai_ball_action_cooldown_until = Time.get_ticks_msec() + 650
	ai_action_cooldowns[player.name] = Time.get_ticks_msec() + 1150
	_handle_ball_action(0, String(player.name), direction, power, curve, action, true, false, receiver_name)


func _ai_shot_direction(player: CharacterBody3D, attack_sign: float) -> Vector3:
	var target_x := 0.0
	for child in players.get_children():
		var keeper := child as CharacterBody3D
		if keeper != null and keeper.team != player.team and keeper.role == MatchManager.ROLE_GOALKEEPER:
			target_x = -signf(keeper.global_position.x if absf(keeper.global_position.x) > 0.1 else 1.0) * (GOAL_HALF_WIDTH - 1.0)
			break
	var direction := Vector3(target_x, ball.global_position.y, attack_sign * FIELD_HALF_LENGTH) - ball.global_position
	direction.y = 0.0
	return direction.normalized()

func _ai_clear_shot_direction(player: CharacterBody3D, attack_sign: float) -> Vector3:
	var ball_position := Vector2(ball.global_position.x, ball.global_position.z)
	var goal_center := Vector2(0.0, attack_sign * FIELD_HALF_LENGTH)
	if ball_position.distance_to(goal_center) > 30.0 or absf(ball_position.x) >= 24.0:
		return Vector3.ZERO
	var preferred := _ai_shot_direction(player, attack_sign)
	if attack_sign * preferred.z <= 0.0:
		return Vector3.ZERO
	var distance_to_line := (attack_sign * FIELD_HALF_LENGTH - ball.global_position.z) / preferred.z
	var preferred_target := ball.global_position + preferred * distance_to_line
	var goal_side := GOAL_HALF_WIDTH - 1.0
	for target in [preferred_target, Vector3(-goal_side, ball.global_position.y, goal_center.y), \
			Vector3(goal_side, ball.global_position.y, goal_center.y), Vector3(0.0, ball.global_position.y, goal_center.y)]:
		if _ai_pass_lane_clearance(player, target) >= 1.5:
			return (target - ball.global_position).normalized()
	return Vector3.ZERO

func _has_nearby_opponent(player: CharacterBody3D, radius: float) -> bool:
	var other_team := MatchManager.TEAM_RED if player.team == MatchManager.TEAM_BLUE else MatchManager.TEAM_BLUE
	for child in players.get_children():
		var opponent := child as CharacterBody3D
		if opponent == null or opponent.team != other_team or opponent.role != MatchManager.ROLE_PLAYER:
			continue
		if opponent.global_position.distance_to(player.global_position) <= radius:
			return true
	return false

func _try_ai_tackle(player: CharacterBody3D, opponent_team: int) -> void:
	if not multiplayer.is_server() or _is_player_selected(player) or player.role != MatchManager.ROLE_PLAYER:
		return
	var opponent := get_player_node(ball_owner_name) as CharacterBody3D
	if opponent == null or opponent.team != opponent_team or opponent.role != MatchManager.ROLE_PLAYER:
		return
	if player.global_position.distance_to(opponent.global_position) > 2.4 or ball.global_position.distance_to(opponent.global_position) > 2.7:
		return
	var now := Time.get_ticks_msec()
	if int(ai_tackle_cooldowns.get(player.name, 0)) > now:
		return
	ai_tackle_cooldowns[player.name] = now + 1200
	if match_rng.randf() > 0.42:
		return
	var direction := opponent.global_position - player.global_position
	direction.y = 0.0
	if direction.length_squared() < 0.01:
		return
	_resolve_tackle(player, opponent, direction.normalized())

func _try_contain_poke(player: CharacterBody3D, opponent_team: int) -> void:
	if player.role != MatchManager.ROLE_PLAYER or ball == null or ball.freeze or set_piece_active:
		return
	var opponent := _nearest_player_to_ball(opponent_team)
	if opponent == null:
		return
	if player.global_position.distance_to(opponent.global_position) > 1.65 \
		or ball.global_position.distance_to(opponent.global_position) > 2.5:
		return
	var now := Time.get_ticks_msec()
	var cooldown_key := "contain_%s" % player.name
	if int(ai_tackle_cooldowns.get(cooldown_key, 0)) > now:
		return
	ai_tackle_cooldowns[cooldown_key] = now + 550
	var poke_direction := ball.global_position - opponent.global_position
	poke_direction.y = 0.0
	if poke_direction.length_squared() < 0.01:
		poke_direction = player.global_position - opponent.global_position
	poke_direction.y = 0.0
	if poke_direction.length_squared() < 0.01:
		return
	poke_direction = poke_direction.normalized()
	ball_owner_name = ""
	ball.linear_velocity += poke_direction * 3.5 + Vector3.UP * 0.15
	last_ball_actor_name = player.name
	_clear_offside_state()

func _best_forward_teammate(player: CharacterBody3D) -> CharacterBody3D:
	var attack_sign := _attack_sign(player.team)
	var best: CharacterBody3D
	var best_score := -INF
	for child in players.get_children():
		var teammate := child as CharacterBody3D
		if teammate == null or teammate == player or teammate.team != player.team or teammate.role != MatchManager.ROLE_PLAYER:
			continue
		var progress := attack_sign * (teammate.global_position.z - player.global_position.z)
		if _is_offside_position(teammate, player.team, ball.global_position):
			continue
		var target: Vector3 = teammate.global_position + teammate.velocity * 0.2
		var distance := player.global_position.distance_to(target)
		if distance < 3.0 or distance > 35.0:
			continue
		var lane_clearance := _ai_pass_lane_clearance(player, target)
		if lane_clearance < 1.5:
			continue
		var space := _nearest_player_distance(
			MatchManager.TEAM_RED if player.team == MatchManager.TEAM_BLUE else MatchManager.TEAM_BLUE, target)
		var score := progress * 0.25 - distance * 0.1 + minf(space, 12.0) * 0.35 + minf(lane_clearance, 8.0) * 0.4
		if score > best_score:
			best = teammate
			best_score = score
	return best

func _best_cross_teammate(player: CharacterBody3D) -> CharacterBody3D:
	var attack_sign := _attack_sign(player.team)
	var other_team := MatchManager.TEAM_RED if player.team == MatchManager.TEAM_BLUE else MatchManager.TEAM_BLUE
	var best: CharacterBody3D
	var best_score := -INF
	var ball_side := signf(player.global_position.x)
	
	for child in players.get_children():
		var teammate := child as CharacterBody3D
		if teammate == null or teammate == player or teammate.team != player.team or teammate.role != MatchManager.ROLE_PLAYER:
			continue
		var pos := teammate.global_position + teammate.velocity * 0.25
		var distance := player.global_position.distance_to(pos)
		var depth_from_goal := absf(attack_sign * FIELD_HALF_LENGTH - pos.z)
		
		if absf(pos.x) > PENALTY_AREA_HALF_WIDTH - 1.5 or depth_from_goal > PENALTY_AREA_DEPTH + 2.0 \
				or distance < 6.0 or distance > 36.0 or _is_offside_position(teammate, player.team, ball.global_position):
			continue
			
		var space := _nearest_player_distance(other_team, pos)
		var is_far_post := signf(pos.x) != ball_side and absf(pos.x) > 3.0
		var score := minf(space, 10.0) * 1.4 - absf(pos.x) * 0.15
		# Arka direğe sarkan ve penaltı noktası civarındaki oyunculara bonus ver
		if is_far_post:
			score += 3.5
		if depth_from_goal > 5.0 and depth_from_goal < 13.0:
			score += 2.5
		if score > best_score:
			best = teammate
			best_score = score
	return best


func _ai_pass_lane_clearance(player: CharacterBody3D, target: Vector3) -> float:
	var start := Vector3(ball.global_position.x, 0.0, ball.global_position.z)
	target.y = 0.0
	var path := target - start
	var length_squared := path.length_squared()
	if length_squared < 0.01:
		return 0.0
	var clearance := INF
	for child in players.get_children():
		var opponent := child as CharacterBody3D
		if opponent == null or opponent.team == player.team:
			continue
		var position := Vector3(opponent.global_position.x, 0.0, opponent.global_position.z)
		var fraction := (position - start).dot(path) / length_squared
		if fraction <= 0.0 or fraction >= 1.0:
			continue
		clearance = minf(clearance, position.distance_to(start + path * fraction))
	return clearance

func _pass_receiver(player: CharacterBody3D, direction: Vector3, max_distance: float) -> CharacterBody3D:
	var best: CharacterBody3D
	var best_score := -INF
	for child in players.get_children():
		var teammate := child as CharacterBody3D
		if teammate == null or teammate == player or teammate.team != player.team or teammate.role != MatchManager.ROLE_PLAYER:
			continue
		if not set_piece_active and _is_offside_position(teammate, player.team, ball.global_position):
			continue
		var offset := teammate.global_position - ball.global_position
		offset.y = 0.0
		var distance := offset.length()
		if distance < 1.0 or distance > max_distance:
			continue
		var alignment := direction.dot(offset / distance)
		if alignment < 0.35:
			continue
		var score := alignment * 2.0 - distance / max_distance
		if score > best_score:
			best = teammate
			best_score = score
	return best

func _through_target(receiver: CharacterBody3D) -> Vector3:
	var forward := Vector3(0.0, 0.0, _attack_sign(receiver.team))
	var running := Vector3(receiver.velocity.x, 0.0, receiver.velocity.z)
	if running.length() > 0.5:
		forward = (forward + running.normalized() * 0.5).normalized()
	var sideways := forward.cross(Vector3.UP)
	var best := receiver.global_position
	var best_score := -INF
	for lead: float in [0.0, 2.0, 4.0, 6.0]:
		for side: float in [0.0, -2.0, 2.0]:
			var spot := receiver.global_position + forward * lead + sideways * side
			spot.x = clampf(spot.x, -FIELD_HALF_WIDTH + 2.0, FIELD_HALF_WIDTH - 2.0)
			spot.z = clampf(spot.z, -FIELD_HALF_LENGTH + 2.0, FIELD_HALF_LENGTH - 2.0)
			var path := spot - ball.global_position
			path.y = 0.0
			var pass_distance := path.length()
			var pass_speed := clampf(pass_distance * 1.5, 6.0, 16.0)
			var runner_time: float = receiver.global_position.distance_to(spot) / receiver.SPRINT_SPEED
			var risk := 0.0
			for child in players.get_children():
				var opponent := child as CharacterBody3D
				if opponent == null or opponent.team == receiver.team:
					continue
				var defender_time: float = maxf(0.0, opponent.global_position.distance_to(spot) - 1.0) / opponent.SPRINT_SPEED + 0.1
				var danger := runner_time + 0.25 - defender_time
				for step in range(1, 5):
					var fraction := float(step) / 4.0
					var point := ball.global_position + path * fraction
					var intercept_time: float = maxf(0.0, opponent.global_position.distance_to(point) - 1.0) / opponent.SPRINT_SPEED + 0.1
					danger = maxf(danger, pass_distance * fraction / pass_speed - intercept_time)
				risk += maxf(danger, 0.0)
			var score := _attack_sign(receiver.team) * (spot.z - ball.global_position.z) * 0.5 + lead * 0.3 - absf(side) * 0.2 - risk * 12.0
			if score > best_score:
				best_score = score
				best = spot
	return best

func _attack_sign(team: int) -> float:
	var first_half_sign := -1.0 if team == MatchManager.TEAM_BLUE else 1.0
	return -first_half_sign if second_half else first_half_sign

func _team_attacking_goal(goal_sign: float) -> int:
	return MatchManager.TEAM_BLUE if _attack_sign(MatchManager.TEAM_BLUE) == goal_sign else MatchManager.TEAM_RED

func _offside_line_progress(attacking_team: int) -> float:
	var attack_sign := _attack_sign(attacking_team)
	var defender_progress: Array[float] = []
	for child in players.get_children():
		var defender := child as CharacterBody3D
		if defender != null and defender.team != attacking_team:
			defender_progress.append(attack_sign * defender.global_position.z)
	if defender_progress.size() < 2:
		return FIELD_HALF_LENGTH
	defender_progress.sort()
	return maxf(attack_sign * ball.global_position.z, defender_progress[defender_progress.size() - 2])

func _is_offside_position(player: CharacterBody3D, attacking_team: int, ball_position: Vector3) -> bool:
	var attack_sign := _attack_sign(attacking_team)
	var player_progress := attack_sign * player.global_position.z
	var line_progress := maxf(attack_sign * ball_position.z, _offside_line_progress(attacking_team))
	return player_progress > 0.0 and player_progress > line_progress + 0.1

func _capture_offside_positions(passer: CharacterBody3D) -> void:
	offside_candidates.clear()
	offside_team = -1
	if set_piece_active and set_piece_kind in ["goal_kick", "corner", "throw_in"]:
		return
	for child in players.get_children():
		var attacker := child as CharacterBody3D
		if attacker == null or attacker.team != passer.team or attacker == passer:
			continue
		if _is_offside_position(attacker, passer.team, ball.global_position):
			offside_candidates[attacker.name] = true
	if not offside_candidates.is_empty():
		offside_team = passer.team

func _clear_offside_state() -> void:
	offside_team = -1
	offside_candidates.clear()

func _handle_offside_involvement(player: CharacterBody3D) -> bool:
	if offside_team < 0 or player.role not in [MatchManager.ROLE_PLAYER, MatchManager.ROLE_GOALKEEPER]:
		return false
	if player.team == offside_team and offside_candidates.has(player.name):
		var defending_team := MatchManager.TEAM_RED if offside_team == MatchManager.TEAM_BLUE else MatchManager.TEAM_BLUE
		_start_free_kick(
			Vector3(player.global_position.x, BALL_RADIUS, player.global_position.z),
			defending_team,
			"OFFSIDE | INDIRECT FREE KICK"
		)
		return true
	if player.team == offside_team:
		_clear_offside_state()
		return false
	for candidate_name in offside_candidates:
		var candidate := get_player_node(candidate_name) as CharacterBody3D
		if candidate != null and candidate.global_position.distance_to(player.global_position) < 1.15:
			var defending_team := MatchManager.TEAM_RED if offside_team == MatchManager.TEAM_BLUE else MatchManager.TEAM_BLUE
			_start_free_kick(
				Vector3(candidate.global_position.x, BALL_RADIUS, candidate.global_position.z),
				defending_team,
				"OFFSIDE | INDIRECT FREE KICK"
			)
			return true
	return false

func _assign_cross_receiver(player: CharacterBody3D, kick_velocity: Vector3, preferred: CharacterBody3D = null) -> CharacterBody3D:
	var airtime := clampf(2.0 * maxf(kick_velocity.y, 0.0) / 9.8, 0.35, 3.5)
	var landing := ball.global_position + Vector3(kick_velocity.x, 0.0, kick_velocity.z) * airtime
	landing.x = clampf(landing.x, -FIELD_HALF_WIDTH + 2.0, FIELD_HALF_WIDTH - 2.0)
	landing.z = clampf(landing.z, -FIELD_HALF_LENGTH + 2.0, FIELD_HALF_LENGTH - 2.0)
	var receiver: CharacterBody3D = preferred
	var best_distance := INF
	if receiver == null:
		for child in players.get_children():
			var teammate := child as CharacterBody3D
			if teammate == null or teammate == player or teammate.team != player.team or teammate.role != MatchManager.ROLE_PLAYER:
				continue
			if not set_piece_active and _is_offside_position(teammate, player.team, ball.global_position):
				continue
			var distance := teammate.global_position.distance_to(landing)
			if distance < best_distance:
				receiver = teammate
				best_distance = distance
	if receiver and not _is_player_selected(receiver):
		cross_run_assignments[receiver.name] = {"position": landing, "expires": Time.get_ticks_msec() + int(airtime * 1000.0) + 1800}
	return receiver

@rpc("any_peer", "call_remote", "reliable")
func request_action(actor_name: String, direction: Vector3, power: float, curve: float, action: String):
	if multiplayer.is_server():
		_handle_ball_action(multiplayer.get_remote_sender_id(), actor_name, direction, power, curve, action)

func _handle_ball_action(peer_id: int, actor_name: String, direction: Vector3, power: float, curve: float, action: String, ai_action := false, power_shot_ready := false, ai_receiver_name := ""):
	if ai_action and rl_bridge != null:
		rl_bridge.record_script_action(actor_name, action)
	if not game_started or (kickoff_delay > 0.0 and not set_piece_active) or ball == null:
		return
	var player := get_player_node(actor_name) as CharacterBody3D
	if player == null or player.role not in [MatchManager.ROLE_PLAYER, MatchManager.ROLE_GOALKEEPER]:
		return
	if ai_action:
		if _is_player_selected(player):
			return
	elif selected_entity_by_peer.get(peer_id, "") != actor_name or player.controller_peer_id != peer_id:
		return
	var is_keeper: bool = player.role == MatchManager.ROLE_GOALKEEPER
	var is_taker: bool = set_piece_active and actor_name == set_piece_taker_name
	if set_piece_active and not is_taker:
		return
	if not ai_action and player.team != MatchManager.team_for_peer(peer_id):
		return
	if is_keeper and action != "clearance":
		return
	if player.global_position.distance_to(ball.global_position) > 2.7:
		return
	if is_keeper and not is_taker and not ball.get_colliding_bodies().has(player):
		return
	if not is_keeper and action == "clearance" and not can_player_clear(player):
		return
	if kickoff_team >= 0 and not is_keeper and player.team != kickoff_team:
		return
	var knuckle := action == "knuckle"
	if knuckle:
		# Knuckle is a free-kick shot only: the taker's shot with no spin.
		if not (is_taker and set_piece_kind == "free_kick"):
			return
		action = "shot"
		curve = 0.0
	if action not in ["shot", "power_shot", "pass", "through", "lofted_through", "cross", "clearance"]:
		return
	if not is_keeper and not is_taker and action != "clearance" and not _player_has_action_control(player):
		return
	if not is_taker and not ball_owner_name.is_empty() and ball_owner_name != actor_name:
		return
	if action == "power_shot":
		if is_keeper or is_taker or ball.freeze or set_piece_active \
				or (ball_owner_name.is_empty() and _nearest_player_to_ball() != player and not _player_last_touched_free_ball(player)):
			return
		if not power_shot_ready:
			if pending_power_shots.has(actor_name):
				return
			var serial := ball_action_serial
			pending_power_shots[actor_name] = true
			await get_tree().create_timer(POWER_SHOT_WINDUP).timeout
			pending_power_shots.erase(actor_name)
			if not is_inside_tree() or serial != ball_action_serial:
				return
			_handle_ball_action(peer_id, actor_name, direction, power, curve, action, ai_action, true)
			return
	set_piece_timer = 0.0
	_capture_offside_positions(player)
	if action == "clearance" and not is_keeper:
		var attack_sign := _attack_sign(player.team)
		direction = Vector3(match_rng.randf_range(-0.8, 0.8), match_rng.randf_range(0.1, 0.45), attack_sign)
	elif direction.length_squared() < 0.01:
		direction = -player.global_transform.basis.z
	if not ai_action:
		direction.y = 0.0
		if direction.length_squared() < 0.01:
			direction = -player.global_transform.basis.z
			direction.y = 0.0
	direction = direction.normalized()
	var intended_receiver: CharacterBody3D
	if ai_action and not ai_receiver_name.is_empty():
		var ai_receiver := get_player_node(ai_receiver_name) as CharacterBody3D
		if ai_receiver != null and ai_receiver.team == player.team and ai_receiver.role == MatchManager.ROLE_PLAYER:
			intended_receiver = ai_receiver
	if not ai_action and action in ["pass", "through", "lofted_through"]:
		var horizontal_direction := Vector3(direction.x, 0.0, direction.z).normalized()
		var receiver := _pass_receiver(player, horizontal_direction, 45.0 if action != "pass" else 30.0)
		if receiver != null:
			intended_receiver = receiver
			var target := receiver.global_position
			if action != "pass":
				target = _through_target(receiver)
				if not _is_player_selected(receiver):
					cross_run_assignments[receiver.name] = {"position": target, "expires": Time.get_ticks_msec() + 2500}
			direction = target - ball.global_position
			direction.y = 0.0
			direction = direction.normalized()
	var max_power := GOAL_KICK_MAX_POWER if is_taker and set_piece_kind == "goal_kick" and action == "clearance" else 1.0
	var safe_power = clampf(power, 0.15, max_power)
	var forward_speed := 18.0
	var lift := 0.15
	match action:
		"pass":
			forward_speed = 8.0 + safe_power * 14.0
			lift = 0.04 + safe_power * 0.12
		"through":
			forward_speed = 10.0 + safe_power * 16.0
			lift = 0.05 + safe_power * 0.12
		"lofted_through":
			forward_speed = 10.0 + safe_power * 16.0
			lift = 0.24 + safe_power * 0.32
		"cross":
			forward_speed = 6.0 + safe_power * 12.0
			lift = 0.2 + safe_power * 0.6
		"clearance":
			forward_speed = 12.0 + safe_power * 14.0
			lift = 0.3 + safe_power * 0.4
		"shot":
			forward_speed = 13.0 + safe_power * 13.0
			lift = 0.18 + safe_power * 0.22
		"power_shot":
			forward_speed = 26.0 + safe_power * 10.0
			lift = 0.04
	var player_forward_speed := Vector3(player.velocity.x, 0.0, player.velocity.z).dot(Vector3(direction.x, 0.0, direction.z))
	forward_speed = maxf(forward_speed, player_forward_speed + 2.0)
	var kick_velocity = direction * forward_speed
	kick_velocity.y += lift * forward_speed
	if action in ["cross", "lofted_through"]:
		var cross_receiver := _assign_cross_receiver(player, kick_velocity, intended_receiver)
		if intended_receiver == null:
			intended_receiver = cross_receiver
	knuckle_pending = knuckle
	start_ball_action.rpc(kick_velocity, clampf(curve, -1.0, 1.0), action, actor_name, String(intended_receiver.name) if intended_receiver else "")
	knuckle_pending = false
	if multiplayer.is_server() and action == "pass" and intended_receiver != null and not _is_player_selected(intended_receiver):
		cross_run_assignments[intended_receiver.name] = {"kind": "receive", "position": intended_receiver.global_position, "expires": Time.get_ticks_msec() + 5000}

@rpc("authority", "call_local", "reliable")
func start_ball_action(kick_velocity: Vector3, curve: float, action: String, actor_name: String, receiver_name: String = ""):
	ball_action_serial += 1
	ball_owner_name = ""
	knuckle_in_flight = knuckle_pending
	knuckle_time = 0.0
	if knuckle_in_flight:
		knuckle_side = 1.0 if match_rng.randf() < 0.5 else -1.0
		knuckle_phase = match_rng.randf() * TAU
	pass_origin_name = actor_name if action in ["pass", "through", "lofted_through", "cross"] else ""
	pass_receiver_name = receiver_name if not pass_origin_name.is_empty() else ""
	pass_selection_until = Time.get_ticks_msec() + 5000 if not pass_origin_name.is_empty() else 0
	ball_trap_time = 0.0
	ball_curve = curve
	last_ball_actor_name = actor_name
	kickoff_delay = 0.0
	set_piece_timer = 0.0
	kickoff_team = -1
	kickoff_wait = 0.0
	_clear_set_piece()
	var actor = get_player_node(actor_name)
	if actor:
		if action == "power_shot":
			var camera_callback := Callable(get_parent(), "_on_power_shot_triggered")
			if not actor.power_shot_triggered.is_connected(camera_callback):
				actor.power_shot_triggered.connect(camera_callback)
		# Broadcast so every peer plays the clip (the call_local RPC also runs it here on the server).
		broadcast_player_action.rpc(actor_name, action)
	if multiplayer.is_server():
		ball.freeze = false
		ball.sleeping = false
		_clear_kicker_collision_exception()
		if actor is PhysicsBody3D:
			last_kicker_collision = actor
			ball.add_collision_exception_with(actor)
		match_audio.play_event("kick" if action in ["shot", "power_shot", "clearance"] else "pass")
		if action in ["cross", "lofted_through"]:
			match_audio.play_event("cross")
		ball.linear_velocity = kick_velocity
		ball.angular_velocity = Vector3.UP * curve * 18.0 + Vector3.UP.cross(Vector3(kick_velocity.x, 0.0, kick_velocity.z)) * 2.2
		last_kick_control_until = Time.get_ticks_msec() + 350
		ai_ball_action_cooldown_until = Time.get_ticks_msec() + 600
	else:
		ball.freeze = true
	ball.sleeping = false
	if action_label:
		var action_names = {"shot": "SHOT!", "power_shot": "POWER SHOT!", "pass": "PASS", "through": "THROUGH BALL", "lofted_through": "LOFTED THROUGH BALL", "cross": "CROSS", "clearance": "CLEARANCE", "header": "HEADER!"}
		action_label.text = action_names.get(action, "")

func _on_ball_body_entered(body: Node):
	if not multiplayer.is_server():
		return
	if not (body is CharacterBody3D):
		var now := Time.get_ticks_msec()
		if now - last_ball_sound_at > 300 and ball.linear_velocity.length() > 2.0:
			last_ball_sound_at = now
			var body_name := String(body.name).to_lower()
			play_match_sound.rpc("post" if body_name.contains("post") or body_name.contains("crossbar") else "bounce")
		return
	var player := body as CharacterBody3D
	var passer := get_player_node(pass_origin_name) as CharacterBody3D
	if passer != null and player.team != passer.team:
		clear_pass_selection.rpc()
	if _handle_offside_involvement(player):
		return
	var previous_actor := last_ball_actor_name
	if not ball_owner_name.is_empty() and player.name != ball_owner_name and player.role == MatchManager.ROLE_PLAYER:
		return
	if game_started and not set_piece_active and not ball.freeze and player.role in [MatchManager.ROLE_PLAYER, MatchManager.ROLE_GOALKEEPER] \
			and ball_owner_name.is_empty() and not (player.name == previous_actor and Time.get_ticks_msec() < last_kick_control_until):
		_select_possession_holder(player, true)
	if _try_ai_header(player, previous_actor):
		return
	if player.name != previous_actor:
		ball_action_serial += 1
	if player.role == MatchManager.ROLE_PLAYER and ball_owner_name.is_empty() and not (player.name == previous_actor and Time.get_ticks_msec() < last_kick_control_until):
		_apply_first_touch(player)
	last_ball_actor_name = player.name
	if player.role == MatchManager.ROLE_PLAYER and _is_player_selected(player):
		return
	if player.role == MatchManager.ROLE_GOALKEEPER:
		if not player.is_diving:
			broadcast_player_action.rpc(player.name, "keeper_save")
		return

func _try_ai_header(player: CharacterBody3D, previous_actor: String) -> bool:
	if not game_started or set_piece_active or ball.freeze or not ball_owner_name.is_empty() \
			or player.role != MatchManager.ROLE_PLAYER or _is_player_selected(player):
		return false
	if player.name == previous_actor and Time.get_ticks_msec() < last_kick_control_until:
		return false
	var height := ball.global_position.y - player.global_position.y
	if height < 1.35 or height > 2.05 or ball.linear_velocity.length() < 1.0:
		return false
	var attack_sign := _attack_sign(player.team)
	var attacking_box := attack_sign * player.global_position.z > FIELD_HALF_LENGTH - 22.0 \
			and absf(player.global_position.x) < PENALTY_AREA_HALF_WIDTH
	var direction := _ai_shot_direction(player, attack_sign) if attacking_box else Vector3(0.0, 0.0, attack_sign)
	_capture_offside_positions(player)
	start_ball_action.rpc(direction * (14.0 if attacking_box else 11.0) + Vector3.UP * (-0.5 if attacking_box else 3.0), 0.0, "header", player.name)
	return true

func _on_fast_pitch_bounce() -> void:
	var now := Time.get_ticks_msec()
	if multiplayer.is_server() and now - last_ball_sound_at > 300:
		last_ball_sound_at = now
		play_match_sound.rpc("bounce")

func _apply_first_touch(player: CharacterBody3D) -> void:
	if int(first_touch_cooldowns.get(player.name, 0)) > Time.get_ticks_msec():
		return
	var incoming_speed := ball.linear_velocity.length()
	var player_speed := Vector3(player.velocity.x, 0.0, player.velocity.z).length()
	if incoming_speed < 2.0 and player_speed < player.SPEED:
		return
	first_touch_cooldowns[player.name] = Time.get_ticks_msec() + 400
	var controlled := bool(server_input_for(player).get("contain", false))
	if controlled or (incoming_speed < 7.0 and player_speed < player.SPEED):
		ball_trap_player = player.name
		ball_trap_time = 0.2
	else:
		ball_trap_time = 0.0
		var facing := -player.global_transform.basis.z
		facing.y = 0.0
		var opponent_team := MatchManager.TEAM_RED if player.team == MatchManager.TEAM_BLUE else MatchManager.TEAM_BLUE
		var incoming_dir := Vector3(ball.linear_velocity.x, 0.0, ball.linear_velocity.z)
		var facing_alignment := facing.normalized().dot(-incoming_dir.normalized()) if incoming_dir.length() > 0.01 else 0.0
		var touch_penalty := GameplayTuning.first_touch_context_penalty(_nearest_player_distance(opponent_team, player.global_position), 0.5, 0.5, incoming_speed, facing_alignment)
		ball.linear_velocity = ball.linear_velocity * (0.55 + touch_penalty) + facing.normalized() * clampf(incoming_speed * 0.22 + player_speed * 0.2, 1.0, 4.0)
		ball.linear_velocity.y = maxf(ball.linear_velocity.y, 0.35)
	ball.sleeping = false

func _update_ball_trap(delta: float) -> void:
	if ball_trap_time <= 0.0:
		return
	var player := get_player_node(ball_trap_player) as CharacterBody3D
	if player == null or player.global_position.distance_to(ball.global_position) > 2.7 or _nearest_player_to_ball() != player:
		ball_trap_time = 0.0
		return
	ball_trap_time = maxf(0.0, ball_trap_time - delta)
	var target := Vector3(player.velocity.x, 0.0, player.velocity.z) * 0.35
	ball.linear_velocity = ball.linear_velocity.lerp(target, 1.0 - exp(-10.0 * delta))

func _knuckle_force(t: float) -> Vector3:
	# Unsteady lateral and vertical forces: the sign and phase are random per kick.
	var horizontal := Vector3(ball.linear_velocity.x, 0.0, ball.linear_velocity.z)
	var w := TAU * KNUCKLE_FREQ
	var lateral := Vector3.UP.cross(horizontal.normalized()) * knuckle_side * sin(w * t + knuckle_phase) * KNUCKLE_LATERAL_ACCEL
	var vertical := sin(2.0 * w * t + knuckle_phase) * KNUCKLE_VERTICAL_ACCEL
	return (lateral + Vector3.UP * vertical) * ball.mass

func _magnus_force(spin: Vector3, velocity: Vector3) -> Vector3:
	var force := spin.cross(velocity) * 0.004
	force.y = 0.0
	return force.limit_length(5.0)

func request_tackle(_position: Vector3, _forward: Vector3):
	if not game_started:
		return
	var selected := get_local_selected_player()
	if selected == null:
		return
	if multiplayer.is_server():
		_handle_tackle(multiplayer.get_unique_id(), selected.name)
	else:
		request_tackle_rpc.rpc_id(1, selected.name)

func request_player_action(action: String, actor_name: String = ""):
	if not game_started:
		return
	var selected := get_local_selected_player()
	if actor_name.is_empty():
		if selected == null:
			return
		actor_name = selected.name
	if multiplayer.is_server():
		_handle_player_action(multiplayer.get_unique_id(), actor_name, action)
	else:
		player_action_rpc.rpc_id(1, actor_name, action)

@rpc("any_peer", "call_remote", "reliable")
func player_action_rpc(actor_name: String, action: String):
	if multiplayer.is_server():
		_handle_player_action(multiplayer.get_remote_sender_id(), actor_name, action)

func _handle_player_action(peer_id: int, actor_name: String, action: String):
	if action not in ["tackle", "slide_tackle"]:
		return
	var player := get_player_node(actor_name) as CharacterBody3D
	if player == null or player.role != MatchManager.ROLE_PLAYER or player.controller_peer_id != peer_id or selected_entity_by_peer.get(peer_id, "") != actor_name:
		return
	_handle_tackle(peer_id, actor_name, action == "slide_tackle")

@rpc("any_peer", "call_remote", "reliable")
func request_tackle_rpc(actor_name: String):
	if multiplayer.is_server():
		_handle_tackle(multiplayer.get_remote_sender_id(), actor_name)

func _handle_tackle(peer_id: int, actor_name: String, slide := false):
	if not game_started or kickoff_delay > 0.0 or ball == null or ball.freeze:
		return
	var player := get_player_node(actor_name) as CharacterBody3D
	if player == null or player.team != MatchManager.team_for_peer(peer_id) or player.role != MatchManager.ROLE_PLAYER:
		return
	var opponent := _nearest_opponent_to_player(player)
	var tackle_range := 3.0 if slide else 2.4
	if opponent == null or player.global_position.distance_to(opponent.global_position) > tackle_range:
		_play_tackle_attempt(player, -player.global_transform.basis.z, slide)
		return
	var direction := opponent.global_position - player.global_position
	direction.y = 0.0
	if direction.length_squared() < 0.01:
		direction = -player.global_transform.basis.z
	_play_tackle_attempt(player, direction.normalized(), slide)
	_schedule_tackle_contact(player, opponent, direction.normalized(), slide)

func _nearest_opponent_to_player(player: CharacterBody3D) -> CharacterBody3D:
	var nearest: CharacterBody3D
	var nearest_distance := INF
	for child in players.get_children():
		var candidate := child as CharacterBody3D
		if candidate == null or candidate.role != MatchManager.ROLE_PLAYER or candidate.team == player.team:
			continue
		var distance := player.global_position.distance_squared_to(candidate.global_position)
		if distance < nearest_distance:
			nearest = candidate
			nearest_distance = distance
	return nearest

func _play_tackle_attempt(player: CharacterBody3D, direction: Vector3, slide := false) -> void:
	direction.y = 0.0
	if direction.length_squared() < 0.01:
		return
	direction = direction.normalized()
	player.rotation.y = atan2(-direction.x, -direction.z)
	player.tackle_timer = SLIDE_TACKLE_DURATION if slide else FALL_TACKLE_DURATION
	player.contact_impulse = (player.contact_impulse + direction * (3.4 if slide else 2.0)).limit_length(5.0)
	broadcast_player_action.rpc(player.name, "slide_tackle" if slide else "tackle")

func _resolve_tackle(tackler: CharacterBody3D, opponent: CharacterBody3D, direction: Vector3) -> void:
	_play_tackle_attempt(tackler, direction)
	_schedule_tackle_contact(tackler, opponent, direction, false)

# The ball and opponent react when the tackling foot reaches them in the animation, not when the key is pressed.
func _schedule_tackle_contact(tackler: CharacterBody3D, opponent: CharacterBody3D, direction: Vector3, slide: bool) -> void:
	var contact_delay := SLIDE_TACKLE_CONTACT_DELAY if slide else FALL_TACKLE_CONTACT_DELAY
	await get_tree().create_timer(contact_delay).timeout
	if not game_started or not is_instance_valid(tackler) or not is_instance_valid(opponent) or ball == null or ball.freeze:
		return
	_resolve_tackle_contact(tackler, opponent, direction)

func _resolve_tackle_contact(tackler: CharacterBody3D, opponent: CharacterBody3D, direction: Vector3) -> void:
	if opponent.global_position.distance_to(ball.global_position) > 2.7 or tackler.global_position.distance_to(ball.global_position) > 3.5:
		if tackler.global_position.distance_to(opponent.global_position) <= 2.4:
			_call_foul(tackler.name, opponent.global_position)
		return
	var ball_direction := ball.global_position - opponent.global_position
	ball_direction.y = 0.0
	if ball_direction.length_squared() < 0.01:
		ball_direction = -direction
	ball_direction = ball_direction.normalized()
	ball.freeze = false
	ball_owner_name = ""
	ball.sleeping = false
	ball.linear_velocity = ball_direction * 8.0 + Vector3.UP * 0.7
	_clear_offside_state()
	opponent.is_diving = false
	opponent.rotation.z = 0.0
	opponent.velocity = direction * 2.2
	broadcast_player_action.rpc(opponent.name, "fall_flat")

@rpc("authority", "call_local", "reliable")
func broadcast_player_action(actor_name: String, animation_name: String):
	var player = get_player_node(actor_name)
	if player:
		player.play_action_local(animation_name)
	if animation_name == "slide_tackle":
		match_audio.play_event("slide")
	elif animation_name == "fall_flat":
		match_audio.play_event("hit")
	elif animation_name == "keeper_save":
		match_audio.play_event("catch")

@rpc("authority", "call_local", "reliable")
func play_match_sound(event: String) -> void:
	match_audio.play_event(event)

func _call_foul(offender_name: String, foul_position: Vector3):
	var offender := get_player_node(offender_name) as CharacterBody3D
	if offender == null or set_piece_active or set_piece_timer > 0.0 or kickoff_delay > 0.0:
		return
	if Time.get_ticks_msec() < foul_cooldown_until:
		return
	foul_cooldown_until = Time.get_ticks_msec() + 4000
	play_match_sound.rpc("foul")
	var victim_team = MatchManager.TEAM_RED if offender.team == MatchManager.TEAM_BLUE else MatchManager.TEAM_BLUE
	var victim_attacks_toward := _attack_sign(victim_team)
	var near_goal = absf(foul_position.z - victim_attacks_toward * FIELD_HALF_LENGTH) < 16.5 and absf(foul_position.x) < 20.0
	var location := Vector3(0, BALL_RADIUS, victim_attacks_toward * (FIELD_HALF_LENGTH - PENALTY_SPOT_DISTANCE)) if near_goal else Vector3(
		clampf(foul_position.x, -FIELD_HALF_WIDTH + 2.0, FIELD_HALF_WIDTH - 2.0),
		BALL_RADIUS,
		clampf(foul_position.z, -FIELD_HALF_LENGTH + 2.0, FIELD_HALF_LENGTH - 2.0)
	)
	# Open-play fouls give the fouled team a chance to keep the ball; penalties are always called.
	if not near_goal:
		pending_foul = {"time_ms": Time.get_ticks_msec(), "victim_team": victim_team, "location": location}
		return
	_start_free_kick(location, victim_team, "PENALTY | MOUSE: AIM | D/S/W/A: KICK", "penalty")

# Server-side advantage check: a pending open-play foul is recalled, or discarded, once the fouled team's play develops.
func _resolve_pending_foul() -> void:
	if pending_foul.is_empty():
		return
	if goal_celebration_active or set_piece_active or kickoff_delay > 0.0:
		pending_foul = {}
		return
	var victim_team: int = pending_foul.victim_team
	var owner := get_player_node(ball_owner_name) as CharacterBody3D
	var possession_lost: bool = owner == null or owner.team != victim_team
	var decision := GameplayTuning.evaluate_advantage(Time.get_ticks_msec(), pending_foul.time_ms, possession_lost)
	if decision == GameplayTuning.ADVANTAGE_CONTINUE:
		return
	var location: Vector3 = pending_foul.location
	pending_foul = {}
	if decision == GameplayTuning.ADVANTAGE_RECALL_FOUL:
		_start_free_kick(location, victim_team, "FREE KICK | MOUSE: AIM | D/S/W/A: KICK", "free_kick")

func _nearest_field_player(location: Vector3, team: int) -> CharacterBody3D:
	var nearest: CharacterBody3D
	var nearest_distance := INF
	for child in players.get_children():
		var candidate := child as CharacterBody3D
		if candidate == null or candidate.role != MatchManager.ROLE_PLAYER or (team >= 0 and candidate.team != team):
			continue
		var distance := candidate.global_position.distance_squared_to(location)
		if distance < nearest_distance:
			nearest = candidate
			nearest_distance = distance
	return nearest

# Dead ball: the nearest player of the given team stands behind the ball facing the opponent goal.
func _start_free_kick(location: Vector3, team: int, message: String, restart_kind := "free_kick") -> void:
	var attack_z := _attack_sign(team)
	var direction := Vector3(0.0, 0.0, attack_z * FIELD_HALF_LENGTH) - location
	direction.y = 0.0
	direction = direction.normalized()
	var taker := _nearest_field_player(location, team)
	reset_ball.rpc(location, message)
	if taker == null:
		push_error("Free kick restart is missing a field player for team %d." % team)
	else:
		begin_set_piece.rpc(taker.name, location - direction * 1.5, direction, restart_kind)
	kickoff_delay = 1.0

func _enforce_kickoff_positions() -> void:
	if kickoff_team < 0:
		return
	for child in players.get_children():
		var candidate := child as CharacterBody3D
		enforce_kickoff_position(candidate)

func enforce_kickoff_position(candidate: CharacterBody3D) -> void:
	if kickoff_team < 0 or candidate == null or candidate.role not in [MatchManager.ROLE_PLAYER, MatchManager.ROLE_GOALKEEPER]:
		return
	if candidate.entrance_active:
		return
	var own_half := _own_half_sign(candidate.team)
	var position := candidate.global_position
	if position.z * own_half < 0.0:
		position.z = 0.0
	var offset := Vector3(position.x, 0.0, position.z)
	var is_kickoff_taker: bool = candidate.team == kickoff_team and candidate.role == MatchManager.ROLE_PLAYER and candidate.field_slot == 8
	var minimum_distance := CENTER_CIRCLE_RADIUS + KICKOFF_CIRCLE_MARGIN
	if not is_kickoff_taker and offset.length() < minimum_distance:
		if offset.length_squared() < 0.0001:
			offset = Vector3(0.0, 0.0, own_half)
		var pushed := offset.normalized() * minimum_distance
		position.x = pushed.x
		position.z = pushed.z
	if not position.is_equal_approx(candidate.global_position):
		candidate.global_position = position

# Matches the side where reset_players_for_kickoff places each team's formation.
func _own_half_sign(team: int) -> float:
	return -_attack_sign(team)

func _auto_kickoff(delta: float) -> void:
	if _players_entering():
		kickoff_wait = 0.0
		return
	kickoff_wait += delta
	if kickoff_wait < 15.0:
		return
	kickoff_wait = 0.0
	var taker := _nearest_field_player(BALL_START, kickoff_team)
	if taker == null:
		push_error("Kickoff is missing a field player for team %d." % kickoff_team)
		return
	if _has_human_controller(taker):
		return
	var own_half := _own_half_sign(kickoff_team)
	var direction := Vector3(match_rng.randf_range(-0.25, 0.25), 0.15, own_half).normalized()
	_capture_offside_positions(taker)
	start_ball_action.rpc(direction * match_rng.randf_range(7.0, 10.0), 0.0, "pass", taker.name)
func request_keeper_dive(side: int):
	if not game_started:
		return
	var selected := get_local_selected_player()
	if selected == null or selected.role != MatchManager.ROLE_GOALKEEPER:
		return
	if multiplayer.is_server():
		_start_keeper_dive(multiplayer.get_unique_id(), selected.name, side)
	else:
		keeper_dive_rpc.rpc_id(1, selected.name, side)

@rpc("any_peer", "call_remote", "reliable")
func keeper_dive_rpc(actor_name: String, side: int):
	if multiplayer.is_server():
		_start_keeper_dive(multiplayer.get_remote_sender_id(), actor_name, side)

func _start_keeper_dive(peer_id: int, actor_name: String, side: int):
	var player := get_player_node(actor_name) as CharacterBody3D
	if player == null or player.role != MatchManager.ROLE_GOALKEEPER or player.controller_peer_id != peer_id or selected_entity_by_peer.get(peer_id, "") != actor_name:
		return
	if not _ball_in_keeper_six_yard_box(player):
		return
	diving_peers[actor_name] = Time.get_ticks_msec() + 750
	var plan := _keeper_dive_plan(player)
	var world_side := clampi(side, -1, 1) if side != 0 else int(plan.side)
	broadcast_keeper_dive.rpc(actor_name, _dive_local_side(player, world_side), plan.reach, plan.high)

func start_ai_keeper_dive(player: CharacterBody3D, side := 0) -> void:
	if not multiplayer.is_server() or player.role != MatchManager.ROLE_GOALKEEPER or _is_player_selected(player) or not _ball_in_keeper_six_yard_box(player):
		return
	diving_peers[player.name] = Time.get_ticks_msec() + 750
	var plan := _keeper_dive_plan(player)
	var world_side := clampi(side, -1, 1) if side != 0 else int(plan.side)
	broadcast_keeper_dive.rpc(player.name, _dive_local_side(player, world_side), plan.reach, plan.high)

# Predicts where the ball crosses the keeper's line (gravity included) to set the dive's side, reach and height.
func _keeper_dive_plan(keeper: CharacterBody3D) -> Dictionary:
	var time_to_line := 0.0
	var vz := ball.linear_velocity.z
	if absf(vz) > 0.5:
		time_to_line = clampf((keeper.global_position.z - ball.global_position.z) / vz, 0.0, KEEPER_DIVE_LEAD)
	var crossing := ball.global_position + ball.linear_velocity * time_to_line
	crossing.y = maxf(crossing.y - 0.5 * KEEPER_GRAVITY * time_to_line * time_to_line, 0.0)
	var offset_x := crossing.x - keeper.global_position.x
	return {
		"side": 1 if offset_x >= 0.0 else -1,
		"reach": clampf(absf(offset_x), KEEPER_REACH_MIN, KEEPER_REACH_MAX),
		"high": crossing.y >= KEEPER_HIGH_BALL_HEIGHT,
	}

func _dive_local_side(keeper: CharacterBody3D, world_side: int) -> int:
	# Observed in-game: with the previous mapping both keepers dove the wrong way, so the sign is inverted here.
	return -world_side if keeper.global_transform.basis.x.x >= 0.0 else world_side

func _ball_threatens_own_goal(keeper: CharacterBody3D) -> bool:
	if not game_started or set_piece_active or ball == null or ball.freeze:
		return false
	var depth: float = ball.global_position.z * _own_half_sign(keeper.team)
	return depth >= FIELD_HALF_LENGTH - SHOT_DIVE_DEPTH and depth <= FIELD_HALF_LENGTH

func _ball_in_keeper_six_yard_box(keeper: CharacterBody3D) -> bool:
	if not game_started or set_piece_active or ball == null or ball.freeze:
		return false
	var goal_side := _own_half_sign(keeper.team)
	var depth: float = ball.global_position.z * goal_side
	return absf(ball.global_position.x) <= 9.16 and depth >= FIELD_HALF_LENGTH - SIX_YARD_DEPTH and depth <= FIELD_HALF_LENGTH

@rpc("authority", "call_local", "reliable")
func broadcast_keeper_dive(actor_name: String, side: int, reach: float, high: bool):
	var player = get_player_node(actor_name)
	if player:
		player.set_diving_local(true, side, reach, high)

@rpc("authority", "call_local", "reliable")
func reset_ball(position: Vector3, message: String):
	ball_action_serial += 1
	_clear_pass_selection()
	_clear_kicker_collision_exception()
	ball_owner_name = ""
	ball_trap_time = 0.0
	ball.freeze = true
	ball.global_position = position
	ball.linear_velocity = Vector3.ZERO
	ball.angular_velocity = Vector3.ZERO
	if message != "GOOOL!":
		match_audio.play_event("whistle")
	if action_label:
		action_label.text = message
	restart_position = position
	set_piece_timer = 15.0
	_clear_set_piece()
	_clear_offside_state()
	last_ball_actor_name = ""
	last_ball_position = position

func _build_net_visuals_placeholder():
	pass

func _take_ai_set_piece(taker: CharacterBody3D) -> void:
	var attack_sign := _attack_sign(taker.team)
	var goal := Vector3(0.0, ball.global_position.y, attack_sign * FIELD_HALF_LENGTH)
	var direction := set_piece_direction
	var action := "pass"
	var power := 0.65
	var curve := 0.0
	var receiver: CharacterBody3D
	
	match set_piece_kind:
		"goal_kick":
			# Kısa pasla oyun kurma veya ileri uzun top varyasyonu
			var short_option := _best_forward_teammate(taker)
			if short_option != null and taker.global_position.distance_to(short_option.global_position) < 24.0 and match_rng.randf() < 0.45:
				receiver = short_option
				action = "pass"
			else:
				action = "clearance"
				direction = Vector3(match_rng.randf_range(-0.45, 0.45), 0.28, attack_sign)
				power = GOAL_KICK_MAX_POWER
				
		"penalty":
			action = "shot"
			var corner_side := 1.0 if match_rng.randf() < 0.5 else -1.0
			var target_spot := Vector3(corner_side * (GOAL_HALF_WIDTH - 0.65), 0.8, attack_sign * FIELD_HALF_LENGTH)
			direction = target_spot - ball.global_position
			power = match_rng.randf_range(0.72, 0.88)
			curve = -corner_side * attack_sign * 0.25
			
		"corner":
			var tactic := match_rng.randi_range(0, 2)
			var side_sign := signf(ball.global_position.x)
			if tactic == 0:
				# Taktik 1: Altıpas / Ön Direk Kesme Orta (In-swinger)
				action = "cross"
				var near_post := Vector3(side_sign * 3.5, 0.0, attack_sign * (FIELD_HALF_LENGTH - 6.5))
				direction = near_post - ball.global_position
				power = 0.78
				curve = -side_sign * attack_sign * 0.65
			elif tactic == 1:
				# Taktik 2: Arka Direk / Penaltı Noktası Havadan Orta
				action = "cross"
				var far_post := Vector3(-side_sign * 4.5, 0.0, attack_sign * (FIELD_HALF_LENGTH - 10.5))
				direction = far_post - ball.global_position
				power = 0.85
				curve = -side_sign * attack_sign * 0.4
			else:
				# Taktik 3: Ceza Sahası Yayı Dışına Yerden Pas (Şut Organizasyonu)
				receiver = _best_forward_teammate(taker)
				if receiver != null:
					action = "pass"
				else:
					action = "cross"
					direction = Vector3(0.0, 0.0, attack_sign * (FIELD_HALF_LENGTH - 11.0)) - ball.global_position
					power = 0.8
					
		"free_kick":
			var dist_to_goal := ball.global_position.distance_to(goal)
			if dist_to_goal < 29.0:
				# Doğrudan Kaleye Baraj Üstünden Falsolu Frikik
				action = "knuckle" if match_rng.randf() < 0.3 else "shot"
				var aim_side := -signf(ball.global_position.x) if absf(ball.global_position.x) > 2.0 else (1.0 if match_rng.randf() < 0.5 else -1.0)
				var target_corner := Vector3(aim_side * (GOAL_HALF_WIDTH - 0.7), 1.2, attack_sign * FIELD_HALF_LENGTH)
				direction = target_corner - ball.global_position
				power = clampf(dist_to_goal / 34.0, 0.62, 0.88)
				curve = -aim_side * attack_sign * 0.75
			elif dist_to_goal < 44.0:
				# Ceza Sahası İçine Doldurma (Set Piece Cross)
				action = "cross"
				var box_target := Vector3(match_rng.randf_range(-6.0, 6.0), 0.0, attack_sign * (FIELD_HALF_LENGTH - 11.0))
				direction = box_target - ball.global_position
				power = 0.82
				curve = -signf(ball.global_position.x) * attack_sign * 0.4
			else:
				receiver = _best_forward_teammate(taker)
				
		"throw_in":
			receiver = _best_forward_teammate(taker)
			
	if receiver != null:
		var lead := receiver.global_position + Vector3(0.0, 0.0, attack_sign * 2.0)
		direction = lead - ball.global_position
		direction.y = 0.0
		power = clampf((direction.length() - 6.0) / 16.0, 0.35, 0.82)
		
	_handle_ball_action(taker.controller_peer_id, String(taker.name), direction, power, curve, action, true, false, String(receiver.name) if receiver else "")

func _physics_process(delta: float):
	if last_kicker_collision != null and Time.get_ticks_msec() >= last_kick_control_until:
		_clear_kicker_collision_exception()
	if not multiplayer.is_server() or not game_started:
		return
	if goal_celebration_active:
		return
	_resolve_pending_foul()
	_enforce_kickoff_positions()
	_enforce_set_piece_spacing()
	if kickoff_delay > 0.0:
		kickoff_delay = maxf(0.0, kickoff_delay - delta)
		ball.freeze = true
		ball.global_position = restart_position
		return
	if set_piece_timer > 0.0:
		set_piece_timer = maxf(0.0, set_piece_timer - delta)
		if set_piece_active and ball.freeze and set_piece_timer <= 10.0:
			var ai_taker := get_player_node(set_piece_taker_name) as CharacterBody3D
			if ai_taker != null and not _has_human_controller(ai_taker) \
					and not _is_player_selected(ai_taker):
				_take_ai_set_piece(ai_taker)
				if not set_piece_active:
					return
		if set_piece_timer == 0.0 and ball.freeze:
			var human_taker := get_player_node(set_piece_taker_name) as CharacterBody3D
			if set_piece_active and human_taker != null and _has_human_controller(human_taker):
				return
			var shot_direction := set_piece_direction + Vector3(match_rng.randf_range(-0.3, 0.3), match_rng.randf_range(0.15, 0.48), 0.0) if set_piece_active else Vector3(match_rng.randf_range(-0.45, 0.45), match_rng.randf_range(0.15, 0.48), -signf(restart_position.z))
			var shot_velocity = shot_direction.normalized() * match_rng.randf_range(15.0, 23.0)
			if set_piece_active:
				var taker := get_player_node(set_piece_taker_name) as CharacterBody3D
				var taker_action := "clearance" if taker != null and taker.role == MatchManager.ROLE_GOALKEEPER else "shot"
				if taker != null:
					_capture_offside_positions(taker)
				start_ball_action.rpc(shot_velocity, 0.0, taker_action, set_piece_taker_name)
			else:
				start_ball_action.rpc(shot_velocity, match_rng.randf_range(-0.45, 0.45), "shot", "")
		return
	_resolve_player_contacts()
	if kickoff_team >= 0 and ball.freeze and not set_piece_active:
		_auto_kickoff(delta)
		return
	if ball.freeze:
		return
	_update_ball_trap(delta)
	if ball.global_position.y < -2.0:
		var drop_position := Vector3(
			clampf(last_ball_position.x, -FIELD_HALF_WIDTH + 2.0, FIELD_HALF_WIDTH - 2.0),
			BALL_RADIUS,
			clampf(last_ball_position.z, -FIELD_HALF_LENGTH + 2.0, FIELD_HALF_LENGTH - 2.0)
		)
		set_piece_timer = 0.0
		var nearest := _nearest_field_player(drop_position, -1)
		_start_free_kick(drop_position, nearest.team if nearest != null else MatchManager.TEAM_RED, "BALL RETURNED TO PLAY | MOUSE: AIM | D/S/W/A: KICK")
		return
	if knuckle_in_flight:
		if ball.linear_velocity.length() > 3.0 and ball_owner_name.is_empty():
			knuckle_time += delta
			ball.apply_central_force(_knuckle_force(knuckle_time))
		else:
			knuckle_in_flight = false
	if ball.linear_velocity.length() > 3.0:
		ball.apply_central_force(_magnus_force(ball.angular_velocity, ball.linear_velocity))
	if last_ball_position.z > RED_GOAL_LINE_Z and ball.global_position.z <= RED_GOAL_LINE_Z:
		if absf(ball.global_position.x) < GOAL_HALF_WIDTH and ball.global_position.y < GOAL_HEIGHT:
			_score_goal(_team_attacking_goal(-1.0))
			return
	if last_ball_position.z < BLUE_GOAL_LINE_Z and ball.global_position.z >= BLUE_GOAL_LINE_Z:
		if absf(ball.global_position.x) < GOAL_HALF_WIDTH and ball.global_position.y < GOAL_HEIGHT:
			_score_goal(_team_attacking_goal(1.0))
			return
	if absf(ball.global_position.x) > FIELD_HALF_WIDTH + BALL_RADIUS or absf(ball.global_position.z) > FIELD_HALF_LENGTH + BALL_RADIUS:
		_restart_at_six_yard(ball.global_position)
		return
	sync_timer += delta
	if sync_timer >= 0.05:
		sync_timer = 0.0
		sync_ball.rpc(ball.global_position, ball.rotation, ball.linear_velocity, ball.angular_velocity, ball_owner_name, last_ball_actor_name)
	last_ball_position = ball.global_position
	match_clock = maxf(0.0, match_clock - delta)
	if not second_half and match_clock <= float(MatchManager.match_duration_minutes * 30):
		_start_second_half()
		return
	clock_sync_timer += delta
	if clock_sync_timer >= 1.0:
		clock_sync_timer = 0.0
		sync_match_clock.rpc(match_clock)
	if match_clock <= 0.0:
		end_match.rpc(blue_score, red_score)
	_update_scoreboard()

func _clear_kicker_collision_exception() -> void:
	if is_instance_valid(last_kicker_collision) and is_instance_valid(ball):
		ball.remove_collision_exception_with(last_kicker_collision)
	last_kicker_collision = null

func _process(delta: float):
	if game_started and not is_instance_valid(local_selected_entity):
		_ensure_initial_local_selection()
	_process_selection_keys()
	_update_aim_indicator()
	if multiplayer.is_server() or ball == null or ball.freeze:
		return
	ball.global_position = ball.global_position.lerp(target_ball_position, minf(delta * 18.0, 1.0))
	ball.rotation = ball.rotation.lerp(target_ball_rotation, minf(delta * 14.0, 1.0))

func _process_selection_keys() -> void:
	var q_pressed := Input.is_key_pressed(KEY_Q)
	var g_pressed := Input.is_key_pressed(KEY_G)
	if game_started and MatchManager.local_team() >= 0:
		_follow_pass_receiver_selection()
		if q_pressed and Input.is_key_pressed(KEY_W):
			local_q_used_for_through = true
		if not q_pressed and local_q_held and not local_q_used_for_through:
			select_pass_receiver_or_nearest()
		if g_pressed and not local_g_held:
			if get_local_selected_player() and get_local_selected_player().role == MatchManager.ROLE_GOALKEEPER:
				select_nearest_local_player()
			else:
				select_local_keeper()
	if not q_pressed:
		local_q_used_for_through = false
	local_q_held = q_pressed
	local_g_held = g_pressed

func _follow_pass_receiver_selection() -> void:
	if ball_owner_name.is_empty():
		return
	var holder := get_player_node(ball_owner_name) as CharacterBody3D
	if holder == null:
		return
	if holder.name == pass_origin_name:
		return
	_clear_pass_selection()

func _clear_pass_selection() -> void:
	pass_origin_name = ""
	pass_receiver_name = ""
	pass_selection_until = 0

@rpc("authority", "call_local", "reliable")
func clear_pass_selection() -> void:
	_clear_pass_selection()

func _build_aim_indicator() -> void:
	if DisplayServer.get_name() == "headless":
		return
	aim_indicator_mesh = ImmediateMesh.new()
	aim_indicator = MeshInstance3D.new()
	aim_indicator.name = "BallAimArrow"
	aim_indicator.mesh = aim_indicator_mesh
	aim_indicator.top_level = true
	aim_indicator.global_transform = Transform3D.IDENTITY
	aim_indicator.visible = false
	aim_indicator_material = StandardMaterial3D.new()
	aim_indicator_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	aim_indicator_material.albedo_color = Color(1.0, 0.86, 0.12)
	aim_indicator_material.emission_enabled = true
	aim_indicator_material.emission = Color(0.9, 0.65, 0.04)
	add_child(aim_indicator)

func _update_aim_indicator() -> void:
	if aim_indicator == null or ball == null:
		return
	var player := get_local_selected_player()
	var aiming_set_piece: bool = set_piece_active and player != null and player.name == set_piece_taker_name and player.set_piece_aiming
	if not aiming_set_piece and (player == null or player.role != MatchManager.ROLE_PLAYER or not can_local_shoot()):
		aim_indicator.visible = false
		return
	var camera := player.get_node_or_null("Camera3D") as Camera3D
	if camera == null:
		aim_indicator.visible = false
		return
	var direction: Vector3 = -camera.global_transform.basis.z.normalized() if aiming_set_piece else player.match_action_direction()
	var start := ball.global_position + Vector3.UP * 0.2
	var length: float = 2.0 + player.shot_charge / 1.5 * 8.0
	var tip: Vector3 = start + direction * length
	var side := direction.cross(Vector3.UP).normalized() * 0.35
	aim_indicator_mesh.clear_surfaces()
	aim_indicator_mesh.surface_begin(Mesh.PRIMITIVE_LINES, aim_indicator_material)
	aim_indicator_mesh.surface_add_vertex(start)
	aim_indicator_mesh.surface_add_vertex(tip)
	aim_indicator_mesh.surface_add_vertex(tip)
	aim_indicator_mesh.surface_add_vertex(tip - direction * 0.7 + side)
	aim_indicator_mesh.surface_add_vertex(tip)
	aim_indicator_mesh.surface_add_vertex(tip - direction * 0.7 - side)
	aim_indicator_mesh.surface_end()
	aim_indicator.visible = true

func _restart_at_six_yard(out_position: Vector3):
	if absf(out_position.x) > FIELD_HALF_WIDTH + BALL_RADIUS \
		and absf(out_position.z) <= FIELD_HALF_LENGTH + BALL_RADIUS:
		_start_throw_in(out_position)
		return
	var end_sign := -1.0 if out_position.z < 0.0 else 1.0
	var defending_team := MatchManager.TEAM_BLUE if _own_half_sign(MatchManager.TEAM_BLUE) == end_sign else MatchManager.TEAM_RED
	var last_touch := get_player_node(last_ball_actor_name) as CharacterBody3D
	if last_touch != null and last_touch.team == defending_team:
		_start_corner_kick(out_position, defending_team)
		return
	var restart_z := end_sign * (FIELD_HALF_LENGTH - 5.5)
	var restart_x := clampf(out_position.x, -9.0, 9.0)
	var restart_spot := Vector3(restart_x, BALL_RADIUS, restart_z)
	var keeper: CharacterBody3D
	for child in players.get_children():
		var candidate := child as CharacterBody3D
		if candidate == null or candidate.role != MatchManager.ROLE_GOALKEEPER or candidate.team != defending_team:
			continue
		keeper = candidate
		break
	reset_ball.rpc(restart_spot, "GOAL KICK | MOUSE: AIM | D: CLEAR | 15 SEC")
	if keeper == null:
		push_error("Goal kick restart is missing a goalkeeper.")
	else:
		begin_set_piece.rpc(keeper.name, Vector3(restart_x, 0.0, restart_z + end_sign * 1.3), Vector3(0.0, 0.0, -end_sign), "goal_kick")
	kickoff_delay = 1.0

func _start_throw_in(out_position: Vector3) -> void:
	var last_touch := get_player_node(last_ball_actor_name) as CharacterBody3D
	var restarting_team := MatchManager.TEAM_RED if last_touch == null or last_touch.team == MatchManager.TEAM_BLUE else MatchManager.TEAM_BLUE
	var side_sign := signf(out_position.x)
	var location := Vector3(
		side_sign * (FIELD_HALF_WIDTH - 0.25),
		BALL_RADIUS,
		clampf(out_position.z, -FIELD_HALF_LENGTH + 0.75, FIELD_HALF_LENGTH - 0.75)
	)
	var taker := _nearest_field_player(location, restarting_team)
	reset_ball.rpc(location, "THROW-IN | MOUSE: AIM | D/S/W/A: KICK | 15 SEC")
	if taker == null:
		push_error("Throw-in restart is missing a field player for team %d." % restarting_team)
		return
	var direction := Vector3(-side_sign * 0.25, 0.0, _attack_sign(restarting_team)).normalized()
	begin_set_piece.rpc(taker.name, location + Vector3(-side_sign * 1.0, 0.0, 0.0), direction, "throw_in")
	kickoff_delay = 1.0

func _start_corner_kick(out_position: Vector3, defending_team: int) -> void:
	var attacking_team := MatchManager.TEAM_RED if defending_team == MatchManager.TEAM_BLUE else MatchManager.TEAM_BLUE
	var side_sign := -1.0 if out_position.x < 0.0 else 1.0
	var end_sign := -1.0 if out_position.z < 0.0 else 1.0
	var location := Vector3(
		side_sign * (FIELD_HALF_WIDTH - 0.75),
		BALL_RADIUS,
		end_sign * (FIELD_HALF_LENGTH - 0.75)
	)
	var taker := _nearest_field_player(location, attacking_team)
	reset_ball.rpc(location, "CORNER | MOUSE: AIM | D/S/W/A: KICK | 15 SEC")
	if taker == null:
		push_error("Corner restart is missing a field player for team %d." % attacking_team)
		return
	var direction := Vector3(-side_sign, 0.0, -end_sign * 0.3).normalized()
	begin_set_piece.rpc(
		taker.name,
		location - direction * 1.5,
		direction,
		"corner"
	)
	kickoff_delay = 1.0

@rpc("authority", "call_local", "reliable")
func begin_set_piece(taker_name: String, taker_position: Vector3, direction: Vector3, restart_kind: String) -> void:
	set_piece_active = true
	set_piece_taker_name = taker_name
	set_piece_direction = direction
	set_piece_kind = restart_kind
	var taker := get_player_node(taker_name) as CharacterBody3D
	if taker == null:
		push_error("Set piece references missing player %s." % taker_name)
		set_piece_active = false
		return
	taker.global_position = Vector3(taker_position.x, taker.global_position.y, taker_position.z)
	taker.velocity = Vector3.ZERO
	taker.rotation = Vector3(0.0, atan2(-direction.x, -direction.z), 0.0)
	if multiplayer.is_server() and restart_kind == "free_kick":
		_setup_free_kick_wall(taker)
	if multiplayer.is_server() and (restart_kind == "corner" or (restart_kind == "free_kick" and ball.global_position.z * _attack_sign(taker.team) > 0.0)):
		_setup_set_piece_formation(taker, restart_kind)
		_enforce_set_piece_spacing()
	if multiplayer.is_server() and restart_kind == "goal_kick":
		_setup_goal_kick_formation(taker)
		_enforce_set_piece_spacing()
	if multiplayer.is_server():
		_select_possession_holder(taker)
	if taker.controller_peer_id == multiplayer.get_unique_id() and taker.team == MatchManager.local_team():
		_set_local_selection(taker)
		taker.begin_set_piece_aim()
	else:
		get_parent().show_set_piece_view(taker)

func _clear_set_piece() -> void:
	if set_piece_active:
		var taker := get_player_node(set_piece_taker_name) as CharacterBody3D
		if taker != null:
			taker.end_set_piece_aim()
		get_parent().clear_set_piece_view()
	set_piece_active = false
	set_piece_taker_name = ""
	set_piece_kind = ""
	set_piece_wall.clear()
	set_piece_formation.clear()

func _setup_set_piece_formation(taker: CharacterBody3D, restart_kind: String) -> void:
	set_piece_formation.clear()
	var goal_sign := _attack_sign(taker.team)
	var attacking_targets := [
		Vector2(-14, 6), Vector2(-4, 6), Vector2(6, 6), Vector2(14, 9),
		Vector2(-14, 13), Vector2(-4, 13), Vector2(6, 13), Vector2(14, 18 if restart_kind == "corner" else 15)
	]
	_assign_set_piece_positions(taker, taker.team, goal_sign, attacking_targets)
	if restart_kind == "free_kick":
		var defending_team := MatchManager.TEAM_RED if taker.team == MatchManager.TEAM_BLUE else MatchManager.TEAM_BLUE
		var defending_targets := [
			Vector2(-18, 9), Vector2(-10, 9), Vector2(-1, 9), Vector2(9, 9), Vector2(18, 9),
			Vector2(-18, 15), Vector2(-10, 15), Vector2(0, 15), Vector2(10, 15), Vector2(18, 15)
		]
		_assign_set_piece_positions(taker, defending_team, goal_sign, defending_targets, 6)

func _setup_goal_kick_formation(taker: CharacterBody3D) -> void:
	set_piece_formation.clear()
	var goal_sign := _attack_sign(taker.team)
	var outlets := [
		Vector2(-18, 70), Vector2(-6, 66), Vector2(6, 66), Vector2(18, 70), Vector2(-10, 76), Vector2(10, 76)
	]
	_assign_set_piece_positions(taker, taker.team, goal_sign, outlets, 4)
	for child in players.get_children():
		var candidate := child as CharacterBody3D
		if candidate == null or candidate == taker or candidate.team == taker.team or candidate.role != MatchManager.ROLE_PLAYER:
			continue
		set_piece_formation[candidate.name] = Vector3(candidate.global_position.x, 0.0, candidate.global_position.z)

func _assign_set_piece_positions(taker: CharacterBody3D, team: int, goal_sign: float, targets: Array, limit := 8) -> void:
	var assigned := 0
	for target in targets:
		if assigned >= limit:
			break
		var position := Vector3(target.x, 0.0, goal_sign * (FIELD_HALF_LENGTH - target.y))
		var distance_to_ball := Vector2(position.x - ball.global_position.x, position.z - ball.global_position.z).length()
		if distance_to_ball < (FREE_KICK_DEFENDER_DISTANCE + 0.1 if team != taker.team else 2.7):
			continue
		var overlaps := false
		for placed in set_piece_formation.values():
			if position.distance_to(placed) < PLAYER_SEPARATION * 2.0:
				overlaps = true
				break
		for placed in set_piece_wall.values():
			if position.distance_to(placed) < PLAYER_SEPARATION * 2.0:
				overlaps = true
				break
		if overlaps:
			continue
		var nearest: CharacterBody3D
		var nearest_distance := INF
		for child in players.get_children():
			var candidate := child as CharacterBody3D
			if candidate == null or candidate == taker or candidate.team != team or candidate.role != MatchManager.ROLE_PLAYER \
				or set_piece_wall.has(candidate.name) or set_piece_formation.has(candidate.name):
				continue
			var distance := candidate.global_position.distance_squared_to(position)
			if distance < nearest_distance:
				nearest = candidate
				nearest_distance = distance
		if nearest == null:
			break
		set_piece_formation[nearest.name] = position
		assigned += 1

func _setup_free_kick_wall(taker: CharacterBody3D) -> void:
	set_piece_wall.clear()
	var attack_sign := _attack_sign(taker.team)
	var ball_position := ball.global_position
	var progress := ball_position.z * attack_sign
	if progress <= 0.0:
		return
	var distance_x := maxf(absf(ball_position.x) - PENALTY_AREA_HALF_WIDTH, 0.0)
	var distance_z := maxf(FIELD_HALF_LENGTH - PENALTY_AREA_DEPTH - progress, 0.0)
	var wall_size := 4 if Vector2(distance_x, distance_z).length() <= FREE_KICK_WALL_NEAR_AREA else 1
	var defenders: Array[CharacterBody3D] = []
	for child in players.get_children():
		var candidate := child as CharacterBody3D
		if candidate != null and candidate.team != taker.team and candidate.role == MatchManager.ROLE_PLAYER:
			defenders.append(candidate)
	defenders.sort_custom(func(a: CharacterBody3D, b: CharacterBody3D) -> bool:
		return a.global_position.distance_squared_to(ball_position) < b.global_position.distance_squared_to(ball_position)
	)
	wall_size = mini(wall_size, defenders.size())
	var toward_goal := Vector3(0.0, 0.0, attack_sign * FIELD_HALF_LENGTH) - ball_position
	toward_goal.y = 0.0
	toward_goal = toward_goal.normalized()
	var sideways := toward_goal.cross(Vector3.UP)
	for index in range(wall_size):
		var offset := float(index) - float(wall_size - 1) * 0.5
		var wall_direction := (toward_goal * FREE_KICK_DEFENDER_DISTANCE + sideways * offset * PLAYER_SEPARATION).normalized()
		var target := ball_position + wall_direction * (FREE_KICK_DEFENDER_DISTANCE + 0.1)
		target.x = clampf(target.x, -FIELD_HALF_WIDTH + 0.5, FIELD_HALF_WIDTH - 0.5)
		target.z = clampf(target.z, -FIELD_HALF_LENGTH + 0.5, FIELD_HALF_LENGTH - 0.5)
		set_piece_wall[defenders[index].name] = Vector3(target.x, 0.0, target.z)

func _enforce_set_piece_spacing() -> void:
	if not set_piece_active:
		return
	var taker := get_player_node(set_piece_taker_name) as CharacterBody3D
	if taker == null:
		return
	var restart := ball.global_position
	for child in players.get_children():
		var candidate := child as CharacterBody3D
		if candidate == null or candidate == taker:
			continue
		var position := candidate.global_position
		if set_piece_formation.has(candidate.name):
			var formation_position: Vector3 = set_piece_formation[candidate.name]
			candidate.global_position = Vector3(formation_position.x, candidate.global_position.y, formation_position.z)
			candidate.velocity = Vector3.ZERO
			candidate.match_movement_velocity = Vector3.ZERO
			continue
		if set_piece_wall.has(candidate.name):
			var wall_position: Vector3 = set_piece_wall[candidate.name]
			candidate.global_position = Vector3(wall_position.x, candidate.global_position.y, wall_position.z)
			candidate.velocity = Vector3.ZERO
			candidate.match_movement_velocity = Vector3.ZERO
			candidate.rotation.y = atan2(wall_position.x - ball.global_position.x, wall_position.z - ball.global_position.z)
			continue
		if set_piece_kind in ["free_kick", "penalty"]:
			if candidate.team == taker.team:
				continue
			var away := Vector3(position.x - restart.x, 0.0, position.z - restart.z)
			if away.length() >= FREE_KICK_DEFENDER_DISTANCE:
				continue
			if away.length_squared() < 0.0001:
				away = Vector3(-set_piece_direction.z, 0.0, set_piece_direction.x)
			var moved := restart + away.normalized() * (FREE_KICK_DEFENDER_DISTANCE + 0.1)
			position.x = clampf(moved.x, -FIELD_HALF_WIDTH + 0.5, FIELD_HALF_WIDTH - 0.5)
			position.z = clampf(moved.z, -FIELD_HALF_LENGTH + 0.5, FIELD_HALF_LENGTH - 0.5)
		elif set_piece_kind == "goal_kick":
			var goal_sign := signf(restart.z)
			var in_penalty_area := absf(position.x) < PENALTY_AREA_HALF_WIDTH + 0.5 \
				and absf(position.z - goal_sign * FIELD_HALF_LENGTH) < PENALTY_AREA_DEPTH + 0.5
			if not in_penalty_area:
				continue
			position.z = goal_sign * (FIELD_HALF_LENGTH - PENALTY_AREA_DEPTH - 0.75)
		elif set_piece_kind in ["throw_in", "corner"] and candidate.team != taker.team:
			var minimum_distance := 2.0 if set_piece_kind == "throw_in" else 9.15
			var away := Vector3(position.x - restart.x, 0.0, position.z - restart.z)
			if away.length() >= minimum_distance:
				continue
			if away.length_squared() < 0.0001:
				away = Vector3(-set_piece_direction.z, 0.0, set_piece_direction.x)
			var moved := restart + away.normalized() * (minimum_distance + 0.1)
			position.x = clampf(moved.x, -FIELD_HALF_WIDTH + 0.5, FIELD_HALF_WIDTH - 0.5)
			position.z = clampf(moved.z, -FIELD_HALF_LENGTH + 0.5, FIELD_HALF_LENGTH - 0.5)
		if not position.is_equal_approx(candidate.global_position):
			candidate.global_position = position
func _resolve_player_contacts():
	var field_players: Array[Node3D] = []
	for child in players.get_children():
		if child is CharacterBody3D:
			field_players.append(child as Node3D)
	for first_index in range(field_players.size()):
		var first = field_players[first_index]
		for second_index in range(first_index + 1, field_players.size()):
			var second = field_players[second_index]
			var separation = second.global_position - first.global_position
			separation.y = 0.0
			var distance: float = separation.length()
			if distance >= PLAYER_SEPARATION:
				continue
			var normal: Vector3
			if distance < 0.001:
				normal = Vector3.RIGHT if String(first.name) < String(second.name) else Vector3.LEFT
			else:
				normal = separation / distance
			var correction := normal * (PLAYER_SEPARATION - distance) * 0.5
			first.global_position -= correction
			second.global_position += correction
			first.global_position.x = clampf(first.global_position.x, -FIELD_HALF_WIDTH + 0.5, FIELD_HALF_WIDTH - 0.5)
			first.global_position.z = clampf(first.global_position.z, -FIELD_HALF_LENGTH + 0.5, FIELD_HALF_LENGTH - 0.5)
			second.global_position.x = clampf(second.global_position.x, -FIELD_HALF_WIDTH + 0.5, FIELD_HALF_WIDTH - 0.5)
			second.global_position.z = clampf(second.global_position.z, -FIELD_HALF_LENGTH + 0.5, FIELD_HALF_LENGTH - 0.5)
			if first.team == second.team:
				continue
			var first_id: String = first.name
			var second_id: String = second.name
			var pair_key := "%s:%s" % [first_id, second_id] if first_id < second_id else "%s:%s" % [second_id, first_id]
			var now = Time.get_ticks_msec()
			if contact_cooldowns.get(pair_key, 0) > now:
				continue
			contact_cooldowns[pair_key] = now + 180
			var shove = normal * (1.0 + (PLAYER_SEPARATION - distance) * 2.0)
			_apply_player_impulse(first_id, -shove)
			_apply_player_impulse(second_id, shove)

func _apply_player_impulse(actor_name: String, impulse: Vector3):
	var player := get_player_node(actor_name) as CharacterBody3D
	if player == null:
		return
	player.apply_contact_impulse_local(impulse)

var target_ball_position := BALL_START
var target_ball_rotation := Vector3.ZERO

@rpc("authority", "call_remote", "unreliable_ordered")
func sync_ball(position: Vector3, rotation: Vector3, _linear_velocity: Vector3, _angular_velocity: Vector3, owner_name: String, last_touch_name: String):
	target_ball_position = position
	target_ball_rotation = rotation
	remote_ball_speed = _linear_velocity.length()
	ball_owner_name = owner_name
	last_ball_actor_name = last_touch_name
	if ball.freeze:
		ball.global_position = position
		ball.rotation = rotation

@rpc("authority", "call_remote", "unreliable_ordered")
func sync_match_clock(seconds_remaining: float):
	match_clock = seconds_remaining
	_update_scoreboard()

func _score_goal(team: int):
	if goal_celebration_active:
		return
	goal_celebration_active = true
	if team == MatchManager.TEAM_BLUE:
		blue_score += 1
	else:
		red_score += 1
	var goal_side := MatchManager.TEAM_BLUE if _attack_sign(team) > 0.0 else MatchManager.TEAM_RED
	shake_nets.rpc(goal_side)
	var goal_ball_position := ball.global_position
	var default_damp := ball.linear_damp
	ball.linear_damp = GOAL_NET_DAMP
	get_tree().create_timer(GOAL_NET_SETTLE_TIME).timeout.connect(_finish_goal_ball.bind(goal_ball_position, default_damp))
	show_score.rpc(blue_score, red_score, "GOOOL!")
	var scorer := get_player_node(last_ball_actor_name) as CharacterBody3D
	if scorer == null or scorer.team != team or scorer.role != MatchManager.ROLE_PLAYER:
		scorer = _nearest_field_player(ball.global_position, team)
	if scorer != null:
		focus_goal_scorer_camera.rpc(scorer.name)
	kickoff_delay = 0.0
	set_piece_timer = 0.0
	kickoff_team = MatchManager.TEAM_BLUE if team == MatchManager.TEAM_RED else MatchManager.TEAM_RED
	var celebrations := FOOTBALL_MODEL_UTILS.GOAL_CELEBRATION_SCENES.keys()
	var celebration: StringName = celebrations[match_rng.randi_range(0, celebrations.size() - 1)]
	var celebration_duration := 0.0
	var teammates: Array[CharacterBody3D] = []
	for child in players.get_children():
		var player := child as CharacterBody3D
		if player == null or player.role != MatchManager.ROLE_PLAYER or player.team != team or player == scorer:
			continue
		teammates.append(player)
	if scorer == null:
		push_error("Goal celebration has no scoring player.")
	else:
		teammates.sort_custom(func(a: CharacterBody3D, b: CharacterBody3D) -> bool:
			return a.global_position.distance_squared_to(scorer.global_position) < b.global_position.distance_squared_to(scorer.global_position))
		if teammates.size() < 3:
			push_error("Goal celebration requires three teammates.")
		var participating := PackedStringArray()
		for i in range(mini(3, teammates.size())):
			participating.append(teammates[i].name)
		start_goal_celebration.rpc(team, scorer.name, celebration, participating)
		celebration_duration = scorer.goal_celebration_duration(celebration)
		var inward := Vector3(-scorer.global_position.x, 0.0, -scorer.global_position.z).normalized()
		if inward.is_zero_approx():
			inward = Vector3.FORWARD
		for i in range(participating.size()):
			var player := teammates[i]
			var target := scorer.global_position + inward.rotated(Vector3.UP, float(i - 1) * 1.05) * 1.35
			target.x = clampf(target.x, -FIELD_HALF_WIDTH + 0.5, FIELD_HALF_WIDTH - 0.5)
			target.z = clampf(target.z, -FIELD_HALF_LENGTH + 0.5, FIELD_HALF_LENGTH - 0.5)
			target.y = player.global_position.y
			var direction := target - player.global_position
			direction.y = 0.0
			if not direction.is_zero_approx():
				player.rotation.y = atan2(-direction.x, -direction.z)
			var travel_time: float = maxf(direction.length() / player.SPRINT_SPEED, 0.1)
			celebration_duration = maxf(celebration_duration, travel_time + player.goal_celebration_duration(&"goal_victory"))
			var tween := create_tween()
			celebration_tweens.append(tween)
			tween.tween_property(player, "global_position", target, travel_time)
			tween.tween_callback(_celebration_teammate_arrived.bind(String(player.name), String(scorer.name)))
	if celebration_duration > 0.0:
		await get_tree().create_timer(celebration_duration + 0.2).timeout
	if not is_inside_tree():
		return
	restore_goal_camera.rpc()
	reset_ball.rpc(BALL_START, "KICK-OFF")
	kickoff_delay = 0.0
	set_piece_timer = 0.0
	reset_players_for_kickoff.rpc(kickoff_team)
	_auto_kickoff(15.0)

@rpc("authority", "call_local", "reliable")
func focus_goal_scorer_camera(player_name: String):
	var match_world := get_parent()
	if match_world == null or not match_world.has_method("focus_goal_scorer"):
		push_error("The match world cannot focus the goal scorer camera.")
		return
	match_world.call("focus_goal_scorer", player_name)

@rpc("authority", "call_local", "reliable")
func restore_goal_camera():
	var match_world := get_parent()
	if match_world == null or not match_world.has_method("restore_stadium_camera"):
		push_error("The match world cannot restore the stadium camera.")
		return
	match_world.call("restore_stadium_camera")

@rpc("authority", "call_local", "reliable")
func start_goal_celebration(team: int, scorer_name: String, animation: StringName, teammates: PackedStringArray):
	goal_celebration_active = true
	for child in players.get_children():
		var player := child as CharacterBody3D
		if player == null or player.role != MatchManager.ROLE_PLAYER:
			continue
		if player.team == team and player.name == scorer_name:
			player.start_goal_celebration_local(animation)
		elif player.team == team and teammates.has(player.name):
			player.goal_celebration_active = true
			player._play_animation("run")
		else:
			player.pause_for_goal_celebration_local()

func _celebration_teammate_arrived(player_name: String, scorer_name: String) -> void:
	if not goal_celebration_active:
		return
	var player := get_player_node(player_name) as CharacterBody3D
	var scorer := get_player_node(scorer_name) as CharacterBody3D
	if player == null or scorer == null:
		return
	var direction := scorer.global_position - player.global_position
	direction.y = 0.0
	if not direction.is_zero_approx():
		player.rotation.y = atan2(-direction.x, -direction.z)
	play_teammate_victory.rpc(player_name)

@rpc("authority", "call_local", "reliable")
func play_teammate_victory(player_name: String) -> void:
	var player := get_player_node(player_name) as CharacterBody3D
	if player != null and goal_celebration_active:
		player.start_goal_celebration_local(&"goal_victory")

@rpc("authority", "call_local", "reliable")
func reset_players_for_kickoff(team_with_kickoff: int):
	goal_celebration_active = false
	kickoff_team = team_with_kickoff
	for tween in celebration_tweens:
		if tween.is_valid():
			tween.kill()
	celebration_tweens.clear()
	var kickoff_taker: CharacterBody3D
	for child in players.get_children():
		if not child is CharacterBody3D or child.role != MatchManager.ROLE_PLAYER:
			continue
		var player := child as CharacterBody3D
		player.stop_goal_celebration_local()
		var player_team: int = player.team
		var team_sign := _own_half_sign(player_team)
		var is_kickoff_player: bool = player_team == team_with_kickoff and player.field_slot == 8
		var team_name := "Blue" if player_team == MatchManager.TEAM_BLUE else "Red"
		var spawn_marker := get_node_or_null("../MatchEnvironment/PlayerSpawns/%sFieldPlayer%d" % [team_name, player.field_slot]) as Marker3D

		var formation_spawn := MatchManager.match_formation_position(player_team, player.field_slot)
		if spawn_marker:
			formation_spawn = spawn_marker.global_position
		formation_spawn.y = 0.0
		formation_spawn.z = team_sign * maxf(absf(formation_spawn.z), 8.0)
		if is_kickoff_player:
			kickoff_taker = player
			player.global_position = Vector3(0.0, 0.0, team_sign * 0.85)
			player.rotation.y = 0.0 if _attack_sign(player_team) < 0.0 else PI
		else:
			if spawn_marker:
				player.global_position = formation_spawn
				player.global_rotation.y = spawn_marker.global_rotation.y + (PI if second_half else 0.0)
			else:
				player.global_position = formation_spawn
				player.rotation.y = 0.0 if _attack_sign(player_team) < 0.0 else PI
		player.velocity = Vector3.ZERO
		player.match_movement_velocity = Vector3.ZERO
		player.contact_impulse = Vector3.ZERO
		player.spawn_position = formation_spawn
	if multiplayer.is_server() and kickoff_taker != null:
		_select_possession_holder(kickoff_taker)

func _start_second_half() -> void:
	begin_second_half.rpc()
	reset_ball.rpc(BALL_START, "HALF TIME")
	kickoff_team = MatchManager.TEAM_BLUE
	kickoff_delay = 3.0
	set_piece_timer = 0.0
	reset_players_for_kickoff.rpc(kickoff_team)

@rpc("authority", "call_local", "reliable")
func begin_second_half() -> void:
	second_half = true
	for child in players.get_children():
		var keeper := child as CharacterBody3D
		if keeper == null or keeper.role != MatchManager.ROLE_GOALKEEPER:
			continue
		keeper.global_position.z = _own_half_sign(keeper.team) * (FIELD_HALF_LENGTH - 3.0)
		keeper.global_position.x = 0.0
		keeper.rotation.y = 0.0 if _attack_sign(keeper.team) < 0.0 else PI
		keeper.spawn_position = keeper.global_position
		keeper.velocity = Vector3.ZERO

@rpc("authority", "call_local", "reliable")
func shake_nets(defending_team: int):
	var net_parts: Array = goal_nets.get(defending_team, [])
	if net_parts.is_empty():
		push_error("Goal net for defending team %d is not available to shake." % defending_team)
		return
	for net_part in net_parts:
		if net_part is Node3D:
			_shake_goal_net(net_part)

func _finish_goal_ball(restart_position: Vector3, default_damp: float) -> void:
	if ball == null:
		return
	ball.linear_damp = default_damp
	reset_ball.rpc(restart_position, "GOOOL!")

func _shake_goal_net(net: Node3D):
	var tween := create_tween()
	var origin := net.position
	var origin_rotation := net.rotation
	for _index in range(4):
		tween.tween_property(net, "position:x", origin.x + 0.4, 0.09)
		tween.parallel().tween_property(net, "position:z", origin.z + 0.25, 0.09)
		tween.parallel().tween_property(net, "rotation:y", origin_rotation.y + deg_to_rad(8.0), 0.09)
		tween.tween_property(net, "position:x", origin.x - 0.3, 0.09)
		tween.parallel().tween_property(net, "position:z", origin.z - 0.2, 0.09)
		tween.parallel().tween_property(net, "rotation:y", origin_rotation.y - deg_to_rad(6.0), 0.09)
	tween.tween_property(net, "position", origin, 0.3)
	tween.parallel().tween_property(net, "rotation", origin_rotation, 0.3)

@rpc("authority", "call_local", "reliable")
func show_score(blue: int, red: int, message: String):
	blue_score = blue
	red_score = red
	if action_label:
		action_label.text = message
	if message == "GOOOL!":
		match_audio.play_event("goal")
		match_audio.play_event("net")
	_update_scoreboard()

@rpc("authority", "call_local", "reliable")
func end_match(blue: int, red: int):
	game_started = false
	match_audio.play_event("whistle")
	match_audio.play_event("winner")
	if match_end_label:
		match_end_label.text = "ROBOT WINS" if blue > red else ("HUMAN WINS" if red > blue else "DRAW")
		match_end_label.visible = true
	if waiting_label:
		waiting_label.visible = true
		waiting_label.text = "MATCH OVER\n" + match_end_label.text

func _on_match_state_changed(ready: bool):
	game_started = ready
	if ready and multiplayer.is_server():
		sync_match_clock.rpc(match_clock)
		if kickoff_team < 0 and blue_score + red_score == 0 and ball != null and ball.global_position.distance_to(BALL_START) < 0.5:
			kickoff_team = MatchManager.TEAM_RED
	if not ready:
		_clear_pass_selection()
		selected_entity_by_peer.clear()
		controller_input_by_peer.clear()
		possession_selection_revision_by_peer.clear()
		local_possession_selection_revision = 0
		if is_instance_valid(local_selected_entity):
			local_selected_entity._set_local_selected(false)
		local_selected_entity = null
	
	if waiting_label:
		waiting_label.visible = not ready
		waiting_label.text = ("Waiting for both team captains." if MatchManager.match_multiplayer else "Waiting for a HUMAN player. The ROBOT team is controlled by the computer.") if not ready else ""
	if action_label:
		if not ready:
			action_label.text = ""
		else:
			action_label.text = "Arrows: move | E: sprint | D: shoot/tackle | S: short pass | A: long pass/sliding tackle | W: through ball | Q+W: lofted through ball | C: mark | Q: receiver/nearest player | G: goalkeeper"
	if not ready and ball:
		ball.freeze = true
		ball.position = BALL_START
		ball.linear_velocity = Vector3.ZERO
		ball.angular_velocity = Vector3.ZERO
	_update_scoreboard()

func prepare_initial_kickoff() -> void:
	if not multiplayer.is_server() or not game_started or blue_score + red_score != 0:
		return
	if kickoff_team < 0 or ball == null or ball.global_position.distance_to(BALL_START) >= 0.5:
		return
	while _players_entering() and game_started:
		await get_tree().physics_frame
	if not multiplayer.is_server() or not game_started or ball == null:
		return
	restart_position = BALL_START
	kickoff_wait = 0.0
	reset_players_for_kickoff.rpc(kickoff_team)

func _players_entering() -> bool:
	for child in players.get_children():
		if child is CharacterBody3D and child.entrance_active:
			return true
	return false

func _ensure_initial_local_selection() -> void:
	var team := MatchManager.local_team()
	if team < 0:
		return
	var available := 0
	for child in players.get_children():
		if child is CharacterBody3D and child.team == team and child.role == MatchManager.ROLE_PLAYER:
			available += 1
	if available >= MatchManager.MAX_FIELD_PLAYERS_PER_TEAM:
		select_nearest_local_player()

func _on_role_selection_rejected(message: String):
	MatchManager.last_rejection = message
	MatchManager.disconnect_client()
	get_tree().change_scene_to_file("res://lobby.tscn")

func _update_scoreboard():
	if scoreboard_home_score:
		scoreboard_home_score.text = str(red_score)
		scoreboard_away_score.text = str(blue_score)
		scoreboard_clock.text = "%02d:%02d" % [int(match_clock) / 60, int(match_clock) % 60]

func update_charge(amount: float, charging: bool, curve: float, action: String = ""):
	if power_bar:
		var selected := get_local_selected_player()
		power_bar.visible = charging and game_started and selected != null and (selected.role == MatchManager.ROLE_PLAYER or set_piece_active)
		power_bar.value = amount
	if action_label and charging and not action.is_empty():
		var action_names := {"shot": "SHOT", "power_shot": "POWER SHOT", "pass": "SHORT PASS", "through": "THROUGH BALL", "lofted_through": "LOFTED THROUGH BALL", "cross": "LONG PASS"}
		action_label.text = "%s POWER: %d%%" % [action_names.get(action, "KICK"), roundi(amount / 1.5 * 100.0)]
	if action_label and charging and absf(curve) > 0.05:
		action_label.text = "CURVE: %s" % ("RIGHT" if curve > 0.0 else "LEFT")

func get_player_node(node_id: Variant) -> CharacterBody3D:
	if node_id == null:
		return null
	var id_str := String(node_id)
	if id_str.is_empty():
		return null
	return players.get_node_or_null(NodePath(id_str)) as CharacterBody3D
