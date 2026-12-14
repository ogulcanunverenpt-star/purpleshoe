class_name FootballAnims
extends RefCounted
## Procedurally keyframed football clips for the humanoid (SkeletonProfileHumanoid)
## skeleton: kicks, passes, chips, volleys, headers, tackles, slides, throw-ins,
## goalkeeper actions, celebrations and reactions. The CC0 motion library has no
## football-specific moves, so these are authored here as key poses.
##
## Pose convention: every bone rotation is given in degrees as Euler (x, y, z) in
## CHARACTER space (+X = character's left, +Y = up, +Z = forward) about that bone's
## rest orientation and carried along by its parents (plain FK):
##   legs   x- = hip flexion (thigh forward), knee x+ = flex, foot x+ = point toes,
##          z+ = swing toward the character's left, y = twist (toe-in / toe-out)
##   spine  x+ = bend forward, y+ = turn left, z+ = lean right
##   arms   left: z- lowers / z+ raises, y- forward;  right: z+ lowers, y+ forward
##   elbows left y- / right y+ = flex forward
## Right-footed clips are written once; left versions are mirrored (swap sides,
## negate y and z). Feet are kept on the ground automatically (hips height solved
## per key) unless a key is marked airborne.

const STAND := {
	"Spine": Vector3(3, 0, 0), "Chest": Vector3(2, 0, 0), "Neck": Vector3(-2, 0, 0),
	"LeftUpperArm": Vector3(0, -6, -74), "RightUpperArm": Vector3(0, 6, 74),
	"LeftLowerArm": Vector3(0, -18, 0), "RightLowerArm": Vector3(0, 18, 0),
	"LeftHand": Vector3(0, 0, -8), "RightHand": Vector3(0, 0, 8),
	"LeftUpperLeg": Vector3(-8, 0, 2), "RightUpperLeg": Vector3(-8, 0, -2),
	"LeftLowerLeg": Vector3(14, 0, 0), "RightLowerLeg": Vector3(14, 0, 0),
	"LeftFoot": Vector3(-6, 0, 0), "RightFoot": Vector3(-6, 0, 0),
}

## Moments (seconds into the clip) when foot / head / hands meet the ball; the
## gameplay layer starts each clip so this lines up with the real contact.
const CONTACT := {
	"kick": 0.40, "pass": 0.30, "long": 0.42, "chip": 0.30, "volley": 0.38, "cross": 0.40,
	"header": 0.50, "tackle": 0.22, "slide": 0.30, "touch": 0.12, "throw_in": 0.55,
	"gk_dive_low": 0.40, "gk_dive_high": 0.42, "gk_catch": 0.18, "gk_punch": 0.20,
	"gk_kick": 0.45,
}


static func _p(over: Dictionary) -> Dictionary:
	var d := STAND.duplicate()
	for k in over:
		d[k] = over[k]
	return d


## Clip table: name -> [length, loop, keys], key = [time, pose, extra]; extra may
## hold "hips" (Vector3 metres offset), "air" (true = no ground solve) and
## "root" (Vector3 degrees: whole-body rotation on the Hips bone).
static func _clips() -> Dictionary:
	var c := {}
	var stand := _p({})
	# --- idle / stances -------------------------------------------------------
	c["idle"] = [2.4, true, [
		[0.0, stand, {}],
		[1.2, _p({"Spine": Vector3(5, 2, 0), "Chest": Vector3(3, 1, 0), "Head": Vector3(-2, 4, 0),
			"LeftUpperArm": Vector3(0, -4, -72), "RightUpperArm": Vector3(0, 8, 76)}), {}],
		[2.4, stand, {}]]]
	var ready := _p({"Spine": Vector3(14, 0, 0), "Chest": Vector3(6, 0, 0), "Neck": Vector3(-10, 0, 0), "Head": Vector3(-6, 0, 0),
		"LeftUpperLeg": Vector3(-38, 0, 10), "RightUpperLeg": Vector3(-38, 0, -10),
		"LeftLowerLeg": Vector3(62, 0, 0), "RightLowerLeg": Vector3(62, 0, 0),
		"LeftFoot": Vector3(-24, 0, -8), "RightFoot": Vector3(-24, 0, 8),
		"LeftUpperArm": Vector3(0, -40, -40), "RightUpperArm": Vector3(0, 40, 40),
		"LeftLowerArm": Vector3(0, -55, 0), "RightLowerArm": Vector3(0, 55, 0)})
	c["gk_ready"] = [1.6, true, [[0.0, ready, {}],
		[0.8, _p(_merge(ready, {"Spine": Vector3(16, 0, 0), "LeftUpperArm": Vector3(0, -44, -36), "RightUpperArm": Vector3(0, 44, 36)})), {}],
		[1.6, ready, {}]]]
	# --- kicks (right foot; mirrored later) ----------------------------------
	var plant := {"LeftUpperLeg": Vector3(-18, 0, 4), "LeftLowerLeg": Vector3(28, 0, 0), "LeftFoot": Vector3(-10, 0, 0)}
	c["kick"] = [0.95, false, [
		[0.0, stand, {}],
		[0.24, _p(_merge(plant, {"RightUpperLeg": Vector3(28, 0, -4), "RightLowerLeg": Vector3(100, 0, 0), "RightFoot": Vector3(32, 0, 0),
			"Spine": Vector3(-4, 16, 0), "Chest": Vector3(-2, 10, 0), "Hips": Vector3(0, 10, 0),
			"LeftUpperArm": Vector3(0, -34, -38), "RightUpperArm": Vector3(0, -10, 52), "LeftLowerArm": Vector3(0, -30, 0)})), {}],
		[0.40, _p(_merge(plant, {"RightUpperLeg": Vector3(-50, 0, 0), "RightLowerLeg": Vector3(18, 0, 0), "RightFoot": Vector3(38, 0, 0),
			"Spine": Vector3(10, -8, 0), "Chest": Vector3(6, -6, 0), "Hips": Vector3(0, -6, 0),
			"LeftUpperArm": Vector3(0, -6, -30), "RightUpperArm": Vector3(0, 36, 58), "RightLowerArm": Vector3(0, 40, 0)})), {}],
		[0.58, _p(_merge(plant, {"RightUpperLeg": Vector3(-88, 0, 6), "RightLowerLeg": Vector3(26, 0, 0), "RightFoot": Vector3(30, 0, 0),
			"Spine": Vector3(16, -8, 0), "Chest": Vector3(6, -6, 0), "Hips": Vector3(0, -8, 0),
			"LeftUpperArm": Vector3(0, 10, -34), "RightUpperArm": Vector3(0, 50, 60), "RightLowerArm": Vector3(0, 50, 0)})), {}],
		[0.95, stand, {}]]]
	c["long"] = [1.0, false, [
		[0.0, stand, {}],
		[0.26, _p(_merge(plant, {"RightUpperLeg": Vector3(32, 0, -6), "RightLowerLeg": Vector3(96, 0, 0), "RightFoot": Vector3(30, 0, 0),
			"Spine": Vector3(-8, 18, 6), "Chest": Vector3(-4, 10, 0), "Hips": Vector3(0, 12, 0),
			"LeftUpperArm": Vector3(0, -30, -20), "RightUpperArm": Vector3(0, -14, 46)})), {}],
		[0.42, _p(_merge(plant, {"RightUpperLeg": Vector3(-56, 0, 0), "RightLowerLeg": Vector3(14, 0, 0), "RightFoot": Vector3(24, 0, 0),
			"Spine": Vector3(-6, -8, 8), "Chest": Vector3(-4, -6, 0), "Hips": Vector3(0, -6, 0),
			"LeftUpperArm": Vector3(0, -4, -14), "RightUpperArm": Vector3(0, 30, 60)})), {}],
		[0.62, _p(_merge(plant, {"RightUpperLeg": Vector3(-100, 0, 8), "RightLowerLeg": Vector3(22, 0, 0), "RightFoot": Vector3(26, 0, 0),
			"Spine": Vector3(4, -18, 6), "Hips": Vector3(0, -16, 0), "LeftUpperArm": Vector3(0, 6, -26), "RightUpperArm": Vector3(0, 46, 62)})), {}],
		[1.0, stand, {}]]]
	c["cross"] = [1.0, false, [
		[0.0, stand, {}],
		[0.26, _p(_merge(plant, {"RightUpperLeg": Vector3(26, -10, -8), "RightLowerLeg": Vector3(96, 0, 0), "RightFoot": Vector3(28, 0, 0),
			"Spine": Vector3(-6, 22, 4), "Hips": Vector3(0, 16, 0), "LeftUpperArm": Vector3(0, -40, -16), "RightUpperArm": Vector3(0, -6, 50)})), {}],
		[0.40, _p(_merge(plant, {"RightUpperLeg": Vector3(-48, -20, 14), "RightLowerLeg": Vector3(16, 0, 0), "RightFoot": Vector3(22, 0, 0),
			"Spine": Vector3(-4, -10, 8), "Hips": Vector3(0, -12, 0), "LeftUpperArm": Vector3(0, -10, -16), "RightUpperArm": Vector3(0, 30, 60)})), {}],
		[0.60, _p(_merge(plant, {"RightUpperLeg": Vector3(-80, -24, 26), "RightLowerLeg": Vector3(26, 0, 0), "RightFoot": Vector3(22, 0, 0),
			"Spine": Vector3(6, -22, 6), "Hips": Vector3(0, -24, 0), "LeftUpperArm": Vector3(0, 8, -28), "RightUpperArm": Vector3(0, 44, 62)})), {}],
		[1.0, stand, {}]]]
	# side-foot pass: shorter swing, toe turned out
	c["pass"] = [0.7, false, [
		[0.0, stand, {}],
		[0.16, _p(_merge(plant, {"RightUpperLeg": Vector3(18, -38, -6), "RightLowerLeg": Vector3(52, 0, 0), "RightFoot": Vector3(-6, 0, 0),
			"Spine": Vector3(6, 8, 0), "LeftUpperArm": Vector3(0, -20, -50)})), {}],
		[0.30, _p(_merge(plant, {"RightUpperLeg": Vector3(-32, -42, 2), "RightLowerLeg": Vector3(14, 0, 0), "RightFoot": Vector3(-8, 0, 0),
			"Spine": Vector3(10, -4, 0), "LeftUpperArm": Vector3(0, -12, -46), "RightUpperArm": Vector3(0, 16, 66)})), {}],
		[0.44, _p(_merge(plant, {"RightUpperLeg": Vector3(-46, -38, 4), "RightLowerLeg": Vector3(20, 0, 0), "RightFoot": Vector3(-4, 0, 0),
			"Spine": Vector3(10, -8, 0)})), {}],
		[0.7, stand, {}]]]
	# chip: short jab under the ball, the swing stops at contact
	c["chip"] = [0.8, false, [
		[0.0, stand, {}],
		[0.18, _p(_merge(plant, {"RightUpperLeg": Vector3(22, 0, -4), "RightLowerLeg": Vector3(86, 0, 0), "RightFoot": Vector3(16, 0, 0),
			"Spine": Vector3(-2, 10, 0), "LeftUpperArm": Vector3(0, -30, -40)})), {}],
		[0.30, _p(_merge(plant, {"RightUpperLeg": Vector3(-34, 0, 0), "RightLowerLeg": Vector3(36, 0, 0), "RightFoot": Vector3(4, 0, 0),
			"Spine": Vector3(-8, -4, 0), "LeftUpperArm": Vector3(0, -20, -34), "RightUpperArm": Vector3(0, 20, 56)})), {}],
		[0.46, _p(_merge(plant, {"RightUpperLeg": Vector3(-40, 0, 0), "RightLowerLeg": Vector3(40, 0, 0), "Spine": Vector3(-4, -6, 0)})), {}],
		[0.8, stand, {}]]]
	# volley: kicking leg high, trunk leaning away
	c["volley"] = [0.95, false, [
		[0.0, stand, {}],
		[0.22, _p(_merge(plant, {"RightUpperLeg": Vector3(-10, 0, -30), "RightLowerLeg": Vector3(90, 0, 0), "RightFoot": Vector3(30, 0, 0),
			"Spine": Vector3(-6, 20, -14), "Hips": Vector3(0, 14, 0), "LeftUpperArm": Vector3(0, -20, -20), "RightUpperArm": Vector3(0, -20, 30)})), {}],
		[0.38, _p(_merge(plant, {"RightUpperLeg": Vector3(-84, 0, 10), "RightLowerLeg": Vector3(12, 0, 0), "RightFoot": Vector3(36, 0, 0),
			"Spine": Vector3(-12, -12, -22), "Chest": Vector3(-6, -6, -8), "Hips": Vector3(0, -10, 0),
			"LeftUpperArm": Vector3(0, 0, -6), "RightUpperArm": Vector3(0, 30, 40)})), {}],
		[0.58, _p(_merge(plant, {"RightUpperLeg": Vector3(-96, 0, 24), "RightLowerLeg": Vector3(24, 0, 0), "Spine": Vector3(0, -24, -16),
			"Hips": Vector3(0, -20, 0), "LeftUpperArm": Vector3(0, 10, -16)})), {}],
		[0.95, stand, {}]]]
	# dribble touch (right foot, small)
	c["touch"] = [0.34, false, [
		[0.0, stand, {}],
		[0.12, _p({"RightUpperLeg": Vector3(-26, -14, 0), "RightLowerLeg": Vector3(24, 0, 0), "RightFoot": Vector3(8, 0, 0),
			"LeftUpperLeg": Vector3(-6, 0, 2), "LeftLowerLeg": Vector3(20, 0, 0), "LeftFoot": Vector3(-12, 0, 0), "Spine": Vector3(8, -4, 0),
			"LeftUpperArm": Vector3(0, -16, -66), "RightUpperArm": Vector3(0, 14, 70)}), {}],
		[0.34, stand, {}]]]
	# --- header ---------------------------------------------------------------
	var crouch := _p({"LeftUpperLeg": Vector3(-50, 0, 4), "RightUpperLeg": Vector3(-50, 0, -4),
		"LeftLowerLeg": Vector3(88, 0, 0), "RightLowerLeg": Vector3(88, 0, 0), "LeftFoot": Vector3(-38, 0, 0), "RightFoot": Vector3(-38, 0, 0),
		"Spine": Vector3(22, 0, 0), "LeftUpperArm": Vector3(0, 30, -70), "RightUpperArm": Vector3(0, -30, 70)})
	var rise := {"LeftUpperLeg": Vector3(6, 0, 2), "RightUpperLeg": Vector3(-14, 0, -2), "LeftLowerLeg": Vector3(36, 0, 0),
		"RightLowerLeg": Vector3(60, 0, 0), "LeftFoot": Vector3(30, 0, 0), "RightFoot": Vector3(30, 0, 0),
		"LeftUpperArm": Vector3(0, -50, 10), "RightUpperArm": Vector3(0, 50, -10), "LeftLowerArm": Vector3(0, -40, 0), "RightLowerArm": Vector3(0, 40, 0)}
	c["header"] = [1.1, false, [
		[0.0, stand, {}],
		[0.18, crouch, {}],
		[0.40, _p(_merge(rise, {"Spine": Vector3(-14, 0, 0), "Chest": Vector3(-8, 0, 0), "Neck": Vector3(-14, 0, 0), "Head": Vector3(-6, 0, 0)})), {"air": true, "hips": Vector3(0, 0.34, 0)}],
		[0.50, _p(_merge(rise, {"Spine": Vector3(20, 0, 0), "Chest": Vector3(10, 0, 0), "Neck": Vector3(14, 0, 0), "Head": Vector3(14, 0, 0)})), {"air": true, "hips": Vector3(0, 0.38, 0.04)}],
		[0.78, crouch, {}],
		[1.1, stand, {}]]]
	# --- tackles ----------------------------------------------------------------
	c["tackle"] = [0.75, false, [
		[0.0, stand, {}],
		[0.22, _p({"RightUpperLeg": Vector3(-46, -20, -18), "RightLowerLeg": Vector3(10, 0, 0), "RightFoot": Vector3(-4, 0, 0),
			"LeftUpperLeg": Vector3(-30, 0, 6), "LeftLowerLeg": Vector3(58, 0, 0), "LeftFoot": Vector3(-26, 0, 0),
			"Spine": Vector3(14, -10, 6), "LeftUpperArm": Vector3(0, -30, -44), "RightUpperArm": Vector3(0, 0, 50)}), {}],
		[0.45, _p({"RightUpperLeg": Vector3(-40, -20, -16), "RightLowerLeg": Vector3(14, 0, 0),
			"LeftUpperLeg": Vector3(-26, 0, 6), "LeftLowerLeg": Vector3(52, 0, 0), "LeftFoot": Vector3(-24, 0, 0), "Spine": Vector3(12, -8, 4)}), {}],
		[0.75, stand, {}]]]
	var slide := {"Hips": Vector3(-48, 0, 0), "Spine": Vector3(14, 0, 0), "Chest": Vector3(8, 0, 0), "Neck": Vector3(16, 0, 0), "Head": Vector3(12, 0, 0),
		"RightUpperLeg": Vector3(-42, 0, 0), "RightLowerLeg": Vector3(6, 0, 0), "RightFoot": Vector3(20, 0, 0),
		"LeftUpperLeg": Vector3(-4, 0, 10), "LeftLowerLeg": Vector3(110, 0, 0), "LeftFoot": Vector3(10, 0, 0),
		"LeftUpperArm": Vector3(0, 40, -52), "RightUpperArm": Vector3(0, -10, 40), "LeftLowerArm": Vector3(0, -10, 0)}
	c["slide"] = [1.3, false, [
		[0.0, stand, {}],
		[0.14, _p({"LeftUpperLeg": Vector3(-30, 0, 4), "LeftLowerLeg": Vector3(70, 0, 0), "LeftFoot": Vector3(-30, 0, 0),
			"RightUpperLeg": Vector3(-40, 0, 0), "RightLowerLeg": Vector3(20, 0, 0), "Hips": Vector3(-20, 0, 0), "Spine": Vector3(10, 0, 0)}), {}],
		[0.30, _p(slide), {"air": true, "hips": Vector3(0, -0.52, 0)}],
		[0.85, _p(slide), {"air": true, "hips": Vector3(0, -0.54, 0)}],
		[1.3, _p({"LeftUpperLeg": Vector3(-60, 0, 4), "LeftLowerLeg": Vector3(110, 0, 0), "LeftFoot": Vector3(-50, 0, 0),
			"RightUpperLeg": Vector3(-30, 0, 0), "RightLowerLeg": Vector3(80, 0, 0), "Spine": Vector3(30, 0, 0)}), {}]]]
	# --- throw-in ----------------------------------------------------------------
	var arms_up := {"LeftUpperArm": Vector3(0, -30, 70), "RightUpperArm": Vector3(0, 30, -70),
		"LeftLowerArm": Vector3(0, 110, 0), "RightLowerArm": Vector3(0, -110, 0)}
	c["throw_in"] = [1.0, false, [
		[0.0, _p(_merge(arms_up, {"Spine": Vector3(-4, 0, 0)})), {}],
		[0.38, _p(_merge(arms_up, {"Spine": Vector3(-18, 0, 0), "Chest": Vector3(-10, 0, 0), "Neck": Vector3(-10, 0, 0),
			"LeftLowerArm": Vector3(0, 130, 0), "RightLowerArm": Vector3(0, -130, 0)})), {}],
		[0.55, _p({"LeftUpperArm": Vector3(0, -60, 50), "RightUpperArm": Vector3(0, 60, -50), "LeftLowerArm": Vector3(0, 20, 0),
			"RightLowerArm": Vector3(0, -20, 0), "Spine": Vector3(18, 0, 0), "Chest": Vector3(8, 0, 0)}), {}],
		[0.75, _p({"LeftUpperArm": Vector3(0, -70, 10), "RightUpperArm": Vector3(0, 70, -10), "Spine": Vector3(22, 0, 0)}), {}],
		[1.0, stand, {}]]]
	# --- goalkeeper ----------------------------------------------------------
	var stretch := {"LeftUpperArm": Vector3(0, -10, 80), "RightUpperArm": Vector3(0, 10, -60), "LeftLowerArm": Vector3(0, -6, 0),
		"RightLowerArm": Vector3(0, 30, 0), "LeftUpperLeg": Vector3(-6, 0, 20), "RightUpperLeg": Vector3(-30, 0, 6),
		"LeftLowerLeg": Vector3(10, 0, 0), "RightLowerLeg": Vector3(50, 0, 0), "Spine": Vector3(0, 0, 8), "Chest": Vector3(0, 0, 6), "Head": Vector3(0, 0, 10)}
	# dives toward the keeper's LEFT (+X); right versions are mirrored
	c["gk_dive_high"] = [1.4, false, [
		[0.0, ready, {}],
		[0.16, _p(_merge(ready, {"Hips": Vector3(0, 0, -16), "LeftUpperLeg": Vector3(-30, 0, 24), "RightUpperLeg": Vector3(-50, 0, 10),
			"LeftUpperArm": Vector3(0, -20, 20), "RightUpperArm": Vector3(0, 20, 0)})), {}],
		[0.42, _p(_merge(stretch, {"Hips": Vector3(0, 0, -64)})), {"air": true, "hips": Vector3(0.1, 0.32, 0)}],
		[0.8, _p(_merge(stretch, {"Hips": Vector3(0, 0, -86), "LeftUpperArm": Vector3(0, -30, 60)})), {"air": true, "hips": Vector3(0.1, -0.45, 0)}],
		[1.4, _p(_merge(stretch, {"Hips": Vector3(0, 0, -88), "LeftUpperArm": Vector3(0, -50, 30), "RightUpperArm": Vector3(0, 40, -20),
			"LeftLowerArm": Vector3(0, -60, 0), "RightLowerArm": Vector3(0, 70, 0)})), {"air": true, "hips": Vector3(0.1, -0.6, 0)}]]]
	c["gk_dive_low"] = [1.3, false, [
		[0.0, ready, {}],
		[0.14, _p(_merge(ready, {"Hips": Vector3(0, 0, -20), "LeftUpperLeg": Vector3(-30, 0, 30), "LeftLowerLeg": Vector3(50, 0, 0)})), {}],
		[0.40, _p(_merge(stretch, {"Hips": Vector3(0, 0, -78), "LeftUpperArm": Vector3(0, -30, 60), "RightUpperArm": Vector3(0, 30, -40)})), {"air": true, "hips": Vector3(0.1, -0.35, 0)}],
		[0.75, _p(_merge(stretch, {"Hips": Vector3(0, 0, -88), "LeftUpperArm": Vector3(0, -40, 50), "RightUpperArm": Vector3(0, 40, -30)})), {"air": true, "hips": Vector3(0.1, -0.6, 0)}],
		[1.3, _p(_merge(stretch, {"Hips": Vector3(0, 0, -88), "LeftUpperArm": Vector3(0, -60, 20), "RightUpperArm": Vector3(0, 60, -10),
			"LeftLowerArm": Vector3(0, -70, 0), "RightLowerArm": Vector3(0, 70, 0)})), {"air": true, "hips": Vector3(0.1, -0.6, 0)}]]]
	var catch_pose := _p({"Spine": Vector3(16, 0, 0), "LeftUpperArm": Vector3(0, -70, -40), "RightUpperArm": Vector3(0, 70, 40),
		"LeftLowerArm": Vector3(0, -70, 0), "RightLowerArm": Vector3(0, 70, 0), "LeftHand": Vector3(0, 0, 20), "RightHand": Vector3(0, 0, -20),
		"LeftUpperLeg": Vector3(-20, 0, 6), "RightUpperLeg": Vector3(-20, 0, -6), "LeftLowerLeg": Vector3(36, 0, 0), "RightLowerLeg": Vector3(36, 0, 0),
		"LeftFoot": Vector3(-16, 0, 0), "RightFoot": Vector3(-16, 0, 0)})
	c["gk_catch"] = [0.9, false, [
		[0.0, ready, {}],
		[0.18, _p(_merge(catch_pose, {"LeftUpperArm": Vector3(0, -80, -20), "RightUpperArm": Vector3(0, 80, 20), "LeftLowerArm": Vector3(0, -20, 0), "RightLowerArm": Vector3(0, 20, 0)})), {}],
		[0.45, catch_pose, {}],
		[0.9, catch_pose, {}]]]
	c["gk_punch"] = [0.8, false, [
		[0.0, ready, {}],
		[0.1, _p(_merge(ready, {"RightUpperArm": Vector3(0, 30, 20), "RightLowerArm": Vector3(0, 110, 0)})), {}],
		[0.20, _p({"RightUpperArm": Vector3(0, 60, -70), "RightLowerArm": Vector3(0, 4, 0), "LeftUpperArm": Vector3(0, -30, -30),
			"Spine": Vector3(-8, -10, 0), "RightUpperLeg": Vector3(-20, 0, 0), "RightLowerLeg": Vector3(60, 0, 0)}), {"air": true, "hips": Vector3(0, 0.22, 0)}],
		[0.45, ready, {}],
		[0.8, ready, {}]]]
	c["gk_kick"] = c["long"]
	# --- celebrations / reactions ----------------------------------------------
	var fists := {"LeftUpperArm": Vector3(0, -10, 60), "RightUpperArm": Vector3(0, 10, -60), "LeftLowerArm": Vector3(0, -50, 0),
		"RightLowerArm": Vector3(0, 50, 0), "Spine": Vector3(-10, 0, 0), "Chest": Vector3(-6, 0, 0), "Neck": Vector3(-14, 0, 0), "Head": Vector3(-10, 0, 0)}
	c["celebrate"] = [1.2, true, [
		[0.0, _p(fists), {}],
		[0.3, _p(_merge(fists, {"LeftUpperArm": Vector3(0, -14, 76), "RightUpperArm": Vector3(0, 14, -76), "LeftLowerArm": Vector3(0, -20, 0),
			"RightLowerArm": Vector3(0, 20, 0)})), {"air": true, "hips": Vector3(0, 0.16, 0)}],
		[0.6, _p(fists), {}],
		[0.9, _p(_merge(fists, {"LeftUpperArm": Vector3(0, -14, 76), "RightUpperArm": Vector3(0, 14, -76)})), {"air": true, "hips": Vector3(0, 0.14, 0)}],
		[1.2, _p(fists), {}]]]
	var point := _p({"RightUpperArm": Vector3(0, 20, -80), "RightLowerArm": Vector3(0, 4, 0), "LeftUpperArm": Vector3(0, -30, -30),
		"LeftLowerArm": Vector3(0, -60, 0), "Neck": Vector3(-20, 0, 0), "Head": Vector3(-16, 0, 0), "Spine": Vector3(-6, 0, 0)})
	c["celebrate_point"] = [2.0, true, [[0.0, point, {}], [1.0, _p(_merge(point, {"Head": Vector3(-20, 8, 0)})), {}], [2.0, point, {}]]]
	var head_hands := _p({"LeftUpperArm": Vector3(0, -40, 40), "RightUpperArm": Vector3(0, 40, -40), "LeftLowerArm": Vector3(0, -150, 0),
		"RightLowerArm": Vector3(0, 150, 0), "Neck": Vector3(-8, 0, 0), "Head": Vector3(-12, 0, 0), "Spine": Vector3(-4, 0, 0)})
	c["react_miss"] = [2.4, false, [[0.0, stand, {}], [0.35, head_hands, {}],
		[1.4, _p(_merge(head_hands, {"Spine": Vector3(-8, 8, 0), "Head": Vector3(-20, 10, 0)})), {}], [2.0, head_hands, {}], [2.4, stand, {}]]]
	var knees := _p({"Spine": Vector3(40, 0, 0), "Chest": Vector3(14, 0, 0), "Neck": Vector3(10, 0, 0), "Head": Vector3(14, 0, 0),
		"LeftUpperLeg": Vector3(-36, 0, 6), "RightUpperLeg": Vector3(-36, 0, -6), "LeftLowerLeg": Vector3(54, 0, 0), "RightLowerLeg": Vector3(54, 0, 0),
		"LeftFoot": Vector3(-18, 0, 0), "RightFoot": Vector3(-18, 0, 0), "LeftUpperArm": Vector3(0, -50, -66), "RightUpperArm": Vector3(0, 50, 66),
		"LeftLowerArm": Vector3(0, -10, 0), "RightLowerArm": Vector3(0, 10, 0)})
	c["react_concede"] = [3.0, false, [[0.0, stand, {}], [0.6, knees, {}],
		[2.2, _p(_merge(knees, {"Head": Vector3(24, -6, 0)})), {}], [3.0, knees, {}]]]
	return c


static func _merge(a: Dictionary, b: Dictionary) -> Dictionary:
	var d := a.duplicate()
	for k in b:
		d[k] = b[k]
	return d


static func _mirror_name(n: String) -> String:
	if n.begins_with("Left"):
		return "Right" + n.substr(4)
	if n.begins_with("Right"):
		return "Left" + n.substr(5)
	return n


static func _mirror_pose(pose: Dictionary) -> Dictionary:
	var d := {}
	for k: String in pose:
		var v: Vector3 = pose[k]
		d[_mirror_name(k)] = Vector3(v.x, -v.y, -v.z)
	return d


## Skeleton-space transform of a bone computed straight from the current local
## poses (does not depend on the skeleton's deferred global-pose cache).
static func pose_global(sk: Skeleton3D, bi: int) -> Transform3D:
	var t := sk.get_bone_pose(bi)
	var parent := sk.get_bone_parent(bi)
	while parent >= 0:
		t = sk.get_bone_pose(parent) * t
		parent = sk.get_bone_parent(parent)
	return t


static func _bone_q(sk: Skeleton3D, bi: int, deg: Vector3) -> Quaternion:
	var rest_l := sk.get_bone_rest(bi).basis.get_rotation_quaternion()
	var rest_g := sk.get_bone_global_rest(bi).basis.get_rotation_quaternion()
	var q := Quaternion.from_euler(deg * (PI / 180.0))
	return rest_l * (rest_g.inverse() * q * rest_g)


## Solve hips height so the lowest foot point rests on the ground as in the rest pose.
static func _ground_offset(sk: Skeleton3D, pose: Dictionary, hips_bi: int) -> float:
	for b in pose:
		var bi := sk.find_bone(b)
		if bi >= 0:
			sk.set_bone_pose_rotation(bi, _bone_q(sk, bi, pose[b]))
	sk.set_bone_pose_position(hips_bi, sk.get_bone_rest(hips_bi).origin)
	var lowest := INF
	var rest_low := INF
	for f in ["LeftFoot", "RightFoot", "LeftToes", "RightToes"]:
		var fi := sk.find_bone(f)
		if fi >= 0:
			lowest = minf(lowest, pose_global(sk, fi).origin.y)
			rest_low = minf(rest_low, sk.get_bone_global_rest(fi).origin.y)
	sk.reset_bone_poses()
	return rest_low - lowest


static func _bones(clips: Dictionary) -> PackedStringArray:
	var s := {}
	for n in clips:
		for key: Array in clips[n][2]:
			for b in key[1]:
				s[b] = true
				s[_mirror_name(b)] = true
	return PackedStringArray(s.keys())


## Adds every clip as "fb_<name>" (right foot / keeper-left by default) and the
## mirrored variant as "fb_<name>_m". Built once against one avatar's skeleton
## (every footballer shares the same rig).
static func add_to(lib: AnimationLibrary, sk: Skeleton3D) -> void:
	var clips := _clips()
	var bones := _bones(clips)
	var hips_bi := sk.find_bone("Hips")
	var hips_rest := sk.get_bone_rest(hips_bi).origin
	var ms := maxf(sk.motion_scale, 0.001)
	for name: String in clips:
		for mirrored in [false, true]:
			var spec: Array = clips[name]
			var a := Animation.new()
			a.length = spec[0]
			a.loop_mode = Animation.LOOP_LINEAR if spec[1] else Animation.LOOP_NONE
			var tracks := {}
			for b in bones:
				var bi := sk.find_bone(b)
				if bi < 0:
					continue
				var t := a.add_track(Animation.TYPE_ROTATION_3D)
				a.track_set_path(t, NodePath("%GeneralSkeleton:" + b))
				a.track_set_interpolation_type(t, Animation.INTERPOLATION_CUBIC)
				tracks[b] = t
			var ht := a.add_track(Animation.TYPE_POSITION_3D)
			a.track_set_path(ht, NodePath("%GeneralSkeleton:Hips"))
			a.track_set_interpolation_type(ht, Animation.INTERPOLATION_CUBIC)
			for key: Array in spec[2]:
				var pose: Dictionary = key[1]
				var extra: Dictionary = key[2]
				if mirrored:
					pose = _mirror_pose(pose)
				for b: String in tracks:
					var bi := sk.find_bone(b)
					var deg: Vector3 = pose.get(b, Vector3.ZERO)
					a.rotation_track_insert_key(tracks[b], key[0], _bone_q(sk, bi, deg))
				var off: Vector3 = extra.get("hips", Vector3.ZERO)
				if mirrored:
					off.x = -off.x
				if not extra.get("air", false):
					off.y += _ground_offset(sk, pose, hips_bi)
				a.position_track_insert_key(ht, key[0], (hips_rest + off) / ms)
			lib.add_animation("fb_" + name + ("_m" if mirrored else ""), a)
