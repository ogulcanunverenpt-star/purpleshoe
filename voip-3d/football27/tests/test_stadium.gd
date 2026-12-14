extends TestBase
## Stadium construction, atmosphere and presentation tests.


func _styles() -> Array:
	var out: Array = []
	for id in StadiumStyle.IDS:
		out.append(StadiumStyle.preset(id))
	return out


func test_presets_are_distinct_and_named() -> void:
	var names := {}
	for s: StadiumStyle in _styles():
		check(s.name != "" and s.label != "", "%s has a name and label" % s.id)
		check(not names.has(s.name), "%s name is unique" % s.id)
		names[s.name] = true
	check(StadiumStyle.display_names().size() == StadiumStyle.IDS.size(), "one display name per style")
	done()


func test_layout_headroom_and_monotonic_tiers() -> void:
	for s: StadiumStyle in _styles():
		for side in 4:
			var lay := StadiumStyle.layout(s.tiers_for_side(side))
			for i in lay.size():
				var t: Dictionary = lay[i]
				check(float(t["back_h"]) >= 2.2, "%s side %d tier %d back wall headroom >= 2.2 m" % [s.id, side, i])
				check(float(t["y_end"]) > float(t["y0"]), "%s side %d tier %d rises" % [s.id, side, i])
				if i > 0:
					var prev: Dictionary = lay[i - 1]
					check(float(t["y0"]) > float(prev["y_end"]) - 0.01, "%s side %d tier %d sits above the tier below" % [s.id, side, i])
					# Upper tiers may overhang the tier below; spectators under the
					# overhang still need standing headroom.
					var d := float(t["d0"]) + 0.3
					var seat := StadiumStyle.seat_height_at(prev, d)
					if seat >= 0.0 and d < float(prev["d_end"]):
						check(StadiumStyle.underside_at(t, d) - seat >= 2.0, "%s side %d tier %d overhang leaves 2 m headroom" % [s.id, side, i])
	done()


func test_stands_are_outside_the_boards() -> void:
	for s: StadiumStyle in _styles():
		var half := s.ring_half()
		check(half.x > FieldDims.HALF_LENGTH + FieldDims.BOARD_OFFSET + 1.0, "%s end stands beyond the end boards" % s.id)
		check(half.y > FieldDims.HALF_WIDTH + FieldDims.BOARD_OFFSET + 1.0, "%s side stands beyond the side boards" % s.id)
		# Tunnel and dugouts sit in front of the main stand.
		check(s.setback.y >= 8.0, "%s leaves room for the technical area" % s.id)
	done()


func test_cameras_are_in_open_air() -> void:
	for s: StadiumStyle in _styles():
		var half := s.ring_half()
		# Broadcast camera (CameraRig default pose) sits on side 1.
		var bc := Vector3(0.0, 17.0, FieldDims.HALF_WIDTH + 9.0)
		var d := bc.z - half.y
		if d > 0.0:
			var c := s.clearance_at(1, d)
			check(bc.y > c.x + 1.0 and bc.y < c.y - 1.0, "%s broadcast camera clear of seats and roof (floor %.1f ceiling %.1f)" % [s.id, c.x, c.y])
		# Pitch-level camera is inside the boards.
		check(FieldDims.HALF_WIDTH + 2.6 < FieldDims.HALF_WIDTH + FieldDims.BOARD_OFFSET, "%s pitch camera inside the boards" % s.id)
		# Aerial camera (CameraRig: height 58 m, 0.55 * h toward +Z) hangs over the pitch.
		check(58.0 * 0.55 < half.y - 1.0, "%s aerial camera over the open bowl" % s.id)
	done()


func test_atmosphere_presets() -> void:
	var day := Atmosphere.params("day", "clear")
	var night := Atmosphere.params("night", "clear")
	var sunset := Atmosphere.params("sunset", "clear")
	var rain := Atmosphere.params("day", "rain")
	var fog := Atmosphere.params("day", "fog")
	check(float(night["floodlights"]) > 0.9, "floodlights on at night")
	check(float(day["floodlights"]) < 0.1, "floodlights off on a clear day")
	check((sunset["sun_dir"] as Vector3).y < (day["sun_dir"] as Vector3).y, "sunset sun lower than day sun")
	check(float(rain["wetness"]) > 0.9 and float(rain["rain"]) > 0.9, "rain wets the pitch and spawns particles")
	check(float(day["wetness"]) == 0.0 and float(day["rain"]) == 0.0, "clear day is dry")
	check(float(fog["fog_density"]) > float(day["fog_density"]) * 5.0, "fog is much denser than clear air")
	for t in Atmosphere.TIMES:
		for w in Atmosphere.WEATHERS:
			var p := Atmosphere.params(t, w)
			check(float(p["key_energy"]) > 0.0 and float(p["exposure"]) > 0.0, "%s/%s has light" % [t, w])
	done()


func test_intro_path_clears_the_roofs() -> void:
	for s: StadiumStyle in _styles():
		var outer := s.ring_half() + Vector2(s.outer_depth(), s.outer_depth())
		var roof_top := s.roof_height(0) + 2.0
		var intro := StadiumIntro.new()
		intro.shots = StadiumIntro.build_shots(outer, roof_top)
		var total := 0.0
		for sh in intro.shots:
			total += float(sh["dur"])
		var bad := 0
		var t := 0.0
		while t <= total:
			var pose := intro.pose_at(t)
			var p: Vector3 = pose["pos"]
			var over_stands := (absf(p.x) > s.ring_half().x or absf(p.z) > s.ring_half().y) \
				and absf(p.x) < outer.x + 3.0 and absf(p.z) < outer.y + 3.0
			if over_stands and p.y < roof_top + 1.0 and not _open_air(s, p):
				bad += 1
				print("        %s intro t=%.2f shot %d pos %s" % [s.id, t, pose["shot"], p])
			check(p.y > 0.5, "%s intro camera above the ground at t=%.1f" % [s.id, t])
			t += 0.05
		check(bad == 0, "%s intro never passes through the stands or roof (%d bad samples)" % [s.id, bad])
		var end := intro.pose_at(total)
		check((end["pos"] as Vector3).distance_to(Vector3(0, 17, FieldDims.HALF_WIDTH + 9.0)) < 0.5, "%s intro ends at the broadcast pose" % s.id)
		intro.free()
	done()


func test_build_every_style_headless() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	for id in StadiumStyle.IDS:
		var st := StadiumBuilder.new().configure({"stadium": id, "time": "night", "weather": "rain"})
		tree.root.add_child(st)
		st.build()
		check(st.spectators > 0, "%s has spectators (%d)" % [id, st.spectators])
		if id != "training":
			check(st.spectators > 8000, "%s has a stadium-sized crowd (%d)" % [id, st.spectators])
		check(st.sections().size() > 0, "%s has stand sections" % id)
		check(st.roof_top() > 5.0, "%s has height" % id)
		# Nothing solid in the field of play: every mesh's bounds stay out of
		# the pitch volume except the pitch, goals, nets, flags and rain.
		var intruders := 0
		for n in st.find_children("*", "MeshInstance3D", true, false):
			var mi := n as MeshInstance3D
			var aabb := _xf_to(st, mi) * mi.get_aabb()
			if aabb.size.y < 0.05 or aabb.position.y < -50.0:
				continue   # flat (pitch / ground / markings)
			var inside := aabb.position.x > -FieldDims.HALF_LENGTH + 0.5 and aabb.end.x < FieldDims.HALF_LENGTH - 0.5 \
				and aabb.position.z > -FieldDims.HALF_WIDTH + 0.5 and aabb.end.z < FieldDims.HALF_WIDTH - 0.5 and aabb.position.y < 3.0
			if inside:
				intruders += 1
				print("        intruder: ", mi.name, " in ", mi.get_parent().name, " ", aabb)
		check(intruders == 0, "%s keeps the field of play clear" % id)
		st.crowd_event("goal", 0)
		st.crowd_event("save", -1)
		st.set_scoreboard(2, 1, "45:00", "HALF-TIME")
		st.screen_message("FULL-TIME", 2.0)
		tree.root.remove_child(st)
		st.free()
	done()


## Transform of a node relative to an ancestor (works outside the scene tree).
static func _xf_to(root: Node3D, n: Node3D) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var cur: Node = n
	while cur != null and cur != root:
		if cur is Node3D:
			xf = (cur as Node3D).transform * xf
		cur = cur.get_parent()
	return xf


## True if p (over a straight side's stand) is between the seats and whatever
## is above them.
static func _open_air(s: StadiumStyle, p: Vector3) -> bool:
	var half := s.ring_half()
	var dx := absf(p.x) - half.x
	var dz := absf(p.z) - half.y
	if dx > 0.0 and dz > 0.0:
		return false   # corner: treat as solid
	var side := (2 if p.x > 0.0 else 3) if dx > dz else (1 if p.z > 0.0 else 0)
	var c := s.clearance_at(side, maxf(dx, dz))
	return p.y > c.x + 0.5 and p.y < c.y - 0.5
