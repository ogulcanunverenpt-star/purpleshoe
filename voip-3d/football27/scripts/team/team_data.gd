class_name TeamData
extends Resource
## Squad + identity for a team (from FootballDB.team_data(), or generated for tests).

@export var team_name := "Team"
@export var short_name := "TEM"
@export var primary_color := Color(0.9, 0.1, 0.15)
@export var secondary_color := Color(1, 1, 1)
@export var shorts_color := Color(1, 1, 1)
@export var socks_color := Color(0.9, 0.1, 0.15)
@export var keeper_color := Color(0.1, 0.8, 0.3)
## Home kit pattern: 0 plain, 1 stripes, 2 hoops, 3 halves, 4 sash, 5 pinstripes, 6 gradient.
@export var pattern := 0
@export var trim_color := Color(1, 1, 1)
@export var away_primary := Color(0.95, 0.95, 0.97)
@export var away_secondary := Color(0.2, 0.2, 0.25)
@export var away_shorts := Color(0.95, 0.95, 0.97)
@export var away_pattern := 0
@export var boot_color := Color(0.05, 0.05, 0.06)
@export var boot_accent := Color(0.95, 0.95, 0.98)
## When true the team wears its change kit (set by ClubLibrary.resolve_clash).
@export var wear_away := false
@export var formation_id := "4-3-3"
@export var player_names: PackedStringArray = []
@export var numbers: PackedInt32Array = []
@export var attributes: Array[PlayerAttributes] = []
## Database link (empty for generated test squads): starting XI and bench
## records, appearance per player id, captain and set-piece takers.
var team_id := ""
var tactics_preset := "Balanced"
var stadium_name := ""
var stadium_style := ""
var crest := {}
var starter_records: Array = []   # PlayerRecord, formation-slot order
var bench_records: Array = []     # PlayerRecord
var appearances := {}             # player id -> appearance
var captain_id := ""
var takers := {}                  # "penalty" / "free_kick" / "corner" -> player id

const _FIRST := ["Arin", "Teo", "Malik", "Joren", "Ravi", "Luca", "Emre", "Kofi", "Niall", "Santi",
	"Idris", "Mateo", "Yuki", "Bram", "Dario", "Ilan", "Kian", "Oskar", "Rafe", "Tomas", "Zeki", "Ade"]
const _LAST_A := ["Vel", "Mor", "Kas", "Bren", "Dal", "Tor", "Fen", "Ash", "Rov", "Sel", "Var", "Quin", "Hal", "Ore"]
const _LAST_B := ["ano", "ström", "ez", "ani", "dell", "ova", "son", "ari", "ito", "ek", "ford", "umi", "ens", "ard"]


## Kit description used by FootballerAvatar: kind = "home", "away" or "keeper".
func kit(kind: String) -> Dictionary:
	var k := {}
	match kind:
		"keeper":
			k = {"primary": keeper_color, "secondary": keeper_color.darkened(0.35), "trim": Color(0.08, 0.08, 0.1),
				"shorts": keeper_color.darkened(0.5), "socks": keeper_color, "pattern": 6, "keeper": true,
				"glove": Color(0.96, 0.96, 0.98), "glove_palm": keeper_color.darkened(0.4)}
		"away":
			k = {"primary": away_primary, "secondary": away_secondary, "trim": away_secondary,
				"shorts": away_shorts, "socks": away_primary, "pattern": away_pattern}
		_:
			k = {"primary": primary_color, "secondary": secondary_color, "trim": trim_color,
				"shorts": shorts_color, "socks": socks_color, "pattern": pattern}
	var pr: Color = k["primary"]
	k["text_color"] = Color(0.05, 0.06, 0.1) if pr.get_luminance() > 0.6 else Color(0.98, 0.98, 1.0)
	var sh: Color = k["shorts"]
	k["shorts_text"] = Color(0.05, 0.06, 0.1) if sh.get_luminance() > 0.6 else Color(0.98, 0.98, 1.0)
	k["boot"] = boot_color
	k["boot_accent"] = boot_accent
	return k


func outfield_kit() -> Dictionary:
	return kit("away" if wear_away else "home")


## Deterministically generates an original fictional squad.
static func generate(team_name_in: String, short: String, primary: Color, seed_value: int, quality: float) -> TeamData:
	var t := TeamData.new()
	t.team_name = team_name_in
	t.short_name = short
	t.primary_color = primary
	t.socks_color = primary
	t.secondary_color = Color.WHITE
	t.shorts_color = primary.darkened(0.55) if primary.get_luminance() > 0.5 else Color(0.96, 0.96, 0.98)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	t.keeper_color = Color.from_hsv(fposmod(primary.h + 0.33, 1.0), 0.8, 0.85)
	var nums := [1, 3, 4, 5, 2, 6, 8, 10, 11, 9, 7]
	for i in 11:
		var nm: String = "%s %s%s" % [_FIRST[rng.randi() % _FIRST.size()], _LAST_A[rng.randi() % _LAST_A.size()], _LAST_B[rng.randi() % _LAST_B.size()]]
		t.player_names.append(nm)
		t.numbers.append(nums[i])
		if i == 0:
			t.attributes.append(PlayerAttributes.make_keeper(rng, quality))
		else:
			t.attributes.append(PlayerAttributes.make_outfield(rng, quality))
	return t
