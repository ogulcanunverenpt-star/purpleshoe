class_name TeamCrest
extends Control
## Vector club / national badge drawn from the database crest record
## {shape: shield|round|diamond|square, primary, secondary, text}.
## Original procedural artwork — no external logos.

var crest := {}


static func make(c: Dictionary, sz := 96.0) -> TeamCrest:
	var t := TeamCrest.new()
	t.crest = c
	t.custom_minimum_size = Vector2(sz, sz * 1.12)
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return t


func set_crest(c: Dictionary) -> void:
	crest = c
	queue_redraw()


func _outline(shape: String, r: Rect2) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var c := r.get_center()
	match shape:
		"round":
			var rad := minf(r.size.x, r.size.y) * 0.5
			for i in 48:
				var a := TAU * i / 48.0
				pts.append(c + Vector2(cos(a), sin(a)) * rad)
		"diamond":
			pts = PackedVector2Array([Vector2(c.x, r.position.y), Vector2(r.end.x, c.y), Vector2(c.x, r.end.y), Vector2(r.position.x, c.y)])
		"square":
			var k := r.size.x * 0.14
			pts = PackedVector2Array([r.position + Vector2(k, 0), Vector2(r.end.x - k, r.position.y), Vector2(r.end.x, r.position.y + k),
				Vector2(r.end.x, r.end.y - k), Vector2(r.end.x - k, r.end.y), Vector2(r.position.x + k, r.end.y),
				Vector2(r.position.x, r.end.y - k), Vector2(r.position.x, r.position.y + k)])
		_:  # shield
			var w := r.size.x
			var h := r.size.y
			var o := r.position
			pts.append(o)
			pts.append(o + Vector2(w * 0.5, h * 0.06))
			pts.append(o + Vector2(w, 0))
			pts.append(o + Vector2(w, h * 0.5))
			for i in range(1, 12):
				var t := i / 12.0
				pts.append(o + Vector2(w - t * w * 0.5, h * 0.5 + sin(t * PI * 0.5) * h * 0.5))
			for i in range(1, 12):
				var t2 := i / 12.0
				pts.append(o + Vector2(w * 0.5 - t2 * w * 0.5, h - (1.0 - cos(t2 * PI * 0.5)) * h * 0.5))
			pts.append(o + Vector2(0, h * 0.5))
	return pts


func _shrink(pts: PackedVector2Array, c: Vector2, f: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in pts:
		out.append(c + (p - c) * f)
	return out


func _draw() -> void:
	if crest.is_empty():
		return
	var shape := str(crest.get("shape", "shield"))
	var p1 := Color.html(str(crest.get("primary", "#888888")))
	var p2 := Color.html(str(crest.get("secondary", "#ffffff")))
	if absf(p1.get_luminance() - p2.get_luminance()) < 0.15:
		p2 = Color.WHITE if p1.get_luminance() < 0.5 else Color(0.08, 0.08, 0.1)
	var s := minf(size.x, size.y / 1.12)
	var r := Rect2(Vector2((size.x - s) * 0.5, (size.y - s * 1.12) * 0.5), Vector2(s, s * 1.12))
	if shape in ["round", "diamond", "square"]:
		r = Rect2(Vector2((size.x - s) * 0.5, (size.y - s) * 0.5), Vector2(s, s))
	var c := r.get_center()
	var outer := _outline(shape, r)
	# soft shadow
	draw_colored_polygon(_shrink(outer, c + Vector2(0, s * 0.04), 1.0), Color(0, 0, 0, 0.35))
	draw_colored_polygon(outer, p2)
	var inner := _shrink(outer, c, 0.86)
	draw_colored_polygon(inner, p1)
	# diagonal sash in the secondary colour, clipped to the inner badge
	var band := PackedVector2Array([c + Vector2(-s, s * 0.18), c + Vector2(s, -s * 0.42), c + Vector2(s, -s * 0.24), c + Vector2(-s, s * 0.36)])
	var clipped := Geometry2D.intersect_polygons(inner, band)
	for poly in clipped:
		draw_colored_polygon(poly, Color(p2, 0.9))
	var closed := outer.duplicate()
	closed.append(outer[0])
	draw_polyline(closed, Color(1, 1, 1, 0.25), maxf(1.0, s * 0.015), true)
	# monogram
	var txt := str(crest.get("text", ""))
	var f := UITheme.display_font(800)
	var fs := int(s * (0.3 if txt.length() <= 3 else 0.24))
	var tw := f.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
	var pos := c + Vector2(-tw.x * 0.5, fs * 0.36)
	draw_string_outline(f, pos, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, maxi(2, int(s * 0.04)), Color(p1.darkened(0.55), 0.9))
	draw_string(f, pos, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, p2 if p2.get_luminance() > p1.get_luminance() else Color.WHITE)
