class_name TeamTactics
extends RefCounted
## A team's tactical instructions and the numbers the AI derives from them.
##   mentality: 0 defensive, 1 balanced, 2 attacking
##   style:     0 balanced, 1 possession, 2 counter-attack, 3 direct
##   pressing:  0 low block, 1 mid block, 2 high press
## `live()` returns the instructions adjusted for the score and the time left
## (chasing a game late → more attacking / pressing; protecting a lead late →
## deeper and more patient).

const PRESETS := ["Balanced", "Possession", "Counter-attack", "High press", "Low block", "All-out attack", "Park the bus"]
const MENTALITY_NAMES := ["Defensive", "Balanced", "Attacking"]
const STYLE_NAMES := ["Balanced", "Possession", "Counter-attack", "Direct"]
const PRESS_NAMES := ["Low block", "Mid block", "High press"]

var mentality := 1
var style := 0
var pressing := 1
## Shape width multiplier in possession (0.8 narrow .. 1.1 very wide).
var width := 1.0
var preset_name := "Balanced"
var adjusted_reason := ""


static func preset(name: String) -> TeamTactics:
	var t := TeamTactics.new()
	t.preset_name = name
	match name:
		"Possession":
			t.style = 1
			t.pressing = 2
			t.width = 1.05
		"Counter-attack":
			t.style = 2
			t.pressing = 0
			t.mentality = 1
			t.width = 0.95
		"High press":
			t.pressing = 2
			t.mentality = 2
		"Low block":
			t.pressing = 0
			t.mentality = 0
			t.style = 2
			t.width = 0.9
		"All-out attack":
			t.mentality = 2
			t.pressing = 2
			t.style = 3
			t.width = 1.1
		"Park the bus":
			t.mentality = 0
			t.pressing = 0
			t.style = 3
			t.width = 0.85
		_:
			t.preset_name = "Balanced"
	return t


func copy() -> TeamTactics:
	var t := TeamTactics.new()
	t.mentality = mentality
	t.style = style
	t.pressing = pressing
	t.width = width
	t.preset_name = preset_name
	return t


## Instructions adjusted for the match situation. `goal_diff` is from this
## team's point of view; `time_left` in 0..1 of the whole match.
func live(goal_diff: int, time_left: float) -> TeamTactics:
	var t := copy()
	t.adjusted_reason = ""
	if time_left < 0.33 and goal_diff < 0:
		# Chasing the game.
		t.mentality = mini(2, mentality + (2 if time_left < 0.12 else 1))
		t.pressing = mini(2, pressing + 1)
		if time_left < 0.12:
			t.style = 3
		t.adjusted_reason = "chasing the game"
	elif time_left < 0.25 and goal_diff > 0:
		# Protecting a lead.
		t.mentality = maxi(0, mentality - 1)
		t.pressing = maxi(0, pressing - (1 if time_left < 0.12 or goal_diff == 1 else 0))
		if style != 2:
			t.style = 1 if goal_diff >= 2 else style
		t.adjusted_reason = "protecting the lead"
	return t


# ------------------------------------------------------------------ derived numbers
## Highest defensive line when defending, metres from the halfway line in the
## team's attack frame (negative = own half).
func defending_line_max() -> float:
	return [-30.0, -17.0, -6.0][pressing] + [-3.0, 0.0, 2.0][mentality]


## How far behind the ball the defensive line drops when defending.
func line_drop() -> float:
	return [16.0, 13.0, 10.0][pressing]


## Highest line in possession.
func attacking_line_max() -> float:
	return [-14.0, -4.0, 6.0][mentality]


## Vertical distance from back line to forwards when defending / attacking.
func block_length(attacking: bool) -> float:
	if attacking:
		return [40.0, 45.0, 50.0][mentality]
	return [27.0, 31.0, 36.0][pressing]


## The carrier is engaged when he is closer to our goal than this (position
## along our attack direction); further up the pitch the presser only
## contains. A high press engages everywhere.
func press_zone() -> float:
	return [-10.0, 15.0, 60.0][pressing]


## Extra players pressing around the ball (cutting lanes) beyond presser + cover.
func press_extra() -> int:
	return [0, 0, 1][pressing]


## Seconds over which the shape transitions to the attacking one.
func attack_transition_time() -> float:
	return [3.5, 2.5, 1.6][mentality] * (0.8 if style == 2 else 1.0)


## Pass decision weights.
func progress_weight() -> float:
	return [1.0, 0.75, 1.35, 1.25][style] * [0.85, 1.0, 1.15][mentality]


func risk_weight() -> float:
	return [1.0, 1.4, 0.8, 0.7][style] * [1.2, 1.0, 0.85][mentality]


## Minimum shot quality before shooting is preferred over keeping the ball.
func shot_threshold() -> float:
	return [0.08, 0.1, 0.07, 0.065][style] * [1.15, 1.0, 0.85][mentality]


## Number of players making forward runs at once.
func max_runners() -> int:
	return [1, 2, 3][mentality] + (1 if style == 2 else 0)


func wide_backs_overlap() -> bool:
	return mentality >= 1 and style != 2


func describe() -> String:
	return "%s · %s · %s" % [MENTALITY_NAMES[mentality], STYLE_NAMES[style], PRESS_NAMES[pressing]]
