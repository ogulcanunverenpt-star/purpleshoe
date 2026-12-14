class_name PlayerAttributes
extends Resource
## Footballing attributes on a 1..99 scale. Every gameplay system reads from
## here, so player quality has real, testable consequences (see
## DATABASE.md for which system reads which attribute).
## `pace` is the sprint-speed rating (database key "sprint_speed").

const KEYS := ["pace", "acceleration", "stamina", "strength", "ball_control", "dribbling", "agility", "balance",
	"short_passing", "long_passing", "crossing", "finishing", "shot_power", "long_shots", "curve", "tackling",
	"marking", "interceptions", "positioning", "reactions", "composure", "heading", "jumping",
	"gk_diving", "gk_handling", "gk_reflexes", "gk_positioning", "gk_kicking"]
const OUTFIELD_KEYS := ["pace", "acceleration", "stamina", "strength", "ball_control", "dribbling", "agility", "balance",
	"short_passing", "long_passing", "crossing", "finishing", "shot_power", "long_shots", "curve", "tackling",
	"marking", "interceptions", "positioning", "reactions", "composure", "heading", "jumping"]
const GK_KEYS := ["gk_diving", "gk_handling", "gk_reflexes", "gk_positioning", "gk_kicking"]

@export_range(1, 99) var pace := 70
@export_range(1, 99) var acceleration := 70
@export_range(1, 99) var stamina := 70
@export_range(1, 99) var strength := 65
@export_range(1, 99) var ball_control := 70
@export_range(1, 99) var dribbling := 70
@export_range(1, 99) var short_passing := 70
@export_range(1, 99) var long_passing := 65
@export_range(1, 99) var finishing := 65
@export_range(1, 99) var shot_power := 70
@export_range(1, 99) var curve := 60
@export_range(1, 99) var tackling := 55
@export_range(1, 99) var positioning := 60
@export_range(1, 99) var reactions := 68
@export_range(1, 99) var heading := 62
@export_range(1, 99) var agility := 68
@export_range(1, 99) var balance := 66
@export_range(1, 99) var crossing := 62
@export_range(1, 99) var long_shots := 60
@export_range(1, 99) var marking := 55
@export_range(1, 99) var interceptions := 55
@export_range(1, 99) var jumping := 65
@export_range(1, 99) var composure := 65
## 0 = right footed, 1 = left footed; weak-foot accuracy 1..5 stars.
@export var left_footed := false
@export_range(1, 5) var weak_foot := 3
# Goalkeeping
@export_range(1, 99) var gk_diving := 40
@export_range(1, 99) var gk_handling := 40
@export_range(1, 99) var gk_reflexes := 40
@export_range(1, 99) var gk_positioning := 40
@export_range(1, 99) var gk_kicking := 40


static func n(v: int) -> float:
	return clampf(v / 99.0, 0.0, 1.0)


func sprint_speed() -> float:
	return 6.8 + n(pace) * 2.7


func jog_speed() -> float:
	return sprint_speed() * 0.62


func accel_rate() -> float:
	return 5.0 + n(acceleration) * 4.0


func reaction_time() -> float:
	return lerpf(0.32, 0.12, n(reactions))


func max_trap_speed() -> float:
	return lerpf(16.0, 32.0, n(ball_control))


## Multiplier on the turning rate (agility).
func turn_factor() -> float:
	return lerpf(0.8, 1.15, n(agility))


## Header jump peak in metres (jumping).
func jump_peak() -> float:
	return 0.2 + n(jumping) * 0.38


## Weight in shoulder-to-shoulder contact (strength, then balance).
func contact_weight() -> float:
	return n(strength) * 0.75 + n(balance) * 0.25 + 0.5


## Factor on the extra kick error caused by a close opponent (composure).
func pressure_factor() -> float:
	return lerpf(1.45, 0.35, n(composure))


## Extra kick error for the weaker foot.
func weak_foot_factor() -> float:
	return 1.0 + (5 - clampi(weak_foot, 1, 5)) * 0.1


## Shooting skill at a given distance: finishing close in, long shots from range.
func shot_skill(distance: float) -> int:
	return int(round(lerpf(finishing, long_shots, clampf((distance - 16.0) / 12.0, 0.0, 1.0))))


func to_dict() -> Dictionary:
	var d := {}
	for k in KEYS:
		d[k] = get(k)
	return d


func copy() -> PlayerAttributes:
	var a := PlayerAttributes.new()
	for k in KEYS:
		a.set(k, get(k))
	a.left_footed = left_footed
	a.weak_foot = weak_foot
	return a


func overall() -> int:
	return int(round((pace + dribbling + short_passing + finishing + ball_control + reactions) / 6.0))


static func make_outfield(rng: RandomNumberGenerator, quality: float) -> PlayerAttributes:
	var a := PlayerAttributes.new()
	var q := clampf(quality, 30.0, 95.0)
	for prop in ["pace", "acceleration", "stamina", "strength", "ball_control", "dribbling",
			"short_passing", "long_passing", "finishing", "shot_power", "curve", "tackling",
			"positioning", "reactions", "heading"]:
		a.set(prop, clampi(int(round(rng.randfn(q, 7.0))), 20, 99))
	# Newer attributes follow related ones (keeps older generated squads stable).
	a.agility = clampi(int(round((a.dribbling + a.acceleration) * 0.5)), 20, 99)
	a.balance = clampi(int(round((a.ball_control + a.strength) * 0.5)), 20, 99)
	a.crossing = clampi(int(round((a.long_passing + a.curve) * 0.5)), 20, 99)
	a.long_shots = clampi(int(round((a.finishing + a.shot_power) * 0.5)), 20, 99)
	a.marking = clampi(int(round((a.tackling + a.positioning) * 0.5)), 20, 99)
	a.interceptions = clampi(int(round((a.tackling + a.reactions) * 0.5)), 20, 99)
	a.jumping = clampi(int(round((a.heading + a.strength) * 0.5)), 20, 99)
	a.composure = clampi(int(round((a.reactions + a.ball_control) * 0.5)), 20, 99)
	return a


static func make_keeper(rng: RandomNumberGenerator, quality: float) -> PlayerAttributes:
	var a := make_outfield(rng, quality - 20.0)
	for prop in ["gk_diving", "gk_handling", "gk_reflexes", "gk_positioning", "gk_kicking"]:
		a.set(prop, clampi(int(round(rng.randfn(quality, 5.0))), 30, 99))
	a.reactions = clampi(int(round(rng.randfn(quality, 5.0))), 30, 99)
	return a
