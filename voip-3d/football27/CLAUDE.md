# CLAUDE.md — FOOTBALL 27 persistent development instructions

Original 3D football simulation, native Windows, **Godot 4.7.2 stable + GDScript**
(Forward+ renderer). Offline single player. No paid assets/APIs.

## Golden rules
1. **Never claim something works without running it.** Use the commands below.
   Report test output honestly in `TESTING_REPORT.md`.
2. **No fake features.** Every menu button must lead to real, working behaviour.
   Unimplemented things are shown as plain text ("in development"), never as buttons.
3. **Original identity only.** No names, logos, kits, faces, stadiums, audio or UI
   copied from EA FC, eFootball, Dream League Soccer or any real club/brand.
   Teams/players are generated fictional data in `data/database/` (`DBGenerator`); all ratings
   are labelled internal. Real-world data only via the importer from a licensed source recorded
   in `sources.csv` (licence, season, retrieval date) — never ratings from another publisher's game.
4. **Assets:** procedural or freely licensed (CC0 / CC-BY / MIT). Record every external
   asset in `ASSET_MANIFEST.md` *before* committing it.
5. **Git checkpoint** before substantial changes; commit after each verified step.
   End commit messages with the `Co-Authored-By` line requested by the session.
6. Keep `DEVELOPMENT_PROGRESS.md` and `TESTING_REPORT.md` current at the end of every work session.

## Toolchain
- Godot console exe: `%LOCALAPPDATA%\Programs\Godot\Godot_v4.7.2-stable_win64_console.exe`
  (override with `$env:GODOT`). Resolved by `tools/godot.ps1`.
- **Always run Godot through `tools/run_godot.ps1`** (hard timeout; a GDScript error in a
  `-s` script otherwise hangs forever because `quit()` is never reached).
- **Automated runs are silent and off-screen** (the user works / watches films while tests run):
  `run_godot.ps1` adds `--audio-driver Dummy`, the user arg `--background` and a temporary
  `override.cfg` (8×8 borderless unfocusable window that the game then moves off-screen). Set
  `$env:F27_FOREGROUND=1` only when a visible window is really needed. Never speak via TTS in automated runs.

## Commands (PowerShell, from the project root)
```powershell
.\tools\run_tests.ps1                                   # unit tests (fails on any SCRIPT ERROR)
.\tools\run_godot.ps1 -Timeout 200 -- --headless --import    # (re)import / refresh class cache
.\tools\run_godot.ps1 -Timeout 250 -- --headless --fixed-fps 120 -- --scene=training --drill=free --bot --quit-frames=9000   # soak test
.\tools\run_godot.ps1 -Timeout 90 -- -- --scene=training --drill=shooting --bot --capture=tests/output/shot.png --capture-frames=330   # screenshot
.\tools\smoke_all.ps1                                   # all drills soak + screenshots
```
User args after the second `--`: `--scene=menu|training|match --drill=free|shooting|1v1 --bot
--capture=PATH --capture-frames=N --quit-frames=N --log-events --format=11v11|5v5 --half-seconds=N
--force-restart=corner|freekick|penalty|throwin --menu-panel=match|bindings|controls|settings
--stadium=english|spanish|german|traditional|international|training --time=day|sunset|night
--weather=clear|cloudy|rain|fog --cam=MODE (see below) --cam-pos=x,y,z --cam-look=x,y,z
--cam-fov=DEG --no-hud --intro`
(see `scripts/autoload/debug_capture.gd`).
Inspect args: `--scene=inspect --inspect-club=N --inspect-player=N --inspect-kit=home|away|keeper
--inspect-view=body|face|back|boots|hand --inspect-yaw=DEG --inspect-anim=CLIP --inspect-time=S --inspect-hair=STYLE`.
Stadium captures: `.\tools\stadium_shots.ps1 -Stadium german -Time night -Weather rain -Shots "broadcast,wide,pitch,aerial,outside"`
(tile with `python tools/contact_sheet.py OUT COLS WIDTH imgs...`). The intro is skipped in automated runs unless `--intro`.
Clip contact sheet: `.\tools\pose_sheet.ps1 -Anim fb_kick -Times 0,0.24,0.4 -Yaw 90`.
Character rebuild (Blender 5.3 + MPFB, ~40 s), then `--import`:
`& "C:\Program Files\Blender Foundation\Blender 5.3\blender.exe" -b --python tools/blender/build_character.py -- assets/characters/footballer.glb`
(textures: `python tools/blender/prepare_textures.py assets/characters/textures`). Shape-key sanity: `tools/blender/check_keys.py`.
AI match diagnostic: `.\tools\run_godot.ps1 -Timeout 400 -- --headless -s res://football27/tests/diag_match.gd -- --seconds=180 --seed=11`.
Football database (see DATABASE.md): `.\tools\db_tool.ps1 validate|export --out=DIR [--format=csv|json]|import --in=DIR [--target=user|base]|revert|generate`.
UI captures: `--menu-panel=kickoff|tournament|training|team|settings|squads|controls|bindings`,
`--prematch-step=1..4`, `--postmatch-tab=0..3` (with a short bot match, e.g. `--half-seconds=8`),
`--tournament-demo=ROUNDS` (bot only, never saved), `--window=WxH` for other resolutions (Godot's
`--resolution` is overridden by the project window size). Compile check of every script:
`.\tools\run_godot.ps1 -Timeout 120 -- --headless -s res://football27/tests/compile_all.gd`.
In `_ready` of a full-screen Control use `set_anchors_and_offsets_preset`, not `set_anchors_preset`.
Tests, ai_sim and diag_match set `FootballDB.use_user_override = false` (shipped data only). Match capture of the
substitutions panel: `--open-subs=SECONDS`. Menu capture of the squad screen: `--menu-panel=squads`.
AI metrics (seeded, per 90 sim minutes): `.\tools\run_godot.ps1 -Timeout 1300 -- --headless -s res://football27/tests/ai_sim.gd -- --seeds=1+2+3 --seconds=600`
(options `--home-tactics=NAME --away-tactics=NAME --home-formation=ID --difficulty=0..4 --home-difficulty --away-difficulty --format=5v5 --verbose --trace=T0:T1`;
seeds joined with `+` because PowerShell splits commas). Match args: `--difficulty=N|Name --home-tactics --away-tactics
--home-formation --away-formation --ai-debug=1|2` (F3 cycles the AI overlay in game).
`--fixed-fps 120` makes headless runs deterministic-rate and faster than real time.
Broadcast args: `--cam=broadcast|dynamic|tele|wide|player|pitch|aerial|free`, `--cutscenes` (cut-scenes in
bot runs), `--test-goal=S` (forced goal), `--watch-highlights` (reel at full-time), `--capture-dir=DIR`
(event screenshots via `DebugCapture.snap`), `--flow-test` (bot: steps the pre-match screens / theatre).
End-to-end flow: `.\tools\run_godot.ps1 -Timeout 600 -- --fixed-fps 60 -- --menu-panel=kickoff --bot --flow-test --intro --cutscenes --half-seconds=20 --test-goal=4 --watch-highlights --capture-dir=tests/output/flow --quit-frames=10500`.
Replays restore state through `ReplayRecorder.capture/apply`; anything new a model's `animate()` reads must be recorded there.
Game modes: drills `--drill=passing|dribbling|freekick|penalty`; `--menu-panel=career|shootout|custom`;
`--career-demo=MATCHDAYS [--career-club=ID --career-tab=N]`; `--tournament-demo=ROUNDS --tournament-format=league|groups|knockout`;
`--play-next=N` (bot presses PLAY MATCH in Tournament / Career; flow tests press CONTINUE afterwards); `--shootout-first=0|1`.
One test suite: `-s res://football27/tests/run_tests.gd -- --suite=test_modes`. Saves: `SaveStore` (tests set `SaveStore.root`).
Benchmark: `.\tools\benchmark.ps1 -Presets "0,1,2,3" -Seconds 60` (args `--benchmark=S --bench-warmup=S --bench-out=PATH`;
always with `--quiet` — console logging through the pipe stalls frames). In-memory overrides (never saved):
`--quality=0..3 --render-scale=0..3 --vsync=0|1 --player-models=0|1`; `--seed=N` (match RNG); `--profile` (SimContext
per-stage ms); `--inspect-beard=0..5`; `diag_match.gd --stamina`. Windows build: `.\tools\build_windows.ps1 [-Zip]`
(pck + Godot runtime in `build/FOOTBALL27`, off-screen smoke test). `docs/` has a `.gdignore` (screenshots are not imported).
`save_settings()` is a no-op in bot / benchmark / `--background` runs — keep it that way.

## Architecture (details in TECHNICAL_ARCHITECTURE.md)
- `scripts/ball/` pure physics (`BallPhysics`, `BallState`, `BallWorld`) — **no scene or autoload
  references** so unit tests and solvers can use it. Keep it that way.
- `scripts/gameplay/` `SimContext` owns the deterministic tick order; `PossessionSystem`,
  `KickPlanner` (intent → trajectory + error), `KickSolver` (inverse trajectory solvers).
- `scripts/player/` `FootballPlayer` (locomotion + action state machine), `PlayerModel` (visual only).
- `scripts/ai/` controllers implement `PlayerController.update(p, ctx, dt)` and only write intents.
- `scripts/match/` `MatchRules` (laws + restart state machine, gates possession), `MatchFactory`,
  `MatchSession`. `scripts/ai/team_brain.gd` decides team roles; `OutfieldAI` acts on them.
- Presentation (`training/`, `ui/`, `world/`, `camera/`) listens to `SimContext.events` / rules signals.
- Rule tests: build with `MatchFactory`, set `controller = null` for determinism, `rules._begin_play()` to force play.
- AI: `TeamBrain` decides team roles/shape/line, `OutfieldAI` scores actions (utility), `AIProfile` =
  difficulty (decision quality only — never touch attributes or speed), `TeamTactics` = plan.
  Debug fields (`ai_note`, `debug_pass_options`) are only written while `AIDebugOverlay.enabled`.
- Core classes must not reference autoloads (`GameSettings`, `AudioBank`, …); pass values in.

## Conventions
- Units: metres, seconds, kg. +X toward the right goal (team 0 attacks +X), +Z toward the
  broadcast camera, +Y up. Player model faces local +Z (its right side is local −X).
- Simulation runs in `_physics_process` at 120 Hz; ball uses 3 sub-steps. Visual-only nodes that
  move in `_process` must set `physics_interpolation_mode = OFF`.
- Typed GDScript, tabs, `class_name` for reusable types. Avoid inner classes named like native
  classes (e.g. `Panel` broke compilation — use `NetPanel`).
- GDScript lambdas capture locals **by value** — use an Array/Dictionary to mutate from a lambda.
- New gameplay feature ⇒ add/extend a unit test in `tests/` (each test ends with `done()`).
- Bot/automated runs must never write the player's records or settings that matter.

## Characters
- `FootballerAvatar` + `CharacterLook` + `FootballAnims` + `AvatarModel` (subclass of `PlayerModel`).
  `FootballPlayer.use_avatars` is off in unit tests (no GLB load); sessions set it from settings.
- Football clip poses are Euler degrees in character space (+X left, +Y up, +Z forward), right foot;
  `_m` clips are mirrored. Contact moments live in `FootballAnims.CONTACT`.
- Read posed bones with `FootballAnims.pose_global()` — `get_bone_global_pose()` can be stale right
  after an AnimationPlayer seek.
- glTF flips V: UV2 "UVKit" height is `1 - UV2.y`.
- Deleting `.godot/imported/<file>-*` forces a reimport when only a bone map `.tres` changed.

## Stadiums
- `StadiumStyle` (data + geometry queries) → `StandMesher` (profile sweeps) → `StadiumBuilder`.
  New style = new preset in `StadiumStyle.preset()`; `test_stadium` checks headroom, cameras, intro path.
- Stadium side indices: 0 main stand (−Z, tunnel/benches), 1 broadcast side (+Z), 2 +X end, 3 −X end.
- Nodes built outside the scene tree (tests) have no `global_transform`: tests call `StadiumBuilder.build()`
  explicitly and compose transforms by hand.
- Godot front faces wind clockwise; `StandMesher._tri` fixes winding from a wanted normal.

## Known pitfalls
- Anchored `Control.position` is absolute; use `HUD.place()` (anchor-relative offsets).
- PowerShell consumes the first `--`; the second `--` starts Godot user args.
- Exit-time "ObjectDB instances leaked" warnings in tests come from the `SimContext` ↔ player
  reference cycle in test teardown (tracked in TESTING_REPORT.md).
