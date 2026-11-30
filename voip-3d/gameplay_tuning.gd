class_name GameplayTuning
extends RefCounted

# Ported from League-Soccer src/onthepitch/gameplaytuning.hpp (GetFirstTouchContextPenalty).

# Extra error for a first touch under close pressure, from a fast ball arriving from outside the
# player's view, or from poor condition. Returns 0..0.25.
static func first_touch_context_penalty(opponent_distance: float, calmness: float, balance: float,
		incoming_ball_speed: float, incoming_facing_alignment: float, player_condition := 3) -> float:
	var pressure := clampf((1.6 - opponent_distance) / 1.2, 0.0, 1.0)
	var composure := clampf(calmness * 0.65 + balance * 0.35, 0.0, 1.0)
	var ball_pace := clampf((incoming_ball_speed - 4.0) / 10.0, 0.0, 1.0)
	var blind_side := clampf((0.25 - incoming_facing_alignment) / 1.25, 0.0, 1.0)
	var pressure_penalty := pressure * (1.0 - composure * 0.65) * 0.10
	var orientation_penalty := ball_pace * blind_side * (1.0 - composure * 0.4) * 0.10
	var condition_mod := (3 - player_condition) * 0.03
	return clampf(pressure_penalty + orientation_penalty + condition_mod, 0.0, 0.25)

const ADVANTAGE_CONTINUE := 0
const ADVANTAGE_RECALL_FOUL := 1
const ADVANTAGE_PLAYED_OUT := 2

# Times in milliseconds. A foul is recalled if possession is lost after 600 ms of advantage,
# and is discarded after 3500 ms regardless.
static func evaluate_advantage(now_ms: int, foul_at_ms: int, possession_lost: bool) -> int:
	var elapsed_ms := now_ms - foul_at_ms
	if elapsed_ms > 3500:
		return ADVANTAGE_PLAYED_OUT
	if elapsed_ms > 600 and possession_lost:
		return ADVANTAGE_RECALL_FOUL
	return ADVANTAGE_CONTINUE

static func is_goal_mouth_threat(lateral_position: float, ball_height: float, goal_half_width: float,
		goal_height: float, anticipation_factor: float) -> bool:
	var anticipation := maxf(anticipation_factor, 1.0)
	var anticipated_half_width := goal_half_width * anticipation
	var anticipated_height := goal_height + 0.11 + (anticipation - 1.0) * 0.25
	return absf(lateral_position) <= anticipated_half_width and ball_height >= 0.0 and ball_height <= anticipated_height
