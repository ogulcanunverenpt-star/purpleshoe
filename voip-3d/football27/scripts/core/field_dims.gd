class_name FieldDims
extends RefCounted
## Regulation pitch geometry (IFAB Laws of the Game, metres).
## World axes: +X runs toward the "right" goal (side = +1), +Z toward the near
## (broadcast camera) touchline, +Y is up. The centre spot is the origin.

const LENGTH := 105.0
const WIDTH := 68.0
const HALF_LENGTH := LENGTH * 0.5
const HALF_WIDTH := WIDTH * 0.5
const LINE_WIDTH := 0.12

const GOAL_WIDTH := 7.32          # between inner edges of the posts
const GOAL_HEIGHT := 2.44         # ground to lower edge of the crossbar
const GOAL_DEPTH := 2.0           # net depth behind the line
const POST_RADIUS := 0.06         # 12 cm posts, same as the line width

const GOAL_AREA_DEPTH := 5.5
const GOAL_AREA_WIDTH := 18.32
const PENALTY_AREA_DEPTH := 16.5
const PENALTY_AREA_WIDTH := 40.32
const PENALTY_SPOT_DIST := 11.0
const CENTRE_CIRCLE_RADIUS := 9.15
const CORNER_ARC_RADIUS := 1.0
const BOARD_OFFSET := 4.0         # advertising boards beyond the lines


static func goal_centre(side: int) -> Vector3:
	return Vector3(side * HALF_LENGTH, 0.0, 0.0)


## Centre of the goal post on the given side (+1 / -1) and post (+1 / -1 along Z).
static func post_base(side: int, post: int) -> Vector3:
	return Vector3(side * (HALF_LENGTH - POST_RADIUS), 0.0, post * (GOAL_WIDTH * 0.5 + POST_RADIUS))


## True when the whole ball has crossed the goal line between the posts and under the bar.
static func is_goal(pos: Vector3, radius: float, side: int) -> bool:
	if side * pos.x <= HALF_LENGTH + radius:
		return false
	if side * pos.x > HALF_LENGTH + GOAL_DEPTH + radius:
		return false
	return absf(pos.z) < GOAL_WIDTH * 0.5 and pos.y < GOAL_HEIGHT


## True when the whole ball is outside the field of play (touchline or goal line).
static func is_out_of_play(pos: Vector3, radius: float) -> bool:
	return absf(pos.x) > HALF_LENGTH + radius or absf(pos.z) > HALF_WIDTH + radius


static func is_inside_penalty_area(pos: Vector3, side: int) -> bool:
	return side * pos.x >= HALF_LENGTH - PENALTY_AREA_DEPTH and side * pos.x <= HALF_LENGTH \
		and absf(pos.z) <= PENALTY_AREA_WIDTH * 0.5


static func clamp_to_pitch(p: Vector3, margin: float = 0.0) -> Vector3:
	return Vector3(
		clampf(p.x, -HALF_LENGTH + margin, HALF_LENGTH - margin),
		p.y,
		clampf(p.z, -HALF_WIDTH + margin, HALF_WIDTH - margin))
