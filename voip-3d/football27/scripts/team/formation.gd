class_name Formation
extends Resource
## A team shape: 11 slots in normalised pitch space, in two variants:
##   `slots`         out of possession (defending block) — also used by the
##                   rules for restart positions;
##   `attack_slots`  in possession (full backs push on, wingers stretch, ...).
##   x: 0 = own goal line, 1 = opponent goal line
##   y: -1 .. 1 across the pitch (negative = the team's left)
## TeamBrain blends the two shapes over a few seconds on every change of
## possession and places the blended shape around its defensive line.

const IDS := ["4-3-3", "4-4-2", "4-2-3-1", "3-5-2", "5-3-2"]

@export var display_name := "4-3-3"
@export var slots: Array[Vector2] = []
@export var attack_slots: Array[Vector2] = []
@export var roles: PackedStringArray = []


static func create(id: String) -> Formation:
	var f := Formation.new()
	var d: Array = []
	var a: Array = []
	var r: Array = []
	match id:
		"5v5":
			f.display_name = "2-1-1 (5-a-side)"
			d = [[0.02, 0.0], [0.22, -0.45], [0.22, 0.45], [0.45, 0.0], [0.64, 0.0]]
			a = [[0.02, 0.0], [0.3, -0.55], [0.3, 0.55], [0.55, 0.0], [0.75, 0.0]]
			r = ["GK", "LB", "RB", "CM", "ST"]
		"4-4-2":
			f.display_name = "4-4-2"
			d = [[0.02, 0], [0.18, -0.7], [0.15, -0.22], [0.15, 0.22], [0.18, 0.7],
				[0.36, -0.68], [0.33, -0.2], [0.33, 0.2], [0.36, 0.68], [0.52, -0.15], [0.55, 0.15]]
			a = [[0.02, 0], [0.4, -0.86], [0.24, -0.3], [0.24, 0.3], [0.4, 0.86],
				[0.66, -0.8], [0.5, -0.22], [0.5, 0.22], [0.66, 0.8], [0.8, -0.16], [0.78, 0.18]]
			r = ["GK", "LB", "CB", "CB", "RB", "LM", "CM", "CM", "RM", "ST", "ST"]
		"4-2-3-1":
			f.display_name = "4-2-3-1"
			d = [[0.02, 0], [0.18, -0.7], [0.15, -0.22], [0.15, 0.22], [0.18, 0.7],
				[0.3, -0.2], [0.3, 0.2], [0.42, -0.62], [0.45, 0.0], [0.42, 0.62], [0.57, 0.0]]
			a = [[0.02, 0], [0.44, -0.88], [0.23, -0.3], [0.23, 0.3], [0.44, 0.88],
				[0.42, -0.18], [0.4, 0.2], [0.72, -0.7], [0.66, 0.0], [0.72, 0.7], [0.82, 0.0]]
			r = ["GK", "LB", "CB", "CB", "RB", "DM", "DM", "LW", "AM", "RW", "ST"]
		"3-5-2":
			f.display_name = "3-5-2"
			d = [[0.02, 0], [0.16, -0.38], [0.13, 0.0], [0.16, 0.38], [0.22, -0.82],
				[0.36, -0.3], [0.3, 0.0], [0.36, 0.3], [0.22, 0.82], [0.55, -0.15], [0.55, 0.15]]
			a = [[0.02, 0], [0.26, -0.45], [0.22, 0.0], [0.26, 0.45], [0.66, -0.9],
				[0.54, -0.3], [0.42, 0.0], [0.54, 0.3], [0.66, 0.9], [0.8, -0.15], [0.78, 0.17]]
			r = ["GK", "CB", "CB", "CB", "LWB", "CM", "DM", "CM", "RWB", "ST", "ST"]
		"5-3-2":
			f.display_name = "5-3-2"
			d = [[0.02, 0], [0.18, -0.8], [0.15, -0.38], [0.13, 0.0], [0.15, 0.38], [0.18, 0.8],
				[0.34, -0.38], [0.32, 0.0], [0.34, 0.38], [0.52, -0.15], [0.54, 0.15]]
			a = [[0.02, 0], [0.55, -0.88], [0.24, -0.42], [0.2, 0.0], [0.24, 0.42], [0.55, 0.88],
				[0.5, -0.3], [0.42, 0.0], [0.5, 0.3], [0.78, -0.15], [0.76, 0.17]]
			r = ["GK", "LWB", "CB", "CB", "CB", "RWB", "CM", "CM", "CM", "ST", "ST"]
		_:
			f.display_name = "4-3-3"
			d = [[0.02, 0], [0.18, -0.68], [0.15, -0.22], [0.15, 0.22], [0.18, 0.68],
				[0.3, 0.0], [0.38, -0.36], [0.38, 0.36], [0.5, -0.62], [0.58, 0.0], [0.5, 0.62]]
			a = [[0.02, 0], [0.42, -0.88], [0.24, -0.3], [0.24, 0.3], [0.42, 0.88],
				[0.4, 0.0], [0.55, -0.32], [0.55, 0.32], [0.74, -0.75], [0.8, 0.0], [0.74, 0.75]]
			r = ["GK", "LB", "CB", "CB", "RB", "DM", "CM", "CM", "LW", "ST", "RW"]
	for v in d:
		f.slots.append(Vector2(v[0], v[1]))
	for v in a:
		f.attack_slots.append(Vector2(v[0], v[1]))
	f.roles = PackedStringArray(r)
	return f


func role(index: int) -> String:
	return roles[index] if index >= 0 and index < roles.size() else ""


## Role families used by the AI.
func is_defender(index: int) -> bool:
	return role(index) in ["LB", "RB", "CB", "LWB", "RWB"]


func is_wide_back(index: int) -> bool:
	return role(index) in ["LB", "RB", "LWB", "RWB"]


func is_forward(index: int) -> bool:
	return role(index) in ["ST", "LW", "RW"]


func is_wide_attacker(index: int) -> bool:
	return role(index) in ["LW", "RW", "LM", "RM"]


func is_midfielder(index: int) -> bool:
	return role(index) in ["DM", "CM", "AM", "LM", "RM"]


## Slot blended between the defending (0) and attacking (1) shape.
func shape_slot(index: int, blend: float) -> Vector2:
	var a: Vector2 = attack_slots[index] if index < attack_slots.size() else slots[index]
	return slots[index].lerp(a, clampf(blend, 0.0, 1.0))


## Depth of the back line of a blended shape (min x over outfield slots).
func back_line_depth(blend: float) -> float:
	var m := 1.0
	for i in range(1, slots.size()):
		m = minf(m, shape_slot(i, blend).x)
	return m


## World position of a slot for set-piece / restart layouts (rules): the
## block shifts with the ball; `in_possession` uses the attacking shape
## partially so restarts look natural.
func world_position(index: int, attack_side: int, ball_pos: Vector3, in_possession: bool) -> Vector3:
	var s: Vector2 = shape_slot(index, 0.3 if in_possession else 0.0)
	var ball_progress := (ball_pos.x * attack_side + FieldDims.HALF_LENGTH) / FieldDims.LENGTH  # 0..1 toward attack
	var shift := (ball_progress - 0.5) * 0.45 + (0.06 if in_possession else -0.04)
	var nx := s.x
	if index != 0:
		nx = clampf(s.x + shift, 0.06, 0.92)
	else:
		nx = clampf(s.x + maxf(0.0, shift) * 0.15, 0.01, 0.12)
	var lateral := ball_pos.z * 0.25
	var x := (nx - 0.5) * FieldDims.LENGTH * attack_side
	var z := s.y * FieldDims.HALF_WIDTH * 0.92 * (1.0 if attack_side > 0 else -1.0) + (lateral if index != 0 else 0.0)
	return FieldDims.clamp_to_pitch(Vector3(x, 0.0, z), 1.0)
