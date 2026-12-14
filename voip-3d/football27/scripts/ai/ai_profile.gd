class_name AIProfile
extends RefCounted
## Difficulty = quality of the computer's decisions, never physics.
## Speeds, kick accuracy and keeper reach come only from player attributes;
## a profile changes how well the AI reads the game:
##   decision noise (softmax temperature over action utilities), vision
##   (which teammates / passes are considered), perception error on opponent
##   positions, decision latency, pressing coordination, tackle judgement,
##   anticipation of ball paths, shot selection, positional discipline, and
##   the goalkeeper's reading of the game (reaction + positioning error).

const NAMES := ["Beginner", "Amateur", "Professional", "World Class", "Legendary"]

var level := 2
var name := "Professional"
var noise := 0.12             # softmax temperature on utilities
var vision := 32.0            # m: furthest pass considered
var vision_cone := 0.0        # dot product: teammates behind this angle are not noticed
var perception_error := 0.7   # m: error on opponent positions in risk estimates
var decide_interval := Vector2(0.25, 0.45)
var press_coordination := 0.75
var tackle_judgement := 0.75  # 0 rash .. 1 only good tackles
var anticipation := 0.7       # 0..1: how far ahead ball paths are read
var shot_selection := 0.75    # 0 shoots from anywhere .. 1 picks chances
var discipline := 0.8         # 0..1: positional discipline (shape error)
var runs := 0.75              # 0..1: willingness / timing of off-ball runs
var keeper_reaction := 1.0    # multiplier on the keeper's reaction time
var keeper_position_error := 0.25  # m


static func for_level(lv: int) -> AIProfile:
	var p := AIProfile.new()
	p.level = clampi(lv, 0, NAMES.size() - 1)
	p.name = NAMES[p.level]
	var f := float(p.level) / 4.0   # 0 beginner .. 1 legendary
	p.noise = lerpf(0.55, 0.03, f)
	p.vision = lerpf(20.0, 55.0, f)
	p.vision_cone = lerpf(0.1, -1.0, f)
	p.perception_error = lerpf(2.6, 0.15, f)
	p.decide_interval = Vector2(lerpf(0.65, 0.15, f), lerpf(1.1, 0.3, f))
	p.press_coordination = lerpf(0.2, 1.0, f)
	p.tackle_judgement = lerpf(0.25, 0.97, f)
	p.anticipation = lerpf(0.2, 1.0, f)
	p.shot_selection = lerpf(0.2, 0.95, f)
	p.discipline = lerpf(0.35, 1.0, f)
	p.runs = lerpf(0.3, 1.0, f)
	p.keeper_reaction = lerpf(1.35, 0.85, f)
	p.keeper_position_error = lerpf(1.2, 0.05, f)
	return p


## Softmax choice over utilities (deterministic given the rng).
func choose(rng: RandomNumberGenerator, utilities: PackedFloat32Array) -> int:
	if utilities.is_empty():
		return -1
	var best := 0
	for i in utilities.size():
		if utilities[i] > utilities[best]:
			best = i
	if noise <= 0.001:
		return best
	var total := 0.0
	var w := PackedFloat32Array()
	w.resize(utilities.size())
	for i in utilities.size():
		w[i] = exp((utilities[i] - utilities[best]) / noise)
		total += w[i]
	var r := rng.randf() * total
	for i in w.size():
		r -= w[i]
		if r <= 0.0:
			return i
	return best
