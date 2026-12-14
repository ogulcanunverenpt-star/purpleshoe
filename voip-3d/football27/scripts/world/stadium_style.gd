class_name StadiumStyle
extends RefCounted
## Data description of one stadium: tiers per side, roof, facade, lights,
## seating colours, surroundings. `StadiumBuilder` turns it into geometry;
## the layout queries below are shared with the unit tests (camera clearance,
## nothing inside the field of play).
##
## Sides: 0 = main stand (-Z, tunnel + benches), 1 = broadcast-camera side (+Z),
## 2 = +X end, 3 = -X end. A tier is a Dictionary:
##   rows, depth (m per row), rise (m per row),
##   gap  (horizontal offset of its front from the tier below's back; < 0 overhangs),
##   lift (height of its first row above the tier below's top: concourse / boxes),
##   y0   (first tier only: height of the first row above the pitch),
##   terrace (safe-standing rows with crash barriers).
## All names are fictional; styles are architectural archetypes only.

const IDS := ["english", "spanish", "german", "traditional", "international", "training"]
const TIER_SETBACK := 0.25      # parapet thickness before the first row
const BACK_WALL := 2.6           # wall behind the last row of the top tier

var id := ""
var name := ""
var label := ""
var inspiration := ""
var setback := Vector2(9.0, 8.0)     # x: beyond the goal lines, y: beyond the touchlines
var corner_radius := 6.0
var bowl := false                    # one continuous tier ring (sides[0] tiers everywhere)
var corners := "filled"              # filled | open
var sides: Array = [[], [], [], []]
var side_extent: Array = [-1.0, -1.0, -1.0, -1.0]   # half length along the side (-1 = up to the corner)
var corner_tiers: Array = []
var roof := "cantilever"             # cantilever | ring | gable | none
var roof_sides: Array = [true, true, true, true]
var roof_cover := 1.0                # roof front edge, offset from the base ring
var roof_rise := 2.5
var roof_color := Color(0.82, 0.84, 0.88)
var roof_translucent := false
var arch := false
var facade := "brick"                # brick | glass | fins | cushion | cladding
var facade_ring := false
var facade_color := Color(0.45, 0.17, 0.13)
var concrete := Color(0.55, 0.55, 0.57)
var seat_colors: Array = [Color(0.6, 0.06, 0.08)]
var seat_pattern := 0                # 0 solid, 1 by tier, 2 mosaic bands, 3 random mix
var floodlights := "roof"            # roof | towers | poles
var occupancy := 0.92
var home_side := 2
var away_side := 3
var terrace_side := -1
var mow := 0                         # 0 stripes, 1 checker, 2 diagonal, 3 wide stripes + circle
var surroundings := "city"           # city | suburb | training
var screens := true
var ribbon_led := false
var boards := true                   # LED boards (false: low railing)


static func preset(style_id: String) -> StadiumStyle:
	var s := StadiumStyle.new()
	s.id = style_id if style_id in IDS else "english"
	match s.id:
		"english":
			s.name = "Kingsmoor Park"
			s.label = "Large English stadium"
			s.inspiration = "Tight rectangular stands close to the pitch, two- and three-tier cantilever sides, a huge single-tier home end and filled corner quadrants (archetype of the big English club grounds)."
			s.setback = Vector2(8.5, 8.5)
			s.corner_radius = 5.0
			s.sides = [
				[_t(26, 0.8, 0.42, 0, 0, 1.3), _t(18, 0.8, 0.62, -5.0, 4.4), _t(11, 0.85, 0.72, -3.0, 3.6)],
				[_t(26, 0.8, 0.42, 0, 0, 1.3), _t(16, 0.8, 0.64, -5.0, 4.4)],
				[_t(46, 0.78, 0.5, 0, 0, 1.3)],
				[_t(24, 0.8, 0.44, 0, 0, 1.3), _t(14, 0.8, 0.64, -4.0, 4.2)],
			]
			s.corner_tiers = [_t(24, 0.8, 0.44, 0, 0, 1.3)]
			s.roof = "cantilever"
			s.roof_cover = 1.5
			s.facade = "brick"
			s.facade_color = Color(0.42, 0.16, 0.12)
			s.seat_colors = [Color(0.62, 0.05, 0.07), Color(0.95, 0.95, 0.95)]
			s.seat_pattern = 2
			s.floodlights = "roof"
			s.home_side = 2
			s.away_side = 3
			s.mow = 0
			s.surroundings = "city"
		"spanish":
			s.name = "Estadio Alto Mirador"
			s.label = "Modern Spanish stadium"
			s.inspiration = "Very steep, deep three-tier bowl with a continuous ring roof, translucent inner roof band and a metallic ribbon facade (archetype of the big Spanish city stadiums)."
			s.setback = Vector2(10.5, 9.0)
			s.corner_radius = 26.0
			s.bowl = true
			s.sides = [[_t(28, 0.8, 0.5, 0, 0, 1.5), _t(22, 0.8, 0.72, -6.0, 4.6), _t(18, 0.82, 0.84, -4.0, 4.0)], [], [], []]
			s.roof = "ring"
			s.roof_cover = -1.5
			s.roof_rise = 3.5
			s.roof_translucent = true
			s.roof_color = Color(0.9, 0.9, 0.92)
			s.facade = "fins"
			s.facade_ring = true
			s.facade_color = Color(0.72, 0.74, 0.78)
			s.seat_colors = [Color(0.08, 0.14, 0.4), Color(0.85, 0.66, 0.12)]
			s.seat_pattern = 2
			s.ribbon_led = true
			s.floodlights = "roof"
			s.home_side = 2
			s.away_side = 3
			s.mow = 1
			s.surroundings = "city"
		"german":
			s.name = "Rheinfeld Arena"
			s.label = "German supporters' stadium"
			s.inspiration = "Rectangular arena with steep stands, a giant single-tier safe-standing wall behind one goal, closed corners, a continuous roof and an inflated cushion facade that glows at night (archetype of German football arenas)."
			s.setback = Vector2(8.0, 8.0)
			s.corner_radius = 7.0
			s.sides = [
				[_t(24, 0.8, 0.46, 0, 0, 1.4), _t(14, 0.8, 0.66, -4.0, 4.4), _t(14, 0.82, 0.76, -3.0, 3.8)],
				[_t(24, 0.8, 0.46, 0, 0, 1.4), _t(14, 0.8, 0.66, -4.0, 4.4), _t(14, 0.82, 0.76, -3.0, 3.8)],
				[_t(62, 0.62, 0.5, 0, 0, 1.4, true)],
				[_t(24, 0.8, 0.46, 0, 0, 1.4), _t(20, 0.8, 0.7, -4.0, 4.2)],
			]
			s.corner_tiers = [_t(24, 0.8, 0.46, 0, 0, 1.4), _t(14, 0.8, 0.66, -4.0, 4.4)]
			s.roof = "ring"
			s.roof_cover = 0.5
			s.roof_rise = 2.0
			s.roof_translucent = true
			s.roof_color = Color(0.86, 0.87, 0.9)
			s.facade = "cushion"
			s.facade_ring = true
			s.facade_color = Color(0.92, 0.93, 0.95)
			s.seat_colors = [Color(0.12, 0.12, 0.14), Color(0.75, 0.08, 0.1)]
			s.seat_pattern = 1
			s.ribbon_led = true
			s.floodlights = "roof"
			s.home_side = 2
			s.terrace_side = 2
			s.away_side = 3
			s.mow = 3
			s.surroundings = "suburb"
		"traditional":
			s.name = "Castleton Road"
			s.label = "Traditional European ground"
			s.inspiration = "Four separate stands with open corners: a two-tier main stand with a pitched roof on columns, a covered single-tier side, open terraces behind the goals and lattice floodlight pylons in the corners."
			s.setback = Vector2(7.0, 8.0)
			s.corner_radius = 0.5
			s.corners = "open"
			s.sides = [
				[_t(16, 0.8, 0.4, 0, 0, 1.2), _t(10, 0.8, 0.55, -2.0, 3.6)],
				[_t(20, 0.8, 0.38, 0, 0, 1.2)],
				[_t(22, 0.62, 0.3, 0, 0, 1.0, true)],
				[_t(18, 0.62, 0.3, 0, 0, 1.0, true)],
			]
			s.side_extent = [48.0, 50.0, 28.0, 26.0]
			s.roof = "gable"
			s.roof_sides = [true, true, false, false]
			s.roof_cover = 2.5
			s.roof_color = Color(0.32, 0.36, 0.4)
			s.facade = "cladding"
			s.facade_color = Color(0.26, 0.33, 0.42)
			s.concrete = Color(0.5, 0.49, 0.47)
			s.seat_colors = [Color(0.12, 0.25, 0.6), Color(0.85, 0.85, 0.85)]
			s.seat_pattern = 3
			s.floodlights = "towers"
			s.occupancy = 0.8
			s.home_side = 2
			s.terrace_side = 2
			s.away_side = 3
			s.mow = 2
			s.surroundings = "suburb"
			s.screens = true
		"international":
			s.name = "Unity National Stadium"
			s.label = "International tournament stadium"
			s.inspiration = "Huge three-tier oval bowl, ring roof with a wide opening, glass curtain facade and a giant arch over the main stand carrying the roof (archetype of national tournament stadiums)."
			s.setback = Vector2(12.0, 10.0)
			s.corner_radius = 36.0
			s.bowl = true
			s.sides = [[_t(32, 0.8, 0.46, 0, 0, 1.6), _t(22, 0.8, 0.68, -6.0, 5.0), _t(24, 0.82, 0.8, -4.0, 4.4)], [], [], []]
			s.roof = "ring"
			s.roof_cover = 4.0
			s.roof_rise = 4.0
			s.roof_translucent = true
			s.roof_color = Color(0.92, 0.93, 0.95)
			s.arch = true
			s.facade = "glass"
			s.facade_ring = true
			s.facade_color = Color(0.5, 0.62, 0.72)
			s.seat_colors = [Color(0.55, 0.05, 0.1), Color(0.08, 0.1, 0.3)]
			s.seat_pattern = 1
			s.ribbon_led = true
			s.floodlights = "roof"
			s.home_side = 2
			s.away_side = 3
			s.mow = 0
			s.surroundings = "city"
		"training":
			s.name = "Elmbridge Training Centre"
			s.label = "Training ground"
			s.inspiration = "Club training centre: one small covered stand, pitch-side railing, ball-stop nets behind the goals, floodlight poles, a clubhouse and neighbouring practice pitches."
			s.setback = Vector2(8.0, 9.0)
			s.corner_radius = 0.5
			s.corners = "open"
			s.sides = [[_t(7, 0.8, 0.38, 0, 0, 0.6)], [], [], []]
			s.side_extent = [22.0, 0.0, 0.0, 0.0]
			s.roof = "cantilever"
			s.roof_sides = [true, false, false, false]
			s.roof_cover = 0.5
			s.roof_rise = 1.0
			s.roof_color = Color(0.25, 0.28, 0.32)
			s.facade = "cladding"
			s.facade_color = Color(0.2, 0.24, 0.3)
			s.seat_colors = [Color(0.1, 0.4, 0.2)]
			s.floodlights = "poles"
			s.occupancy = 0.25
			s.home_side = 0
			s.away_side = 0
			s.mow = 0
			s.surroundings = "training"
			s.screens = false
			s.boards = false
	return s


static func display_names() -> Array:
	var out := []
	for i in IDS:
		var s := preset(i)
		out.append("%s (%s)" % [s.name, s.label])
	return out


static func _t(rows: int, depth: float, rise: float, gap: float, lift: float, y0 := 0.0, terrace := false) -> Dictionary:
	return {"rows": rows, "depth": depth, "rise": rise, "gap": gap, "lift": lift, "y0": y0, "terrace": terrace}


# ------------------------------------------------------------------ layout
## Half extents of the base ring (front of the first row of seats).
func ring_half() -> Vector2:
	return Vector2(FieldDims.HALF_LENGTH + setback.x, FieldDims.HALF_WIDTH + setback.y)


func tiers_for_side(side: int) -> Array:
	return sides[0] if bowl else sides[side]


## Concrete numbers for a stack of tiers: each entry adds d0 / y0 (front),
## d_end / y_end (back, top of the last riser), fb (fascia bottom), ub
## (underside height at the back) and back_h (wall behind the last row, up to
## the underside of the tier above).
static func layout(tiers: Array) -> Array:
	var out: Array = []
	for i in tiers.size():
		var t: Dictionary = tiers[i].duplicate()
		if i == 0:
			t["d0"] = 0.0
			t["y0"] = float(t.get("y0", 1.2))
			t["fb"] = 0.0
		else:
			var prev: Dictionary = out[i - 1]
			t["d0"] = float(prev["d_end"]) + float(t["gap"])
			t["y0"] = float(prev["y_end"]) + float(t["lift"])
			t["fb"] = float(t["y0"]) - 1.5
		t["d_end"] = float(t["d0"]) + TIER_SETBACK + int(t["rows"]) * float(t["depth"])
		t["y_end"] = float(t["y0"]) + int(t["rows"]) * float(t["rise"])
		t["ub"] = 0.0 if i == 0 else float(t["y_end"]) - 1.6
		t["back_h"] = BACK_WALL
		out.append(t)
	# Back walls of lower tiers rise to the underside of the tier above.
	for i in out.size() - 1:
		var lo: Dictionary = out[i]
		var up: Dictionary = out[i + 1]
		lo["back_h"] = maxf(2.2, underside_at(up, float(lo["d_end"])) - float(lo["y_end"]))
	return out


## Height of a tier's underside at horizontal offset d (linear soffit).
static func underside_at(t: Dictionary, d: float) -> float:
	var a := Vector2(float(t["d0"]), float(t["fb"]))
	var b := Vector2(float(t["d_end"]) + 0.4, float(t["ub"]))
	var f := clampf((d - a.x) / maxf(b.x - a.x, 0.01), 0.0, 1.0)
	return lerpf(a.y, b.y, f)


## Seating surface height of a tier at offset d (top of the rows), or -1 if d
## is not over that tier.
static func seat_height_at(t: Dictionary, d: float) -> float:
	var start := float(t["d0"])
	var y0 := float(t["y0"])
	if d < start or d > float(t["d_end"]) + 0.4:
		return -1.0
	if d < start + TIER_SETBACK:
		return y0 + 0.95
	if d > float(t["d_end"]):
		return float(t["y_end"]) + float(t["back_h"])
	var k := floorf((d - start - TIER_SETBACK) / float(t["depth"]))
	return y0 + (k + 1.0) * float(t["rise"])


## Outermost offset of a tier stack (back face).
static func stack_depth(lay: Array) -> float:
	var d := 0.0
	for t in lay:
		d = maxf(d, float(t["d_end"]) + 0.4)
	return d


static func stack_height(lay: Array) -> float:
	var h := 0.0
	for t in lay:
		h = maxf(h, float(t["y_end"]) + float(t["back_h"]))
	return h


## Outer facade offset and roof height (shared by every section for ring
## roofs; per side otherwise).
func outer_depth() -> float:
	var d := 0.0
	for side in 4:
		d = maxf(d, stack_depth(layout(tiers_for_side(side))))
	if not bowl:
		d = maxf(d, stack_depth(layout(corner_tiers)))
	return d + 1.0


func roof_height(side: int) -> float:
	if roof == "ring":
		var h := 0.0
		for s in 4:
			h = maxf(h, stack_height(layout(tiers_for_side(s))))
		return h + 2.5
	return stack_height(layout(tiers_for_side(side))) + (0.5 if roof == "gable" else 0.0)


## Camera gantry on the broadcast side (side 1): the farthest spot from the
## pitch up to `want_z` (world Z) that is in open air inside the stand and
## sees both touchlines over the seats in front and under any roof / upper
## tier. Height `want_h` is used when it fits. Returns Vector2(z, y).
func gantry(want_z: float, want_h: float) -> Vector2:
	var best := Vector2(FieldDims.HALF_WIDTH + 6.0, minf(want_h, 14.0))
	var z := FieldDims.HALF_WIDTH + 6.0
	while z <= want_z:
		var c := _clear_world(z)
		if c.x < 0.0:
			break   # behind the stand
		var lo := c.x + 2.0
		var hi := c.y - 1.5
		# Try the wanted height first, then the highest / lowest that fit.
		for y in [clampf(want_h, lo, hi), hi, lo, (lo + hi) * 0.5]:
			if hi - lo >= 0.5 and _sees_pitch(Vector2(z, y)):
				best = Vector2(z, y)
				break
		z += 1.0
	return best


## (floor, ceiling) at world z on side 1; floor < 0 = outside the stand.
func _clear_world(z: float) -> Vector2:
	var d := z - ring_half().y
	if d > 0.0:
		if d > outer_depth() - 1.5:
			return Vector2(-1.0, -1.0)
		return clearance_at(1, d)
	var c := Vector2(0.0, INF)
	if roof != "none" and roof_sides[1] and d >= roof_cover:
		c.y = roof_height(1) - 1.2
	return c


## Line of sight from a gantry (z, y) to both touchlines at pitch level.
func _sees_pitch(cam: Vector2) -> bool:
	for target in [Vector2(FieldDims.HALF_WIDTH, 0.0), Vector2(-FieldDims.HALF_WIDTH, 0.0)]:
		var steps := 60
		for k in range(1, steps):
			var p := cam.lerp(target, float(k) / steps)
			if p.x <= FieldDims.HALF_WIDTH:
				break
			var c := _clear_world(p.x)
			if c.x < 0.0:
				continue
			if p.y < c.x + 0.4 or p.y > c.y - 0.2:
				return false
	return true


## Lowest solid surface above the seats and the seat height itself at offset d
## on a side (used to check that cameras are in open air).
func clearance_at(side: int, d: float) -> Vector2:
	var lay := layout(tiers_for_side(side))
	var floor_y := 0.0
	var ceil_y := INF
	for t in lay:
		var h := seat_height_at(t, d)
		if h >= 0.0:
			floor_y = maxf(floor_y, h)
	for i in range(1, lay.size()):
		var t: Dictionary = lay[i]
		if d >= float(t["d0"]) and d <= float(t["d_end"]) + 0.4:
			var u := underside_at(t, d)
			if u > floor_y + 0.1:
				ceil_y = minf(ceil_y, u)
	if roof != "none" and roof_sides[side] and lay.size() > 0:
		if d >= roof_cover and d <= outer_depth() + 2.0:
			ceil_y = minf(ceil_y, roof_height(side) - 1.2)
	return Vector2(floor_y, ceil_y)
