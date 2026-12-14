class_name SubsPanel
extends PanelContainer
## Pause-menu substitutions: pick a player on the pitch and one from the bench.
## The change is made at the next stoppage (Laws), up to 5 per match.

signal closed

var subs: Substitutions
var team := 0

var _on: ItemList
var _bench: ItemList
var _status: Label
var _pending: Label
var _on_players: Array = []
var _bench_recs: Array = []


func _ready() -> void:
	theme = UITheme.get_theme()
	add_theme_stylebox_override("panel", UITheme.box(UITheme.PANEL, 16, 1, Color(1, 1, 1, 0.08)))
	custom_minimum_size = Vector2(1180, 0)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	add_child(v)
	var title := UITheme.label("SUBSTITUTIONS", 40, UITheme.TEXT, 900)
	title.add_theme_font_override("font", UITheme.display_font())
	v.add_child(title)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 20)
	v.add_child(h)
	_on = _list(h, "ON THE PITCH  (stamina)")
	_bench = _list(h, "BENCH  (internal rating)")
	_status = UITheme.label("", 20, UITheme.TEXT_DIM)
	v.add_child(_status)
	_pending = UITheme.label("", 18, UITheme.ACCENT2)
	_pending.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_pending)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 12)
	v.add_child(hb)
	var go := Button.new()
	go.text = "MAKE CHANGE"
	go.custom_minimum_size = Vector2(260, 56)
	go.pressed.connect(_make_change)
	hb.add_child(go)
	var cancel := Button.new()
	cancel.text = "CANCEL PENDING"
	cancel.custom_minimum_size = Vector2(260, 56)
	cancel.pressed.connect(func() -> void:
		subs.cancel_all(team)
		refresh())
	hb.add_child(cancel)
	var back := Button.new()
	back.text = "BACK"
	back.custom_minimum_size = Vector2(200, 56)
	back.pressed.connect(func() -> void: closed.emit())
	hb.add_child(back)


func _list(parent: Control, heading: String) -> ItemList:
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(v)
	v.add_child(UITheme.label(heading, 20, UITheme.TEXT_DIM, 700))
	var l := ItemList.new()
	l.custom_minimum_size = Vector2(560, 460)
	l.add_theme_font_size_override("font_size", 20)
	v.add_child(l)
	return l


func focus_first() -> void:
	refresh()
	_on.grab_focus()


func refresh() -> void:
	if subs == null:
		return
	_on.clear()
	_bench.clear()
	_on_players.clear()
	_bench_recs.clear()
	var f: Formation = subs.rules.formations[team]
	for p in subs.ctx.players:
		if p.team_id != team or p.sent_off:
			continue
		var role := f.role(p.formation_slot) if f != null and p.formation_slot >= 0 else ""
		_on.add_item("%2d  %-4s %s   %d%%" % [p.shirt_number, role, p.display_name, int(round(p.stamina * 100.0))])
		_on_players.append(p)
	for r: PlayerRecord in subs.bench[team]:
		_bench.add_item("%2d  %-4s %s   %d" % [r.shirt_number, r.primary_position(), r.display_name(), r.overall])
		_bench_recs.append(r)
	_status.text = "%d of %d substitutions left · changes are made at the next stoppage" % [subs.remaining(team), Substitutions.MAX_SUBS]
	var lines := PackedStringArray()
	for r in subs.pending:
		if r["team"] == team:
			lines.append("Waiting: %s off, %s on" % [(r["out"] as FootballPlayer).display_name, (r["rec"] as PlayerRecord).display_name()])
	for h in subs.history:
		if h[1] == team:
			lines.append("%d'  %s off, %s on" % [h[0], h[2], h[3]])
	_pending.text = "\n".join(lines)


func _make_change() -> void:
	var a := _on.get_selected_items()
	var b := _bench.get_selected_items()
	if a.is_empty() or b.is_empty():
		_status.text = "Select a player on the pitch and a substitute."
		return
	var err := subs.request(team, _on_players[a[0]], _bench_recs[b[0]])
	refresh()
	if err != "":
		_status.text = err
	else:
		AudioBank.play("ui_click", -4.0)
