class_name MatchFactory
extends RefCounted
## Builds the simulation side of a match (players with attributes, formation
## slots and AI controllers, team brains, rules) without touching the scene
## tree, so the match scene and headless tests share exactly the same setup.

const SKIN_TONES := [Color(0.93, 0.76, 0.62), Color(0.78, 0.58, 0.44), Color(0.55, 0.38, 0.26), Color(0.36, 0.24, 0.16)]
const HAIR := [Color(0.08, 0.06, 0.05), Color(0.25, 0.15, 0.08), Color(0.55, 0.4, 0.2), Color(0.04, 0.04, 0.04)]


## Creates both squads in `ctx`. Returns the team brains (also added to ctx).
## `keeper_scale` is applied to the keeper of team `scaled_keeper_team` (or -1).
## `profiles` / `tactics`: per-team AIProfile and TeamTactics (defaults:
## Professional, Balanced).
## Copies database identity onto a player: appearance, body size, roles.
static func apply_record(p: FootballPlayer, r: PlayerRecord, td: TeamData) -> void:
	p.player_id = r.id
	p.appearance = td.appearances.get(r.id, {})
	p.height_scale = r.height_scale()
	p.body_mass_index = r.weight_kg / pow(r.height_cm / 100.0, 2.0)
	p.set_piece_roles = PackedStringArray()
	if r.id == td.captain_id:
		p.set_piece_roles.append("captain")
	for role in ["penalty", "free_kick", "corner"]:
		if str(td.takers.get(role, "")) == r.id:
			p.set_piece_roles.append(role)


static func build(ctx: SimContext, rules: MatchRules, teams: Array, formations: Array[Formation],
		scaled_keeper_team: int = -1, keeper_scale: float = 1.0, profiles: Array = [], tactics: Array = []) -> Array[TeamBrain]:
	rules.formations = formations
	var brains: Array[TeamBrain] = []
	for t in 2:
		var brain := TeamBrain.new(ctx, t, formations[t])
		var prof: AIProfile = profiles[t] if t < profiles.size() and profiles[t] != null else AIProfile.for_level(2)
		var tac: TeamTactics = tactics[t] if t < tactics.size() and tactics[t] != null else TeamTactics.preset("Balanced")
		brain.configure(tac, prof)
		brains.append(brain)
		ctx.brains.append(brain)
	for t in 2:
		var td: TeamData = teams[t]
		var f: Formation = formations[t]
		for i in f.slots.size():
			var keeper := i == 0
			var p := FootballPlayer.new()
			p.setup(FootballPlayer.Role.GOALKEEPER if keeper else FootballPlayer.Role.OUTFIELD, t, td.attributes[i], td.player_names[i], td.numbers[i])
			p.formation_slot = i
			if i < td.starter_records.size():
				apply_record(p, td.starter_records[i], td)
			p.kit_primary = td.keeper_color if keeper else td.primary_color
			p.kit_shorts = td.keeper_color.darkened(0.5) if keeper else td.shorts_color
			p.kit_socks = td.keeper_color if keeper else td.socks_color
			p.kit_def = td.kit("keeper") if keeper else td.outfield_kit()
			var h := hash(p.display_name)
			p.skin_tone = SKIN_TONES[absi(h) % SKIN_TONES.size()]
			p.hair_color = HAIR[absi(h / 7) % HAIR.size()]
			p.name = "T%d_%d" % [t, td.numbers[i]]
			p.position = f.world_position(i, ctx.attack_side(t), Vector3.ZERO, false)
			p.facing = Vector3(ctx.attack_side(t), 0, 0)
			ctx.add_player(p)
			if keeper:
				var kai := KeeperAI.new()
				kai.brain = brains[t]
				kai.profile = brains[t].profile
				if t == scaled_keeper_team:
					kai.skill_scale = keeper_scale
				p.controller = kai
			else:
				p.controller = OutfieldAI.new(brains[t])
	return brains
