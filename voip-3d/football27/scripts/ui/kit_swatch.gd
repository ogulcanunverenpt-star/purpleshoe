class_name KitSwatch
extends Control
## Flat jersey + shorts illustration of a kit dictionary (same patterns as the
## kit shader: 0 plain, 1 stripes, 2 hoops, 3 halves, 4 sash, 5 pinstripes, 6 gradient).

var kit := {}


static func make(k: Dictionary, sz := Vector2(120, 140)) -> KitSwatch:
	var s := KitSwatch.new()
	s.kit = k
	s.custom_minimum_size = sz
	s.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return s


func set_kit(k: Dictionary) -> void:
	kit = k
	queue_redraw()


func _col(key: String, fallback: Color) -> Color:
	var v: Variant = kit.get(key, fallback)
	return v if v is Color else Color.html(str(v))


func _draw() -> void:
	if kit.is_empty():
		return
	var w := size.x
	var h := size.y
	var prim := _col("primary", Color.GRAY)
	var sec := _col("secondary", prim)
	var trim := _col("trim", sec)
	var shorts := _col("shorts", Color.WHITE)
	var pattern := int(kit.get("pattern", 0))
	var sx := w / 120.0
	var sy := h / 140.0
	var shirt := PackedVector2Array()
	for p in [Vector2(38, 6), Vector2(48, 10), Vector2(60, 12), Vector2(72, 10), Vector2(82, 6), Vector2(108, 22), Vector2(100, 44),
			Vector2(88, 38), Vector2(88, 92), Vector2(32, 92), Vector2(32, 38), Vector2(20, 44), Vector2(12, 22)]:
		shirt.append(Vector2(p.x * sx, p.y * sy))
	draw_colored_polygon(shirt, prim)
	# pattern clipped to the shirt
	var stripes: Array[PackedVector2Array] = []
	match pattern:
		1, 5:
			var n := 6 if pattern == 1 else 14
			var bw := (0.5 if pattern == 1 else 0.14) * 120.0 / n
			for i in n:
				var x0 := (i + 0.25) * 120.0 / n
				stripes.append(_rect(x0 * sx, 0, bw * sx, h))
		2:
			for i in 5:
				stripes.append(_rect(0, (14 + i * 17) * sy, w, 8 * sy))
		3:
			stripes.append(_rect(60 * sx, 0, w, h))
		4:
			stripes.append(PackedVector2Array([Vector2(30 * sx, 14 * sy), Vector2(46 * sx, 14 * sy), Vector2(92 * sx, 92 * sy), Vector2(76 * sx, 92 * sy)]))
		6:
			stripes.append(_rect(0, 64 * sy, w, h))
	for poly in stripes:
		for piece in Geometry2D.intersect_polygons(shirt, poly):
			draw_colored_polygon(piece, sec)
	# collar + cuffs
	draw_polyline(PackedVector2Array([Vector2(48 * sx, 10 * sy), Vector2(60 * sx, 18 * sy), Vector2(72 * sx, 10 * sy)]), trim, 3.0 * sx, true)
	draw_line(Vector2(100 * sx, 44 * sy), Vector2(108 * sx, 22 * sy), trim, 3.0 * sx, true)
	draw_line(Vector2(20 * sx, 44 * sy), Vector2(12 * sx, 22 * sy), trim, 3.0 * sx, true)
	var closed := shirt.duplicate()
	closed.append(shirt[0])
	draw_polyline(closed, Color(0, 0, 0, 0.35), 1.5, true)
	# shorts
	var sh := PackedVector2Array([Vector2(32 * sx, 96 * sy), Vector2(88 * sx, 96 * sy), Vector2(92 * sx, 132 * sy),
		Vector2(64 * sx, 132 * sy), Vector2(60 * sx, 118 * sy), Vector2(56 * sx, 132 * sy), Vector2(28 * sx, 132 * sy)])
	draw_colored_polygon(sh, shorts)
	var sc := sh.duplicate()
	sc.append(sh[0])
	draw_polyline(sc, Color(0, 0, 0, 0.35), 1.5, true)
	if kit.has("number"):
		var f := UITheme.display_font(800)
		var txt := str(kit["number"])
		var fs := int(30 * sy)
		var tw := f.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var tc := Color.WHITE if prim.get_luminance() < 0.55 else Color(0.08, 0.08, 0.1)
		draw_string(f, Vector2(60 * sx - tw * 0.5, 66 * sy), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, tc)


func _rect(x: float, y: float, w: float, h: float) -> PackedVector2Array:
	return PackedVector2Array([Vector2(x, y), Vector2(x + w, y), Vector2(x + w, y + h), Vector2(x, y + h)])
