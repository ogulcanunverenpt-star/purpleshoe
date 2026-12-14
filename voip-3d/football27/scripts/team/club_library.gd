class_name ClubLibrary
extends RefCounted
## Teams available for matches, by index, from the football database
## (FootballDB: clubs first, then national teams). All shipped teams are
## original and fictional.


static func count() -> int:
	return FootballDB.shared().team_order.size()


static func team_id(i: int) -> String:
	var order: Array = FootballDB.shared().team_order
	return str(order[clampi(i, 0, order.size() - 1)])


static func index_of(id: String) -> int:
	return maxi(FootballDB.shared().team_order.find(id), 0)


static func club_name(i: int) -> String:
	return str(FootballDB.shared().team(team_id(i)).get("name", "?"))


## `db` = an edited working copy (pre-match line-up changes); default the shared database.
static func make(i: int, db: FootballDB = null) -> TeamData:
	return (db if db != null else FootballDB.shared()).team_data(team_id(i))


## Puts a team in its chosen kit ("home" or "away") before clash resolution.
static func wear(td: TeamData, kind: String) -> void:
	if kind != "away":
		return
	td.wear_away = true
	td.primary_color = td.away_primary
	td.socks_color = td.away_primary
	td.shorts_color = td.away_shorts


## Away side switches to its change kit when the colours would clash.
static func resolve_clash(home: TeamData, away: TeamData) -> void:
	var a := home.primary_color
	var b := away.primary_color
	var diff := Vector3(a.r - b.r, a.g - b.g, a.b - b.b).length()
	if diff < 0.45:
		# Switch to the change kit (keeps primary_color for HUD identity checks below).
		away.wear_away = true
		var c := away.away_primary
		if Vector3(a.r - c.r, a.g - c.g, a.b - c.b).length() < 0.45:
			away.away_primary = Color(0.94, 0.94, 0.96)
			away.away_shorts = b.darkened(0.3)
		away.primary_color = away.away_primary
		away.socks_color = away.away_primary
		away.shorts_color = away.away_shorts
	if Vector3(home.keeper_color.r - away.keeper_color.r, home.keeper_color.g - away.keeper_color.g, home.keeper_color.b - away.keeper_color.b).length() < 0.4:
		away.keeper_color = Color.from_hsv(fposmod(home.keeper_color.h + 0.5, 1.0), 0.8, 0.8)
