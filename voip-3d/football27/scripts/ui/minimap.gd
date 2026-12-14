class_name Minimap
extends Control
## Radar: pitch outline, players as team markers, ball in white, the
## controlled player ringed. Colour-blind mode: blue circles vs orange squares.

var ctx: SimContext
var team_colors := [UITheme.ACCENT, UITheme.DANGER]
var human: FootballPlayer


func _process(_dt: float) -> void:
	queue_redraw()


func _to_map(p: Vector3, r: Rect2) -> Vector2:
	return r.position + Vector2((p.x / FieldDims.LENGTH + 0.5) * r.size.x, (p.z / FieldDims.WIDTH + 0.5) * r.size.y)


func _draw() -> void:
	var s := size
	draw_rect(Rect2(Vector2.ZERO, s), Color(UITheme.BG, 0.78))
	var r := Rect2(Vector2(10, 10), s - Vector2(20, 20))
	draw_rect(r, Color(0.08, 0.3, 0.17, 0.5))
	var line := Color(1, 1, 1, 0.35)
	draw_rect(r, line, false, 1.5)
	draw_line(Vector2(r.get_center().x, r.position.y), Vector2(r.get_center().x, r.end.y), line, 1.5)
	draw_arc(r.get_center(), FieldDims.CENTRE_CIRCLE_RADIUS / FieldDims.LENGTH * r.size.x, 0, TAU, 32, line, 1.5)
	for side in [-1, 1]:
		var pa_w := FieldDims.PENALTY_AREA_WIDTH / FieldDims.WIDTH * r.size.y
		var pa_d := FieldDims.PENALTY_AREA_DEPTH / FieldDims.LENGTH * r.size.x
		var x0 := r.position.x if side < 0 else r.end.x - pa_d
		draw_rect(Rect2(Vector2(x0, r.position.y + (r.size.y - pa_w) * 0.5), Vector2(pa_d, pa_w)), line, false, 1.5)
	draw_rect(Rect2(Vector2.ZERO, Vector2(s.x, 3)), UITheme.ACCENT)
	if ctx == null:
		return
	var gs := get_node_or_null("/root/GameSettings")
	var cb: bool = gs != null and gs.colorblind
	var cols: Array = gs.marker_colors(team_colors[0], team_colors[1]) if gs != null else team_colors
	for p in ctx.players:
		if not p.visible:
			continue
		var c: Color = cols[p.team_id % 2]
		if p.role == FootballPlayer.Role.GOALKEEPER:
			c = c.lerp(Color.WHITE, 0.45)
		var mp := _to_map(p.position, r)
		if p == human:
			draw_arc(mp, 9.0, 0, TAU, 20, Color.WHITE, 2.0, true)
		if cb and p.team_id % 2 == 1:
			draw_rect(Rect2(mp - Vector2(5, 5), Vector2(10, 10)), c)
			draw_rect(Rect2(mp - Vector2(5, 5), Vector2(10, 10)), Color(0, 0, 0, 0.6), false, 1.0)
		else:
			draw_circle(mp, 5.5, c)
			draw_arc(mp, 5.5, 0, TAU, 14, Color(0, 0, 0, 0.6), 1.0, true)
	var bp := _to_map(ctx.ball.state.position, r)
	draw_circle(bp, 4.0, Color.WHITE)
	draw_arc(bp, 4.0, 0, TAU, 12, Color(0, 0, 0, 0.8), 1.0, true)
