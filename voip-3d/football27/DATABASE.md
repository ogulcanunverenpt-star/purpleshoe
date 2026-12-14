# FOOTBALL 27 — Football Database

Offline, file-based, data-driven squads. No live football APIs are used or needed.

## 1. What ships

| | |
|---|---|
| Nations | 8 fictional nations (Albrenn, Valdoria, Estmark, Corvenia, Saranto, Kalindor, Tamaru, Nuevara) |
| Clubs | 14 fictional clubs in 2 leagues (Albrenn Premier Division: 8, Primera Valdora: 6) |
| National teams | 4 (Albrenn, Valdoria, Estmark, Kalindor), picked from club players of that nationality |
| Competitions | 2 leagues, 1 continental club cup, 1 international tournament — **data only**, the competition modes are in development |
| Players | 322 (23 per club + 0 free agents in the shipped data; squads hold 16–30) |
| Stadiums | one per club plus national stadiums, each mapped to a `StadiumStyle` |

**All content is fictional and generated** by `scripts/data/db_generator.gd` (fixed seed 270027).
No real clubs, players, logos, kits or squad lists are included.

**Ratings are internal FOOTBALL 27 ratings.** Every player has `rating_source: "internal"` and
`meta.rating_note` says the ratings are not official ratings of any publisher or league. The
squad screen prints "Internal FOOTBALL 27 rating — not an official rating" on every player.

## 2. Files (`res://football27/data/database/`)

Separate JSON files so data domains can be edited independently:

| File | Content |
|---|---|
| `meta.json` | schema version, database version, season, reference date (ages are computed on it), rating note, **sources** (provenance list) |
| `nations.json` | id → name, 3-letter code, `fictional` |
| `competitions.json` | id → name, kind (`league`, `continental`, `international`), season, member teams |
| `stadiums.json` | id → name, city, nation, capacity, `style` (a `StadiumStyle` preset) |
| `teams.json` | list of clubs and national teams: kind, name, short name, nation, league, city, stadium, formation, tactics, squad (`starting` 11 / `bench` up to 9 / `reserves`), captain, takers (`penalty`, `free_kick`, `corner`), crest, `data_source` |
| `players.json` | player records (below) |
| `kits.json` | team id → `home`, `away`, `keeper` kit colours + stripe pattern, and `crest` |
| `appearances.json` | player id → visual references (below) |

### Player record

`id` (unique, `P00001`…), `first_name`, `last_name`, `known_as` (optional short name),
`nationality` (nation id), `date_of_birth` (ISO; age is derived), `height_cm`, `weight_kg`,
`preferred_foot` (`left`/`right`), `weak_foot` (1–5), `positions` (primary first; codes
`GK RB CB LB RWB LWB DM CM AM RM LM RW LW ST`), `shirt_number`, `overall`, `potential`,
`attributes` (28 ratings 1–99), `club_id`, `rating_source`, `data_source`.

Attributes: `acceleration sprint_speed finishing shot_power long_shots curve short_passing
long_passing crossing ball_control dribbling agility balance tackling marking interceptions
positioning strength stamina jumping heading composure reactions gk_diving gk_handling
gk_reflexes gk_positioning gk_kicking`.

`overall` is computed by `PlayerRecord.compute_overall()` from position-group weights
(GK/CB/FB/DM/CM/AM/WM/W/ST). Importing changed attributes without an `overall` column
recomputes it.

### Appearance (visual asset references)

`look_seed` (face shape seed), `ethnicity`, `skin` (MakeHuman skin material id), `hair`
(hairstyle id, empty = shaved), `hair_color`, `eye` (eye material), `brow` (eyebrow asset),
`beard` (0 none … 3 full). `CharacterLook.from_appearance()` builds the 3D character from this
plus the player's height and weight (BMI drives body build). Unknown ids are reported by
`CharacterLook.validate_appearance()`.

## 3. Gameplay effect of each attribute

Attributes are not cosmetic. Each one feeds a system; `tests/test_database.gd` measures the
effects marked ✔.

| Attribute | Effect |
|---|---|
| acceleration / sprint_speed | acceleration and top speed (`FootballPlayer`) |
| finishing | shot accuracy (`KickPlanner`, `shot_skill`) |
| long_shots | shot accuracy blends from finishing (≤16 m) to long shots (≥30 m) ✔ |
| shot_power | shot speed |
| curve | spin on finesse shots and curled passes |
| short_passing / long_passing | pass accuracy by pass type |
| crossing | cross accuracy ✔, and the AI's choice to cross |
| ball_control / dribbling | first touch, dribble touch distance, trap speed |
| agility | turning rate ✔ |
| balance | weight in physical contact (tackle success against the holder) ✔ |
| tackling | tackle and slide success, foul chance |
| marking | how tightly a defender marks ✔ |
| interceptions | reach advantage on passes from the other team ✔, AI anticipation |
| positioning | AI positioning and keeper positioning |
| strength | shielding and loose-ball contests |
| stamina | stamina drain |
| jumping | header jump height ✔ |
| heading | header accuracy and power |
| composure | kick error under pressure ✔ |
| reactions | reaction delays (AI and keeper) |
| weak_foot / preferred_foot | accuracy penalty when kicking with the weaker foot ✔ |
| gk_diving / handling / reflexes / positioning | dive reach, catch vs parry, reaction, angle play |
| gk_kicking | goal-kick and long-distribution accuracy |
| height_cm | head height (headers, aerial duels) and character size ✔ |
| weight_kg | character build |

Team data also has effects: formation and tactics preset (TeamBrain), **captain** (shown),
designated **penalty / free-kick / corner takers** (`MatchRules._choose_taker`, ✔), the bench
(substitutions), and the home stadium ("Home team's ground" in match setup).

## 4. Where the game reads it

- `FootballDB.shared()` loads the database once. If `user://database/` holds a valid edited copy
  it is used, otherwise the shipped `res://football27/data/database/`. Tests and AI simulations set
  `FootballDB.use_user_override = false` so they always use the shipped data.
- `ClubLibrary` lists every team; `FootballDB.team_data(id)` converts a team to `TeamData`
  (starting XI, bench, kits, formation, tactics, stadium, captain, takers, appearances).
- `MatchFactory.apply_record()` gives each player node its id, appearance, height, build and
  set-piece roles.
- `Substitutions` (in matches): up to 5 changes per team, made at the next stoppage, keepers
  only for keepers, players who went off cannot return. The computer manages AI teams from
  55' (tired players first). The human team uses Pause → SUBSTITUTIONS.

## 5. Squad management in the game (main menu → SQUADS & DATABASE)

- Choose any team, or the free-agent list.
- Starting XI by formation slot (fit rating per slot, `!` when the player is out of position),
  bench and reserves. **SWAP** two players; **AUTO-PICK XI** picks the best side for the
  formation.
- Formation, tactics preset, captain and penalty / free-kick / corner takers.
- Player details: biography, age, height, weight, foot, weak foot, positions, all 28 ratings,
  overall, potential, source. Edit short name and shirt number (duplicates refused).
- **Transfer** a player to another club or release him; sign free agents. Squads stay within
  16–30 players and a starter who leaves is replaced in the XI.
- **SAVE CHANGES** validates and writes `user://database/`; exhibition matches then use it.
  **REVERT TO SHIPPED DATA** deletes the edited copy.
- **EXPORT CSV** writes all CSV files to `user://export/`; **IMPORT CSV** merges files placed in
  `user://import/` (the button creates the folder and shows its full path).
- Automated (bot) runs never save.

## 6. CSV / JSON import and export

Command line (PowerShell, project root):

```powershell
.\tools\db_tool.ps1 validate                         # check the active database
.\tools\db_tool.ps1 export --out=C:/temp/f27 --format=csv   # or --format=json
.\tools\db_tool.ps1 import --in=C:/temp/f27          # merge into user://database (default --target=user)
.\tools\db_tool.ps1 import --in=C:/temp/f27 --target=base   # developers: write res://football27/data/database
.\tools\db_tool.ps1 revert                           # delete user://database
.\tools\db_tool.ps1 generate                         # rebuild the shipped fictional database
```

CSV files (UTF-8, header row, `;` separates list values such as positions):

| File | Key columns | Notes |
|---|---|---|
| `players.csv` | `id` | biography, ratings and `club_id`. Only the columns present are changed; a changed `club_id` is a transfer |
| `appearances.csv` | `player_id` | look_seed, ethnicity, skin, hair, hair_color, eye, brow, beard |
| `teams.csv` | `id` | name, formation, tactics, stadium, captain, `penalty_taker`, `free_kick_taker`, `corner_taker` |
| `squads.csv` | `team_id, player_id, part, order` | every team listed here has its squad **rebuilt** from these rows (`part` = starting / bench / reserves) |
| `kits.csv` | `team_id, item` | item = home / away / keeper / crest |
| `nations.csv`, `stadiums.csv`, `competitions.csv` | `id` | |
| `sources.csv` | `id` | **provenance**: name, licence, season, retrieved (date), url, description |

A JSON import folder uses the same file names as `data/database/`.

### Provenance rules (enforced by the importer)

- Every imported `players.csv` / `teams.csv` row must name a `data_source`.
- That source must be listed in `sources.csv` (or already in the database) **with a licence,
  a season and a retrieval date**. A `rating_source` other than `internal` must also be listed.
- Any error rejects the whole import and nothing is applied. The database is also fully
  validated (unique ids and shirt numbers, valid positions, nations, formations, tactics, kits,
  appearance ids, 11 starters with a keeper first, squad sizes, takers in the squad).

### Real-world data

Nothing real-world is shipped. Real squad data may only be imported from a source whose
licence allows it, recorded in `sources.csv` with season and retrieval date. Ratings from
another publisher's game must not be imported. Ratings you create yourself should use
`rating_source = internal` or your own documented source id.
