# FOOTBALL 27 — Development Plan

Each phase ends with: unit tests green, headless soak of every mode, screenshots reviewed,
docs updated, git checkpoint.

## Phase 0 — Environment ✅ (2026-12-10)
Hardware/software inspection, Godot 4.7.2 installed to `%LOCALAPPDATA%\Programs\Godot`,
repository, tooling scripts, documentation set.

## Phase 1 — Core simulation + training ground ✅ (2026-12-10)
Ball physics, inverse kick solvers, possession/dribbling/first touch, player locomotion and
actions, goalkeeper/support/defender AI, procedural stadium, broadcast/pro cameras, HUD,
menus, settings, pause, procedural audio, three drills, 28 unit tests, soak + capture tooling.

## Phase 2 — Core match engine ✅ (2026-12-10)
Built incrementally: one player + ball (techniques: header, slide, chip, cross, volley, aerial
control) → 5-a-side → 11v11. `MatchRules` (clock, halves, every restart, offside, fouls,
advantage, cards, penalties, DOGSO), `TeamBrain` + `OutfieldAI`, `MatchSession`, exhibition
setup screen, configurable keyboard + gamepad bindings, 45 unit tests. Not yet human-playtested.

## Phase 3 — Realistic characters & animation ✅ (2026-12-10)
Blender 5.3 + MPFB (MakeHuman, CC0) headless pipeline → one shape-keyed, rigged GLB; `CharacterLook`
generates hundreds of distinct original players; generated kits with names/numbers; skin/hair/kit
shaders; Quaternius CC0 locomotion retargeted to Godot's humanoid profile + 21 authored football
clips with mirrors, contact-synced to the simulation; ball-tracking head; distance-based detail;
Squad Viewer. Remaining for later: foot IK, strafe/back-pedal and turn clips, in-play facial
expressions, higher-resolution textures, smaller GLB (sparse shape keys).

## Phase 4 — Stadiums & atmosphere ✅ (2026-12-10)
Procedural modular stadiums (6 styles), instanced crowd with reactions, roofs, facades, floodlights,
tunnel / dugouts, LED adverts, big screens, surroundings, pitch shader upgrade, day / sunset / night,
clear / cloudy / rain / fog, pre-match intro, pitch-level and aerial cameras.
Remaining for later: rain affecting ball physics, crowd audio tied to reactions, low-quality capture checks.

## Phase 4b — Football AI ✅ (2026-12-11)
Team tactics (5 formations with attacking / defending shapes, mentality, possession / counter /
direct, low / mid / high press, defensive line, score and clock adjustments), utility-based
individual decisions with pitch control and an expected-threat value model, off-ball runs,
marking, lane blocking, keeper sweeping / crosses / 1v1 / distribution, 5 difficulty levels that
change decisions only, F3 debug overlay, seeded AI-vs-AI metrics harness and tests.
Remaining: playtest-driven tuning, longer-run statistics (variance is still high per 10-minute sample).

## Phase 4c — Football database & squads ✅ (2026-12-11)
JSON database (players, teams, competitions, stadiums, kits, appearances), 322 fictional players in
18 teams, internal labelled ratings, attributes wired into gameplay, squad screen (XI, bench,
formation, tactics, captain, takers, transfers), substitutions in matches, CSV/JSON import and
export with provenance checks (`DATABASE.md`).

## Phase 4d — UI / UX redesign ✅ (2026-12-11)
Design system, new main menu, loading screen, 4-step pre-match flow, tournament (league) mode,
broadcast HUD, match reports with xG / ratings / MOTM / key moments, 7-tab settings incl. gamepad and
accessibility; checked at 4 window sizes.

## Phase 4e — Broadcast presentation & audio ✅ (2026-12-11)
Eight camera modes with height / distance settings and stadium-aware gantries; pre-match walk-out,
line-ups and key-player close-ups; goal celebration cam, half-time / full-time shots, player of the
match; state-recording replays (instant goal replays from three angles with slow motion, highlights
reel, saved highlights + Replay Theatre); procedural crowd layers, reactions, footsteps, PA, menu
music; event-driven commentary (captions + optional system TTS). Automated runs are silent and off-screen.

## QA audit ✅ (2026-12-11)
Independent audit with 14 scored categories, reproducible 11v11 benchmark, Windows build script and player
guide — see AUDIT_REPORT.md and PLAYING.md. Fixed: keeper dive timing, long-term fatigue, back-pass rule,
extra time, cup byes, settings overwritten by automated runs, beard shader, night shadows, sunset grade,
controls panel, SSAO cost.

## Roadmap after the audit (priority order)
1. **Human playtest** (keyboard + gamepad): responsiveness, kick wind-up, difficulty, keeper, drills,
   audio and commentary. Every "feel" score in the audit is capped until this happens.
2. **AI football quality:** pass completion toward ~80 %, more crosses that land, ~2.5 goals per 90.
3. **Laws:** handball, keeper 6-second rule, double touch, in-match injuries.
4. **Characters:** higher-resolution faces, card/strand hair, facial expressions, foot IK, strafe and
   back-pedal clips; look for CC0 / CC-BY football motion capture.
5. **Performance:** cache ball prediction (≈5 ms CPU every 0.2 s), seat/crowd LOD, profile on a
   discrete GPU; aim for a locked 60 fps on High at 1080p on integrated graphics with render scale.
6. **Audio:** recorded CC0 crowd and ball sounds; a licensed or volunteer voice for commentary.
7. **Release:** GitHub Release with the zipped build, crash log file, version number in the menu.

## Phase 5 — Feel, balance & rules depth
1. Human playtesting with keyboard + gamepad; tune AI pass frequency, shot volume, keeper save rate
   (target ~65–70 % of on-target shots), 1v1 balance.
2. Missing laws: handball, keeper 6-second rule, double touch, injuries (back-pass done in the audit).
3. Shielding, skill moves; ball trail/impact particles, net deformation.
4. Fix test-teardown reference cycle (`SimContext.dispose()`).

## Phase 6 — Presentation
Done in 4e: replays (state recording rather than re-simulation), crowd audio reacting to danger,
commentary. Remaining: weather affecting the ball (friction / bounce), photo mode, recorded voice
commentary if a licensed source is found.

## Phase 7 — Modes & persistence ✅ (2026-12-11)
Kick Off with rematch, seven training drills, penalty shoot-outs (standalone and in knock-outs),
tournaments in four formats with trophy ceremony, multi-season career, custom club creator, and a
versioned, checksummed save system with backups. Extra time added in the audit. Remaining: cups inside a
career, an AI-to-AI transfer market, a shoot-out stats tab.

## Phase 8 — Release engineering 🟡
Done in the audit: Windows export preset, `tools/build_windows.ps1` (pck + Godot runtime, smoke test, zip),
`tools/benchmark.ps1`, Godot MIT notice in the build. Remaining: installer, crash logging, signed build
(export templates would allow a single embedded exe and a custom icon).

## Risks
| Risk | Mitigation |
|---|---|
| GDScript performance with 22 players | Shared prediction cache, staggered AI thinking (e.g. 10 Hz decisions), move hot loops to C# if profiling demands |
| Character art quality without paid assets | CC0 rigged bodies + procedural customisation; stylised-realistic look over uncanny realism |
| Gameplay feel needs human playtesting | Telemetry log (`--log-events`), quick tuning constants, test scenarios for each mechanic |
