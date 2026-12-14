# FOOTBALL 27 — Technical Architecture

## 1. Technology choice
| Requirement | Choice | Why |
|---|---|---|
| Free, open-source, native Windows 3D | **Godot 4.7.2 stable** (MIT) | Modern Forward+ renderer (PBR, SSAO, glow, shadow cascades), small footprint, no royalties, headless mode for automated tests |
| Language | **GDScript (typed)** | Fast iteration, no external toolchain; hot paths kept small. C# (.NET 8 is installed) remains an option for heavy AI later |
| Physics | **Custom deterministic ball + kinematic players** | Engine rigid bodies cannot model drag crisis, Magnus, shell rolling or be re-simulated cheaply for AI prediction and inverse kick solving |
| Assets | Procedural meshes, shaders and synthesised audio | Zero licensing risk; ASSET_MANIFEST tracks any future CC0 imports |

Development machine (inspected 2026-12-10): Intel Core Ultra 7 256V (8C), Intel Arc 140V 8 GB,
15.6 GB RAM, Windows 11, 2560×1600. Git 2.55, Python 3.13, Node, .NET installed.

## 2. Layering
```
 Presentation   scenes/, scripts/ui, scripts/world, scripts/camera, scripts/training
      │  listens to SimContext.events (signals), reads state
 Simulation     scripts/gameplay  SimContext · PossessionSystem · KickPlanner · KickSolver
      │                           SimEvents · KickRequest
 Actors         scripts/player    FootballPlayer (kinematics + actions) · PlayerModel (visual)
                scripts/ai        PlayerController ← HumanController / SupportAI / DefenderAI /
                                  KeeperAI / AttackerBot / OutfieldAI
                                  TeamBrain (team level) · TeamTactics · AIProfile · AIDebugOverlay
 Physics core   scripts/ball      BallPhysics (pure static) · BallState · BallWorld · Ball (node)
 Data           scripts/core FieldDims · scripts/team Formation, TeamData · PlayerAttributes
 Services       scripts/autoload  GameSettings · SceneRouter · AudioBank · DebugCapture
```
Rule: lower layers never reference higher ones or autoloads. This keeps the physics,
possession, kick and AI layers unit-testable headless and reusable for 11v11.

## 3. Simulation loop (120 Hz, `SimContext.tick`)
1. `TeamBrain.update` per side (10 Hz decisions: chaser, presser, cover, marks, offside line,
   formation block positions).
2. Controllers write intents (`move_intent`, `sprint_intent`, `walk_intent`, `look_target`, kick
   requests, slide/tackle).
3. `FootballPlayer.integrate` — actions (kick wind-up/contact with planted-foot positioning,
   header jump, slide, tackle resolution, dive), locomotion, stamina/fatigue, facing, arena clamp.
4. Player separation (strength-weighted).
5. `PossessionSystem.update` (only while `MatchRules.possession_active()`) — loose-ball claims,
   ground and chest/thigh first touch, dribble touches, interceptions.
6. Player body capsules → `BallWorld.dynamic_segments` (sliding/heading players excluded).
7. `Ball.simulate` — 3 sub-steps of `BallPhysics.step` (360 Hz) with world collisions; body
   deflections become `possession.last_touch` and emit `body_deflection`.
8. `MatchRules.update` — clock, goal / out-of-play detection, restart state machine.
9. Procedural animation.
An intercept-time cache (per player per tick) keeps 22-player AI at ~0.6 ms per tick.

Determinism: all randomness goes through `SimContext.rng` (seeded). Same seed + inputs ⇒ same
result (unit-tested for the ball). This is the base for replays and future networking.

## 4. Key algorithms
- **Ball model** (`BallPhysics`): semi-implicit Euler; air: gravity + quadratic drag with
  smooth drag crisis + capped Magnus; ground: sliding friction exchange until slip < 0.25 m/s,
  then pure rolling with resistance × 0.6 (thin-shell inertia). Bounce: restitution vs impact
  speed + Coulomb impulse with spin coupling.
- **Inverse solvers** (`KickSolver`): ground pass = bisection on the exact 1-D rolling model;
  lofted = range iteration on the full model; driven/curled shot = 2-D Newton iteration on
  (yaw, pitch) with finite-difference Jacobian against the full model, including Magnus;
  a smooth "landed short" error keeps the gradient alive.
- **Intent → trajectory** (`KickPlanner`): receiver selection (cone + distance), lead passes,
  through-ball run projection, shot target from aim ray / keeper gap, attribute-based error.
- **Prediction** (`SimContext.ball_prediction`): cached 3 s forecast at 30 Hz with world
  collisions, invalidated on every strike; `intercept_for()` gives the earliest reachable point.
- **Keeper**: plane-crossing prediction → set / shuffle / dive decision; hand reach sphere.

## 5. Scenes & data flow
- `scenes/main_menu.tscn` → `main_menu.gd` builds stadium + idle players + UI.
- `scenes/training.tscn` → `TrainingSession` reads `SceneRouter.drill_id`, builds everything.
- Settings: `GameSettings` (ConfigFile `user://settings.cfg` →
  `%APPDATA%\Godot\app_userdata\FOOTBALL 27\settings.cfg`), emits `changed`.
- Input map is created in code (`GameSettings.setup_input_map`) — keyboard + gamepad.

## 6. Match engine (`scripts/match/`)
- `MatchFactory.build` creates 2 × N players from `ClubLibrary`/`TeamData` + `Formation`, with
  `OutfieldAI` / `KeeperAI` controllers and one `TeamBrain` per side.
- `MatchRules` phases: `PLAYING → STOPPED (0.9 s) → SETUP (2 s) → WAIT_RESTART → PLAYING`, plus
  `GOAL`, `HALF_TIME`, `FULL_TIME`. `award(restart, team, spot)` places the ball, chooses the taker
  (keeper for goal kicks, best finisher for penalties), assigns set-piece targets (wall, corner zones)
  and `legalize()` enforces distances (9.15 m, own half at kick-off, outside the box at goal kicks
  and penalties). When the restart is ready, fixed-shape set pieces are snapped into place and a
  `restart_ready(cut)` signal lets the HUD hide it with a cut.
- Offside: snapshot of offside-position players whenever a team-mate plays the ball; penalised when
  one of them plays/deflects it; cleared when an opponent plays it; restarts exempt per the laws.
- Fouls arrive as `SimEvents.foul(offender, victim, severity)` from tackles and slides; rules decide
  advantage, card (severity, DOGSO), free kick or penalty, and sending-off.
- `MatchSession` (scene) wires rules, HUD, camera, audio and human control (`HumanController` with an
  `OutfieldAI` fallback during dead balls unless the human is the taker).
- Key bindings: `GameSettings.ACTIONS` + `bindings` dictionary → `rebuild_input_map()`; pad inputs
  encoded as 0–99 buttons, 100 + axis·2 (+1 positive) for stick halves/triggers.

## 6b. Match AI (`scripts/ai/`)
Two levels, both writing only intents (move / sprint / kick / tackle requests):
- **`TeamBrain`** (one per team) — the tactical layer.
  - Reads `TeamTactics` (mentality, style possession / counter / direct, pressing low / mid / high,
    width). `live(goal_diff, time_left)` adjusts it for the score and clock ("chasing the game",
    "protecting the lead") every 5 s.
  - **Shape:** `Formation` holds a defending shape (`slots`) and an attacking shape (`attack_slots`)
    with roles (GK, CB, LB/RB, LWB/RWB, DM, CM, AM, LM/RM, LW/RW, ST). `shape_blend` moves 0→1 after
    winning the ball (fast for counter-attacking teams) and back at once on losing it.
  - **Defensive line** `line_x`: limited by the tactic's maximum height, dropped against a carrier
    facing goal with time, held for offside traps; moves at ≤ 6.5 m/s. The block (`block_len`) is
    compressed toward it, and the whole block slides toward the ball.
  - **Every 0.1 s:** chaser (first to the ball by intercept time), presser(s) and cover,
    man-marking in the box / on set plays, lane blockers in a high press. Pressing engages in the
    press zone, in the own third or on triggers (back to goal, heavy touch, near the touchline).
  - **Runs** (every 0.5 s, up to `max_runners`): in behind the line, overlaps by wide backs,
    underlaps, counter-attack sprints; offside-timed.
  - **Pitch control:** 21 × 14 grid of "who gets there first" (sprint speed + reaction), sigmoid of the
    time difference; one row refreshed per tick (full map ≈ 0.4 s).
  - **Value model:** `threat(pos)` (expected-threat style: progress² + chance quality from goal angle
    and distance, minus a liability near our own goal) and `loss_cost(pos)` (possession value +
    the opponents' threat from there).
- **`OutfieldAI`** (per player) — individual decisions.
  - Off the ball, a small state machine written to `p.ai_state`: CHASE (intercept point, read
    earlier with higher anticipation), PRESS / CONTAIN (DefenderAI with judgement: no tackles from
    behind), COVER, MARK (goal-side), BLOCK (passing lane), RECOVER, SHAPE, SUPPORT (best of ~12
    candidate spots scored by pitch control, a clear lane from the carrier and progress), RUN.
  - On the ball, **utility AI**: every option gets
    `P(success) × value(after) − (1 − P) × loss_cost × risk_weight`.
    Options: shot (xG from angle, distance, blockers, pressure and finishing, compared with the
    tactic's shot threshold), every visible pass (ground / through / lofted, success from the
    interception-margin model calibrated on simulated outcomes), cross, carries in 7 directions
    (space ahead × dribbling), clearance. A softmax with the profile's temperature picks one.
- **`KeeperAI`**: reaction delay, set / shuffle / dive planning, catch vs parry wide vs punch;
  angle play deepened behind a high line; sweeper range from the line height; 1v1 stand-off or
  smother of a heavy touch; claims crosses he reaches first; collects back-passes and balls
  rolling toward goal; short / long distribution by style and by who is free.
- **`AIProfile`** (difficulty: Beginner, Amateur, Professional, World Class, Legendary) only changes
  decision quality: decision temperature, vision distance / cone, perception error, think interval,
  press coordination, tackle judgement, anticipation, shot selection, discipline, runs, keeper
  reaction and position error. **Player attributes, speed and physics are never changed.**
- **`AIDebugOverlay`** (F3, `--ai-debug=1|2`): states, movement targets, formation spots, defensive
  lines, marking, lane blocks, runs, the carrier's pass options coloured by utility, his top-3 scored
  decisions and (mode 2) the pitch-control map. Controllers only write debug data while it is on.
- **Cost:** ≈ 0.85–1.2 ms per 120 Hz tick for the whole 11v11 simulation headless (measured by
  `tests/ai_sim.gd`).

## 6c. Match statistics, xG and ratings (`scripts/match/match_stats.gd`)
`MatchStats` listens to `SimContext.events` and `MatchRules` signals (connected after the rules, so
play has begun when it counts) and keeps per-player passes / completed, shots / on target, goals,
assists (last completed pass by a team-mate within 20 s), tackles, interceptions, saves, fouls, cards,
minutes, plus a key-moments list (goals, big chances ≥ 0.3 xG missed, big saves, woodwork, penalties,
cards, subs).
- **xG** (approximate, not fitted to real data): `logit = −1.2 + 1.6·θ − 0.11·d`, θ = angle subtended
  by the goal mouth (rad), d = distance to the goal centre (m); ×0.75 if a defender is within 1.5 m of
  the ball, ×0.9 for chips; penalties 0.76. 6 m central ≈ 0.47, spot ≈ 0.20, 20 m ≈ 0.06.
- **Rating** (3.0–10.0): 6.0 + 1.0·goals + 0.7·assists + 0.3·(on target − goals) − 0.05·off target
  + 2·(pass completion − 0.75) (≥ 5 passes) + 0.02 per completed pass (max 0.6) + 0.3·tackles
  + 0.25·interceptions − 0.3·fouls − 0.6·yellow − 2·red − 1·own goals; keepers + 0.45·saves − 0.35·conceded,
  defenders − 0.15·conceded; ±0.3 for win / loss; under 10 minutes = unrated. MOTM = highest rating.
- **Tournament quick results** (`Tournament.quick_sim`): λ = 1.3·exp((R_self − R_other)/14)·(1.1 home | 0.9 away),
  R = starting-XI average overall, goals ~ Poisson(λ) capped at 7, seeded per fixture.

## 6d. UI layer (`scripts/ui/`)
`UITheme` holds the palette, fonts and widget factories; screens are code-built Controls.
Main menu (`main_menu.gd`) hosts full-screen overlays (`PreMatchScreen`, `TournamentScreen`,
`SettingsPanel`, `SquadScreen`) and handles Esc via each overlay's `back()`. `SceneRouter` shows the
loading card, holds `match_db` (the pre-match working copy of the database), `tournament` and
`menu_open` (overlay to reopen on return). `MatchSession` builds teams from `match_db`, applies the
chosen kits (`ClubLibrary.wear`) before clash resolution, and shows `PostMatchScreen`; tournament
fixtures end with CONTINUE (record, simulate the round, save unless bot, back to the table).
Pitfalls: in `_ready` use `set_anchors_and_offsets_preset` (plain `set_anchors_preset` keeps the
current 0×0 rect); `UITheme.reveal` only fades container children and stretched controls.

## 6e. Broadcast presentation (`scripts/camera/`, `scripts/match/`)
- **Cameras** — `CameraRig.frame(mode, focus, player, ball_vel, spread, height, distance, side)` is a
  pure function (unit-tested) for 8 modes: broadcast, dynamic (leans into the attack, widens with ball
  speed), tele (long lens from a gantry, lens chosen to frame ~34 m), wide tactical, player, pitch-side,
  aerial, free (training only: orbit with right stick / right mouse). The focus blends ball, controlled
  player and look-ahead; `spread` (ball–player separation + ball speed) widens the shot.
  `StadiumStyle.gantry()` finds the farthest open-air spot in the broadcast stand with line of sight to
  both touchlines, so far cameras never sit inside seats or roofs.
- **Replays** — `ReplayRecorder` stores 60 Hz frames (flat `PackedFloat32Array`: ball + per player
  position, yaw, velocity, action state, kick kind, visibility, stamina) in a 20 s ring buffer, marks
  goals / saves / woodwork / near misses and cuts clips (6 s before, 1.5 s after; max 16, goals kept).
  `ReplayDirector` pauses the simulation (the session stops ticking), snapshots the live state, applies
  interpolated frames, drives each model's `animate()` (so kicks / dives replay with their clips), directs
  the camera (main, behind the goal, player cam, reverse, tele) and uses `Engine.time_scale` for slow
  motion; afterwards it restores the snapshot exactly. Replays are state recordings, not re-simulation,
  so they are exact and independent of AI randomness.
- **Highlights** — `HighlightsStore` saves the match config + clips to `user://highlights/*.f27h`
  (newest 20; never in bot runs). The Replay Theatre rebuilds the match scene from the config (teams,
  kits, stadium, conditions) and plays the reel. Players appear as the clubs' current squads.
- **Cut-scenes** — `MatchCinematics`: walk-out (players posed directly while the sim is paused, then
  restored to kick-off positions), team sheets, key-player close-ups, goal celebration follow-cam,
  half-time / full-time stadium orbit, player of the match. All skippable; automated runs only with `--cutscenes`.
- **Audio** — `AudioSynth` (pure) synthesises the newer sounds and the menu music; `AudioBank` builds
  them in a `WorkerThreadPool` task (no start-up stall) and mixes the crowd bed, an excited layer driven
  by `set_intensity()` (ball near goal, recent shot), a chant loop on goals, the PA chime and music.
  Footsteps play for players within 24 m of the camera (stride from speed, rate-limited).
- **Commentary** — `Commentary` (pure): line banks per event, placeholder filling, priority-based pacing
  (low-priority lines need 3.5–7 s of silence, goals / cards / results always speak), no repeat until most
  of a bank has been used, no two consecutive lines with the same opening. `MatchVoice` shows captions and,
  in *Captions + voice* mode, speaks through `DisplayServer.tts_speak` with the system's own voices; the
  PA announcer uses a queued second voice. Silent in automated runs (lines are logged).

## 7. Testing infrastructure
- `tests/run_tests.gd` (SceneTree script) + `TestBase`; tests must end with `done()` so runtime
  errors cannot masquerade as passes. `tools/run_tests.ps1` additionally fails on any
  `SCRIPT ERROR` in the log.
- `tests/diag_match.gd`: headless AI-vs-AI match with pass outcomes, possession by zone, stats.
- `tests/ai_sim.gd` + `AISim` (`tests/ai_sim_lib.gd`): seeded AI-vs-AI matches with metrics per
  90 simulated minutes (possession, passes, completion, pass length / direction, shots, xG proxy
  distance, goals, fouls, cards, offsides, defensive line height, team length / width, pressure on
  the carrier, crowding, stuck players, longest stoppage, ms/tick), pass-outcome breakdown and a
  calibration table of predicted vs actual pass success. Options for tactics, formations, difficulty.
- `DebugCapture` autoload: `--scene=menu|training|match --drill --bot --capture --quit-frames
  --log-events --format=11v11|5v5 --half-seconds --force-restart=corner|freekick|penalty|throwin
  --menu-panel=match|bindings|controls|settings` for
  headless soak tests (gameplay event log) and rendered screenshots.
- `tools/run_godot.ps1` enforces timeouts.

## 7b. Characters (`scripts/characters/`, `tools/blender/`)
- **Build (offline, Blender headless):** `tools/blender/build_character.py` creates the MakeHuman base
  human with MPFB, captures each macro key from a *separately generated* human (so deltas never stack),
  adds face/expression targets, attaches eyes/brows/lashes/teeth/tongue/hairs and binds them to the
  body's keys with Surface Deform, adds the `game_engine` rig, then `kit.py` generates kit pieces from
  body regions (smoothed, hems flattened, solidified, UV2 "UVKit" = rest-space coordinates), boots
  from the foot hull, paints face zones (vertex colours) and exports `assets/characters/footballer.glb`.
  `prepare_textures.py` copies/resizes the CC0 textures. Rebuild:
  `blender -b --python tools/blender/build_character.py -- assets/characters/footballer.glb`.
- **Import:** BoneMap + `SkeletonProfileHumanoid` retarget on the character GLB and both animation
  GLBs (`assets/characters/bonemap_*.tres`): unique `%GeneralSkeleton`, finger tracks dropped.
- **Runtime:** `FootballerAvatar` instantiates the GLB, applies a `CharacterLook` (shape weights, hair /
  brow visibility, skin/eye/hair materials) and a kit dictionary (`TeamData.kit()`; name/number are
  rendered into a SubViewport texture). `FootballAnims` builds the football clips once from key poses
  given in character space (+X left, +Y up, +Z forward), mirrors them, and solves hip height per key
  so a foot stays on the ground. `AvatarModel` (subclass of `PlayerModel`, same API) drives it from
  `FootballPlayer` state: locomotion rate from measured clip foot speed, action clips started so their
  `CONTACT` frame meets the simulation's contact time, emotes from `MatchSession` events,
  `LookAtModifier3D` on the head, close-up detail within 6 m of the camera.
- `FootballPlayer.use_avatars` (static) picks the model; sessions set it from the "Player models"
  setting; unit tests leave it off. Note glTF stores V flipped: `kit_cloth.gdshader` un-flips UV2.

## 7c. Stadiums (`scripts/world/`)
- `StadiumStyle` — pure data: one preset per style id (tiers per side as rows / row depth / rise /
  gap / lift, corners, roof kind, facade, seat colours, floodlights, surroundings, mowing pattern).
  Static helpers `layout()`, `seat_height_at()`, `underside_at()`, `clearance_at()` answer geometry
  questions without building anything (used by tests and camera checks).
- `StandMesher` — 2-D profiles (d = outward offset, y = height) swept along paths (straight side,
  corner arc, closed rounded-rectangle ring) into ArrayMeshes with normals, tangents and UVs.
  UV.y carries material class codes (seat row, riser, fascia, soffit, back wall) read by `stand.gdshader`.
- `StadiumBuilder.configure({stadium, time, weather, team colours/names})` then `_ready()` / `build()`:
  environment → pitch → goals/nets → boards → stands (+ instanced seats/spectators/flags) → roofs →
  facade → arch → floodlights → screens → tunnel & benches → `Surroundings` → rain → atmosphere → quality.
  Public: `crowd_event(kind, team)`, `set_scoreboard()`, `screen_message()`, `outer_half()`, `roof_top()`.
- `Atmosphere.params(time, weather)` → one dictionary of light / sky / fog / wetness values applied to
  the Environment, key light and sky shader. Night: the key light stands in for the floodlight rig.
- `StadiumScreens` — SubViewports for the advert atlas (rendered once) and the live scoreboard.
- `StadiumIntro` (`scripts/camera/`) — four timed shots; `pose_at(t)` is pure so tests can check the path.
- LOD: seats only at High+ and within 110 m; Low quality paints the crowd into the stand shader;
  volumetric fog only at High+; rain particle count scales with quality.
- Sessions pass values in (no autoload access from the builder except reading the quality setting).

## 7d. Football database (`scripts/data/`, details in DATABASE.md)
- `FootballDB` loads `data/database/*.json` (or a valid edited copy in `user://database/`) once via
  `FootballDB.shared()`. It owns squad editing (`auto_pick`, `swap`, `transfer`, role repair),
  validation, and conversion to `TeamData` (`team_data(id)`).
- `PlayerRecord`: the persistent player (biography, 28 ratings, appearance reference). It computes
  overall and potential by position group and converts to the runtime `PlayerAttributes`.
- `DBGenerator` builds the fictional base data deterministically; `DBCsv` handles CSV/JSON export
  and merging import. The import enforces provenance and validates everything before anything is applied.
- `ClubLibrary` is now a thin DB-backed list. `MatchFactory.apply_record` puts identity, appearance,
  height, build and set-piece roles on each `FootballPlayer`. `MatchRules._choose_taker` prefers
  designated takers.
- `Substitutions` (scripts/match) swaps the identity of the same player node at stoppages (keeps
  formation slot and controller wiring) and rebuilds the visual model. UI: `SquadScreen`
  (main menu) and `SubsPanel` (pause menu).
- Core classes still never touch autoloads: the database is passed in or read through `FootballDB`.

## 7e. Game modes and saves (`scripts/data/`, `scripts/match/`, `scripts/ui/`)
- **SaveStore** (`save_store.gd`): slots `<kind>_auto` and `<kind>_1..3` under `user://saves/`. File = JSON
  envelope `{magic: "F27SAVE", format, kind, label, …, checksum, payload}`; the checksum is SHA-256 of
  the payload JSON. Writes go to `.tmp` then replace the file, keeping the previous one as
  `.bak`; a file whose checksum fails is replaced by its backup if that one is valid. `VERSIONS` +
  `migrate()` upgrade old payloads (tournament v1 → v2).
- **PenaltyShootout** (pure model: order, ABAB kicks, early finish, sudden death, winner) driven in the
  engine by **ShootoutDirector** (`MatchRules` shoot-out mode: clock off, penalty restarts at one end,
  goals counted apart from the score). **ManualKeeperController** reads the stick in camera space,
  dives on press (before the kick = guess); a diving body blocks along hips → hands. **StandController**
  holds a spot (walls, waiting players).
- **Tournament** v2: formats `league` (single or home-and-away), `groups`, `knockout`; groups then a seeded bracket;
  ties broken by points, goal difference, goals scored, head-to-head points, then name (alphabetical).
- **Career** (`career.gd`): owns a private copy of the database. Value = 250k × e^(0.15 (OVR − 60)) × age
  factor; wage = 0.18 % of value per week (≥ 1,500); asking price = value × (1.15 + 0.45 starter /
  0.2 bench) × (1 + 0.08 × years left). Development: weekly chance 0.06 + 0.12 × minutes/90 +
  0.05 × (rating − 6.5) for ≤ 24s below potential; season step by age band. Injuries from a weighted
  table with recovery in days. Board confidence moves with results and objectives; below 15 = sacked.
- **CustomClub** builds stadium + team + kits + 23 players (`DBGenerator._make_player`, source
  `f27-custom`) in the user database; ids start with `u_`.
- Bot hooks: `--menu-panel=career|shootout|custom`, `--career-demo=N`, `--play-next=N` (press PLAY MATCH),
  flow tests press CONTINUE after competition matches. Bot runs never save.

## 8. Directory map
```
project.godot  icon.svg  *.md
scenes/            main_menu.tscn, training.tscn, match.tscn, player_inspect.tscn
scripts/core       field_dims.gd
scripts/ball       ball.gd, ball_state.gd, ball_physics.gd, ball_world.gd
scripts/player     football_player.gd, player_model.gd, player_attributes.gd
scripts/characters character_look.gd, footballer_avatar.gd, football_anims.gd, avatar_model.gd
assets/characters  footballer.glb, bonemap_*.tres, textures/   (CC0-derived, see ASSET_MANIFEST)
assets/animations  ual1.glb, ual2.glb                            (Quaternius CC0)
scripts/gameplay   sim_context.gd, sim_events.gd, possession_system.gd,
                   kick_request.gd, kick_planner.gd, kick_solver.gd
scripts/ai         player_controller.gd, human_controller.gd, support_ai.gd,
                   defender_ai.gd, keeper_ai.gd, attacker_bot.gd, team_brain.gd, outfield_ai.gd,
                   team_tactics.gd, ai_profile.gd, ai_debug_overlay.gd
scripts/match      match_rules.gd, match_factory.gd, match_session.gd
scripts/team       formation.gd, team_data.gd, club_library.gd
scripts/data       football_db.gd, player_record.gd, db_generator.gd, db_csv.gd
data/database      meta, nations, competitions, stadiums, teams, players, kits, appearances (.json)
tools              db_tool.gd / db_tool.ps1 (database CLI)
scripts/world      stadium_builder.gd, stadium_style.gd, stand_mesher.gd, atmosphere.gd,
                   stadium_screens.gd, surroundings.gd
scripts/camera     camera_rig.gd, stadium_intro.gd
scripts/ui         ui_theme.gd, hud.gd, minimap.gd, main_menu.gd, pause_menu.gd, settings_panel.gd,
                   match_setup_panel.gd, key_bindings_panel.gd, player_inspect.gd
scripts/training   training_session.gd
scripts/autoload   game_settings.gd, scene_router.gd, audio_bank.gd, debug_capture.gd
shaders/           pitch, ball, net, led_board, character_skin, character_hair, kit_cloth,
                   stand, crowd_card, roof, roof_glass, facade, sky, screen, flag, glare, rain,
                   building, ground, tunnel_corridor
tests/             run_tests.gd, test_base.gd, test_*.gd   (output/ is git-ignored)
tools/             godot.ps1, run_godot.ps1, run_tests.ps1, smoke_all.ps1, pose_sheet.ps1,
                   stadium_shots.ps1, contact_sheet.py
tools/blender      build_character.py, kit.py, prepare_textures.py, check_keys.py, inspect_glb.py
```
