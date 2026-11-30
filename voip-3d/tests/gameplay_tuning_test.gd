extends SceneTree

func _initialize() -> void:
	var failures: PackedStringArray = []
	var relaxed := GameplayTuning.first_touch_context_penalty(6.0, 0.5, 0.5, 2.0, 1.0)
	var pressed := GameplayTuning.first_touch_context_penalty(0.4, 0.5, 0.5, 14.0, -1.0)
	if not (relaxed == 0.0 and pressed > 0.0 and pressed <= 0.25):
		failures.append("first-touch penalty relaxed=%s pressed=%s" % [relaxed, pressed])
	if GameplayTuning.evaluate_advantage(1000, 0, true) != GameplayTuning.ADVANTAGE_RECALL_FOUL:
		failures.append("advantage was not recalled after possession was lost")
	if GameplayTuning.evaluate_advantage(1000, 0, false) != GameplayTuning.ADVANTAGE_CONTINUE:
		failures.append("advantage was recalled while the fouled team kept the ball")
	if GameplayTuning.evaluate_advantage(500, 0, true) != GameplayTuning.ADVANTAGE_CONTINUE:
		failures.append("advantage was recalled before the 600 ms window")
	if GameplayTuning.evaluate_advantage(3600, 0, false) != GameplayTuning.ADVANTAGE_PLAYED_OUT:
		failures.append("advantage was not played out after 3500 ms")
	if not GameplayTuning.is_goal_mouth_threat(0.0, 0.5, 3.66, 2.44, 1.0):
		failures.append("centred low shot was not a goal mouth threat")
	if GameplayTuning.is_goal_mouth_threat(4.0, 0.5, 3.66, 2.44, 1.0):
		failures.append("shot wide of the posts was a goal mouth threat")
	if GameplayTuning.is_goal_mouth_threat(0.0, 3.0, 3.66, 2.44, 1.0):
		failures.append("shot over the bar was a goal mouth threat")
	if not failures.is_empty():
		push_error("gameplay tuning test failed: %s" % "; ".join(failures))
		quit(1)
		return
	print("PASS: gameplay tuning penalty, advantage and goal mouth rules")
	quit(0)
