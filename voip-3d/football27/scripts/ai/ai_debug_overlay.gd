class_name AIDebugOverlay
extends Node3D
## Developer visualisation of the match AI (F3 cycles: off → players → + space map).
##   * each player's state label (and decision scores for the ball carrier),
##     a line to his movement target, his formation spot (small square);
##   * both teams' defensive lines;
##   * marking (magenta), lane blocking (orange), assigned runs (cyan);
##   * the ball carrier's evaluated passes, coloured by utility (red → green);
##   * mode 2: adds the pitch-control map of the team in possession (who
##     reaches each area first).
## Decision notes (top options with their scores) are shown for the carrier.
## Controllers only fill the debug fields while `enabled` is true.

static var enabled := false

var ctx: SimContext
var difficulty_text := ""
var mode := 0

var _lines: MeshInstance3D
var _heat: MeshInstance3D
var _im: ImmediateMesh
var _him: ImmediateMesh
var _labels := {}
var _panel: Label
var _layer: CanvasLayer

const STATE_COLORS := {
	"ON BALL": Color(1, 1, 1), "CHASE": Color(1, 0.9, 0.2), "PRESS": Color(1, 0.3, 0.2),
	"CONTAIN": Color(1, 0.6, 0.3), "COVER": Color(0.9, 0.5, 0.9), "BLOCK": Color(1, 0.6, 0.1),
	"MARK": Color(0.95, 0.3, 0.85), "RECOVER": Color(0.7, 0.7, 1), "SHAPE": Color(0.6, 0.6, 0.6),
	"SUPPORT": Color(0.3, 1, 0.5), "RUN": Color(0.2, 0.9, 1),
}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.no_depth_test = true
	mat.render_priority = 10
	_im = ImmediateMesh.new()
	_lines = MeshInstance3D.new()
	_lines.mesh = _im
	_lines.material_override = mat
	_lines.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_lines)
	var hmat := mat.duplicate() as StandardMaterial3D
	hmat.no_depth_test = false
	hmat.render_priority = 0
	_him = ImmediateMesh.new()
	_heat = MeshInstance3D.new()
	_heat.mesh = _him
	_heat.material_override = hmat
	_heat.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_heat)
	_layer = CanvasLayer.new()
	_layer.layer = 50
	add_child(_layer)
	_panel = Label.new()
	_panel.position = Vector2(20, 140)
	_panel.add_theme_font_size_override("font_size", 17)
	_panel.add_theme_color_override("font_color", Color(1, 1, 1))
	_panel.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	_panel.add_theme_constant_override("outline_size", 6)
	_layer.add_child(_panel)
	set_mode(mode)


func set_mode(m: int) -> void:
	mode = m
	enabled = mode > 0
	visible = enabled
	if _layer != null:
		_layer.visible = enabled
	for l in _labels.values():
		(l as Label3D).visible = enabled


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and (event as InputEventKey).keycode == KEY_F3:
		set_mode((mode + 1) % 3)
		get_viewport().set_input_as_handled()


func _exit_tree() -> void:
	enabled = false


func _process(_dt: float) -> void:
	if not enabled or ctx == null:
		return
	_im.clear_surfaces()
	_im.surface_begin(Mesh.PRIMITIVE_LINES)
	var team_cols := [Color(1, 0.35, 0.35), Color(0.4, 0.6, 1)]
	var info := PackedStringArray(["AI DEBUG (F3)  ·  difficulty: %s" % difficulty_text])
	for b in ctx.brains:
		var brain := b as TeamBrain
		var col: Color = team_cols[brain.team_id]
		var lx := brain.side() * brain.line_x
		_line(Vector3(lx, 0.06, -FieldDims.HALF_WIDTH), Vector3(lx, 0.06, FieldDims.HALF_WIDTH), Color(col, 0.7))
		var t := brain.live_tactics
		info.append("T%d %s %s  ·  %s%s  ·  shape %.0f%% attack  ·  line %.0f m  ·  press: %s" % [brain.team_id, brain.formation.display_name,
			t.preset_name, t.describe(), (" (%s)" % t.adjusted_reason) if t.adjusted_reason != "" else "",
			brain.shape_blend * 100.0, brain.line_x + FieldDims.HALF_LENGTH,
			(brain.press_reason if brain.presser != null else "-")])
		for p in brain.marks:
			var q: FootballPlayer = brain.marks[p]
			if is_instance_valid(p) and is_instance_valid(q):
				_line(_g(p.position), _g(q.position), Color(0.95, 0.3, 0.85, 0.8))
		for p in brain.lane_blocks:
			var q2: FootballPlayer = brain.lane_blocks[p]
			if is_instance_valid(p) and is_instance_valid(q2):
				_line(_g(p.position), _g(q2.position), Color(1, 0.6, 0.1, 0.8))
		for p in brain.runs:
			if is_instance_valid(p):
				var tgt: Vector3 = brain.runs[p]["target"]
				_arrow(_g(p.position), _g(tgt), Color(0.2, 0.9, 1, 0.9))
	# Players
	var holder := ctx.possession.holder
	for p in ctx.players:
		if not p.visible:
			continue
		var c: Color = STATE_COLORS.get(p.ai_state, Color(0.8, 0.8, 0.8))
		if p.ai_target != Vector3.ZERO and p.ai_state != "SET PIECE":
			_line(_g(p.position), _g(p.ai_target), Color(c, 0.55))
			_cross(_g(p.ai_target), 0.4, Color(c, 0.8))
		if p.role == FootballPlayer.Role.OUTFIELD and p.formation_slot >= 0 and ctx.brains.size() > p.team_id:
			var base := (ctx.brains[p.team_id] as TeamBrain).base_position(p, false)
			_square(_g(base), 0.35, Color(team_cols[p.team_id], 0.6))
		_label(p, c, p == holder)
	# Carrier's passing options
	if holder != null and not holder.is_human and ctx.brains.size() > holder.team_id:
		var opts: Array = (ctx.brains[holder.team_id] as TeamBrain).debug_pass_options
		var lo := INF
		var hi := -INF
		for o in opts:
			lo = minf(lo, float(o["u"]))
			hi = maxf(hi, float(o["u"]))
		for o in opts:
			var f := (float(o["u"]) - lo) / maxf(hi - lo, 0.001)
			var oc := Color(1, 0.15, 0.1).lerp(Color(0.2, 1, 0.3), f)
			_line(_g(holder.position) + Vector3(0, 0.1, 0), _g(o["aim"]) + Vector3(0, 0.1, 0), Color(oc, 0.5 + 0.5 * f))
	_im.surface_end()
	_heat.visible = mode == 2
	if mode == 2:
		_draw_heat()
	_panel.text = "\n".join(info) + "\nLines: target (state colour) · square = formation spot · magenta = marking · orange = lane block · cyan = run · passes red→green by value"


func _draw_heat() -> void:
	_him.clear_surfaces()
	var team := ctx.possession.team_in_possession()
	if team < 0:
		team = 0
	var brain := ctx.brains[team] as TeamBrain
	var cw := FieldDims.LENGTH / TeamBrain.GRID_COLS
	var ch := FieldDims.WIDTH / TeamBrain.GRID_ROWS
	_him.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for r in TeamBrain.GRID_ROWS:
		for c in TeamBrain.GRID_COLS:
			var v := brain.control[r * TeamBrain.GRID_COLS + c]
			var col := Color(0.15, 0.4, 1.0).lerp(Color(1.0, 0.25, 0.15), v) if team == 0 else Color(1.0, 0.25, 0.15).lerp(Color(0.15, 0.4, 1.0), v)
			col.a = 0.16
			var x0 := -FieldDims.HALF_LENGTH + c * cw
			var z0 := -FieldDims.HALF_WIDTH + r * ch
			var a := Vector3(x0, 0.04, z0)
			var b := Vector3(x0 + cw, 0.04, z0)
			var d := Vector3(x0 + cw, 0.04, z0 + ch)
			var e := Vector3(x0, 0.04, z0 + ch)
			for v3 in [a, b, d, a, d, e]:
				_him.surface_set_color(col)
				_him.surface_add_vertex(v3)
	_him.surface_end()


func _label(p: FootballPlayer, c: Color, is_holder: bool) -> void:
	var l: Label3D = _labels.get(p)
	if l == null:
		l = Label3D.new()
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		l.no_depth_test = true
		l.fixed_size = true
		l.pixel_size = 0.0004
		l.font_size = 28
		l.outline_size = 10
		l.render_priority = 11
		l.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
		add_child(l)
		_labels[p] = l
	l.visible = true
	l.position = p.position + Vector3(0, 2.3, 0)
	l.modulate = c
	var txt := p.ai_state
	if is_holder and p.ai_note != "":
		txt += "\n" + p.ai_note
	l.text = txt


static func _g(v: Vector3) -> Vector3:
	return Vector3(v.x, 0.08, v.z)


func _line(a: Vector3, b: Vector3, c: Color) -> void:
	_im.surface_set_color(c)
	_im.surface_add_vertex(a)
	_im.surface_set_color(c)
	_im.surface_add_vertex(b)


func _cross(p: Vector3, s: float, c: Color) -> void:
	_line(p + Vector3(-s, 0, -s), p + Vector3(s, 0, s), c)
	_line(p + Vector3(-s, 0, s), p + Vector3(s, 0, -s), c)


func _square(p: Vector3, s: float, c: Color) -> void:
	var a := p + Vector3(-s, 0, -s)
	var b := p + Vector3(s, 0, -s)
	var d := p + Vector3(s, 0, s)
	var e := p + Vector3(-s, 0, s)
	_line(a, b, c)
	_line(b, d, c)
	_line(d, e, c)
	_line(e, a, c)


func _arrow(a: Vector3, b: Vector3, c: Color) -> void:
	_line(a, b, c)
	var dir := (b - a)
	dir.y = 0.0
	if dir.length() < 0.1:
		return
	dir = dir.normalized()
	var side := Vector3(-dir.z, 0, dir.x)
	_line(b, b - dir * 1.2 + side * 0.6, c)
	_line(b, b - dir * 1.2 - side * 0.6, c)
