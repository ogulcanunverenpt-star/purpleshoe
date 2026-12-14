# FOOTBALL 27 — Development Progress

Updated 2026-12-11 · Version 0.1.0 · QA audit done (AUDIT_REPORT.md: scores, benchmark, fixes); Windows
build script and player guide (PLAYING.md) added — not yet human-playtested

## QA audit fixes (2026-12-11)
- ✅ Keeper dive time limited by distance and diving skill (no more near-100 % saves).
- ✅ Long-term fatigue: stamina ceiling falls with minutes played; tired players hand over pressing,
  let fresher team-mates chase and save sprints; substitutes come on fresher.
- ✅ Back-pass rule (Law 12); AI keeper plays back-passes with his feet.
- ✅ Extra time (2 × 15 min, change of ends) in knock-out ties, then penalties; "after extra time" in reports.
- ✅ Cup bye no longer shown as elimination.
- ✅ Automated / benchmark runs never save settings.
- ✅ Visuals: beard shader, partial night shadows, softer sunset, controls panel fades after 12 s.
- ✅ Performance: High uses half-res SSAO and MSAA 2× + FXAA (back-to-back 54 → 74 fps at 1080p).
- ✅ `tools/benchmark.ps1` (reproducible 11v11 benchmark), `tools/build_windows.ps1` (runnable build),
  `--seed`, `--quiet`, `--profile`, `--quality`, `--render-scale`, `--vsync`, `--player-models` overrides.

Legend: ✅ complete & verified by automated tests/soaks/screenshots · 🟡 partial · ⬜ not started

## Platform & tooling
- ✅ Godot 4.7.2 stable, native Windows; Git + GitHub (`origin/main`)
- ✅ Blender 5.3 + MPFB character pipeline (`tools/blender/`), headless and repeatable
- ✅ Headless unit-test runner (48 tests), drill soaks + screenshots, match diagnostic (`tests/diag_match.gd`)
- ⬜ Windows export preset / packaged build (needs export templates download)

## Ball physics
- ✅ FIFA size-5 ball (0.11 m radius, 0.43 kg), gravity, quadratic drag with drag crisis, Magnus lift, spin decay
- ✅ Grass bounce with restitution + friction, skid → roll transition, rolling resistance (matches 1-D model ±2 %)
- ✅ Posts, crossbar, nets, side netting, advertising boards; player body deflections (recorded as touches)
- ✅ Spin / curl / topspin / backspin; lofted, driven, chipped and curled trajectories via inverse solvers
- ✅ Tunnelling-safe: 360 Hz sub-steps (≤ 0.13 m per step at 45 m/s, below the 0.34 m ball+post diameter) — tested
- ✅ Foot–ball relationship: planted-foot strike positioning, wind-up → contact frame, touch-based dribbling (ball leaves the foot)

## Player controls (keyboard + gamepad, fully rebindable)
- ✅ Walk (Ctrl / LS click), jog, sprint; acceleration, deceleration, turning momentum; stamina affects speed, acceleration and kick accuracy
- ✅ Dribbling with touch length by speed; first touch on the ground and chest/thigh control of dropping balls
- ✅ Short pass, lofted pass, through ball, cross (lob from wide in the final third)
- ✅ Shot, finesse shot, chip shot; power by hold time
- ✅ Headers (jump timing, heading attribute) and volleys via the aerial kick buffer
- ✅ Standing tackle, slide tackle (wins the ball or fouls by geometry), player switching (manual + auto on receive)
- ✅ Key-binding screen (keyboard + pad buttons/sticks/triggers, conflict swap, reset, saved)

## Match system
- ✅ 11 v 11 (4-3-3 / 4-4-2) and 5-a-side (2-1-1); 6 fictional generated clubs
- ✅ Kick-off with legal positions, goals, own goals, score, scoreboard
- ✅ Match clock (configurable 4–90 real minutes), stoppage time, half-time (teams change ends), full-time, stats screens
- ✅ Throw-ins, corners, goal kicks, direct/indirect free kicks with wall at 9.15 m, penalties
- ✅ Fouls (careless / reckless / excessive) from tackles and slides, advantage, yellow & red cards, second yellow, DOGSO red, sent-off players leave
- ✅ Offside (snapshot at the pass, called on involvement, exempt from throw-ins / goal kicks / corners)
- ✅ Correct restart spots and legal positioning (set-piece shapes snapped with a brief broadcast cut)
- ⬜ Handball, back-pass rule, keeper 6-second rule, double touch, substitutions, injuries, extra time / shoot-outs

## AI (Phase 4b — rewritten 2026-12-11)
- ✅ Formations 4-3-3, 4-4-2, 4-2-3-1, 3-5-2, 5-3-2, each with a defending and an attacking shape and player roles; the team blends between them on winning / losing the ball
- ✅ Tactics: mentality (defensive / balanced / attacking), style (balanced / possession / counter-attack / direct), pressing (low block / mid block / high press), 7 presets chosen in Exhibition setup for each team
- ✅ Defensive line management (height per tactic, drops against a carrier with time, offside-trap hold, max speed) and a compact block that slides with the ball
- ✅ Score / clock adjustments: chasing the game late (higher press, more direct), protecting a lead (deeper, more patient); shown in the debug overlay
- ✅ Pressing: presser + cover, triggers (back to goal, heavy touch, touchline), extra presser and passing-lane blockers in a high press; zonal shape plus goal-side man-marking near goal
- ✅ Utility-based decisions on the ball: shot (xG model) vs every visible pass (ground, through, lofted) vs cross vs carry in 7 directions vs clearance, each = success chance × value − failure × cost of losing it there; pitch-control map (who reaches each area first)
- ✅ Off-ball: support spots in open space with a clear lane, runs in behind (offside-timed), overlaps, underlaps, counter-attack sprints, intercepting by reading the ball path, no tackles from behind on good judgement
- ✅ Goalkeeper: positioning on the angle (deeper behind a high line), reaction times by difficulty, dives / catches / parries wide / punches, 1v1 stand-off or smother, claiming crosses, sweeping through balls, collecting back-passes, short vs long distribution by style
- ✅ Difficulty: Beginner, Amateur, Professional, World Class, Legendary — change decision quality only (vision, perception, decision noise, think speed, anticipation, judgement, shot selection, discipline, keeper reactions); attributes and speeds are never boosted
- ✅ Developer overlay (F3 / `--ai-debug=1|2`): states, targets, formation spots, defensive lines, marking, lane blocks, runs, pass options by value, top decision scores, pitch-control map
- ✅ Seeded AI-vs-AI metrics harness (`tests/ai_sim.gd`) + 7 AI unit tests
- 🟡 Balance: shots, goals, possession and fouls in realistic ranges on average; pass completion ~60–70 % (real ≈ 80 %); lofted passes and crosses rarely succeed; numbers vary a lot between 10-minute samples
- ⬜ Not yet: tactical substitutions, player instructions, set-piece routines beyond the existing takers

## Presentation & UI (Phase 6 UI redesign — 2026-12-11)
- ✅ Design system (`UITheme`): charcoal surfaces, electric-lime + emerald accents, condensed display
  type (Bahnschrift condensed) with Segoe UI body text, skewed primary buttons, carousel selectors
  (`UISelector`), vector crests (`TeamCrest`), kit swatches (`KitSwatch`), live 3D player renders
  (`PlayerRender`), comparison bars, hint bar, fade / slide reveals (off with *Reduce motion*)
- ✅ Main menu over the live stadium: KICK OFF, TOURNAMENT, CAREER MODE (plain text "In development",
  not a button), TRAINING (3 drills + personal bests), TEAM MANAGEMENT (Squads & Database, 3D Squad
  Viewer), SETTINGS, EXIT GAME; feature card per item; Esc / back navigation
- ✅ Loading screen: match-up crests, title, rotating tips, progress bar (threaded scene load)
- ✅ Pre-match flow: 1 Teams (team, home / away kit with clash preview, line ratings, play home /
  away / watch) → 2 Conditions (format, length, difficulty, stadium incl. home ground, time, weather,
  intro) → 3 Line-up (formation, tactics, pitch with click-to-swap XI / bench, auto-pick; edits apply
  to that match only) → 4 Preview (3D star players in kit, crests, line comparison, KICK OFF)
- ✅ Tournament mode: any database competition as a league (single or home-and-away), table,
  rounds, results, user fixtures played in the match engine (or simulated), others decided by a
  documented rating-based model; champion screen; saved to `user://tournament.json` (never by bot runs).
  Knock-out formats / shoot-outs: ⬜ (labelled in development)
- ✅ HUD: broadcast scoreboard (clock, added-time board, team chips, phase strip), referee / event feed
  (fouls, cards, offside, advantage, corners, throw-ins, woodwork), substitution card (▲ on / ▼ off),
  player card (number, name, stamina bar), segmented kick-power meter labelled with the kick type,
  radar with colour-blind markers, big GOAL / PENALTY announcements, controller rumble
- ✅ Half-time / full-time report: score with scorers, SUMMARY (man of the match), STATS (possession,
  shots, on target, xG, passes, pass accuracy, tackles, fouls, cards, corners, offsides), PLAYER RATINGS
  (both squads, minutes, goals / assists / cards, MOTM), KEY MOMENTS timeline; HIGHLIGHTS reel (Phase 4e)
- ✅ Expected goals (approximate logistic model, documented in TECHNICAL_ARCHITECTURE §6c) and player
  ratings (documented formula) from `MatchStats`
- ✅ Settings, 7 tabs: display & graphics (display mode, window size, V-Sync, frame cap, quality,
  FSR render scale, player models), audio (master / effects / crowd / menu), camera, gameplay, controls
  (remapping), gamepad (button glyph style, stick dead zone, vibration), accessibility (text size,
  colour-blind markers, reduce motion, camera shake)
- ✅ Pause menu restyled (score / clock context line, substitutions, settings, controls)

## Broadcast presentation & audio (Phase 4e — 2026-12-11)
- ✅ Cameras: Broadcast, Dynamic, Tele, Wide tactical, Player, Pitch-side, Aerial (C / Back cycles) and a
  Free orbit camera in training; ball- and player-aware framing; camera height and distance sliders
- ✅ Pre-match: stadium fly-over → teams walk out of the tunnel → line-up with team sheets → key-player
  close-ups (PA welcome announcement); skippable; Settings → Camera → Match cut-scenes
- ✅ Goal celebration follow-cam, half-time / full-time stadium shots with the score, player-of-the-match close-up
- ✅ Replays: instant goal replays (main camera real time → behind the goal ×0.35 → player cam ×0.5),
  any button skips; HIGHLIGHTS button on the half-time / full-time report (goals, saves, woodwork, near
  misses); highlights saved at full-time and watchable in the new REPLAY THEATRE (main menu)
- ✅ Audio: crowd bed + excited layer following danger, chants on goals, "ooh" on near misses / saves /
  woodwork, applause at kick-off / breaks, tackle thuds, footsteps near the camera, PA chime, original menu
  music with a Music volume slider; crowd sounds follow the Crowd slider
- ✅ Commentary: original, event-driven (kick-off, goals incl. equalisers / turnarounds / own goals, shots,
  saves, misses, woodwork, fouls, cards, penalties, offside, corners, substitutions, tackles, long passes,
  possession spells, late game, added time, replays, half-time, results); captions or captions + system
  text-to-speech; anti-repetition. Stadium announcer: welcome, goals, substitutions, added time.
- ⬜ Recorded commentary voices (none licensed); replay angle choice by the user; editing / exporting clips as video

## Stadiums & atmosphere (Phase 4)
- ✅ Procedural, modular stadium system: `StadiumStyle` parameter sets → `StandMesher` profile sweeps (tiers with treads/risers, fascias, soffits, back walls, overhanging upper tiers, curved corners, continuous bowls) → `StadiumBuilder`
- ✅ Six styles, selectable in Exhibition Match setup: large English (3/2/1/2 tiers, filled corners, cantilever roofs, brick), modern Spanish (3-tier bowl, ring roof, fin facade), German (safe-standing terrace wall, cushion facade lit at night), traditional European (open corners, gable roofs, end terraces, corner pylons), international tournament (72k bowl, arch, glass facade), small training ground (one stand, poles, railings, practice pitches)
- ✅ Instanced seats (up to 78k) and spectator cards (up to 72k) with varied clothing, home/away/neutral zones, ultras with flags; crowd reacts to goals (per team), chances, saves, fouls, kick-off and half/full-time applause; occasional Mexican wave
- ✅ Player tunnel with canopy, dressing-room corridor, two dugouts with subs, fourth-official desk, technical areas marked on the grass
- ✅ LED boards with 8 original adverts (rotating, wipes, LED grid); two big screens + live scoreboard (score, clock, phase, GOAL / HALF-TIME / FULL-TIME messages)
- ✅ Floodlights: roof lamp rows, corner towers or poles, with glare; night uses 4 spotlights + the key light standing in for the rig
- ✅ Goals with sagging subdivided nets; corner flags that flutter
- ✅ Surroundings: city / suburb / training grounds with buildings (lit windows at night), car parks, trees, hills, practice pitches
- ✅ Pitch shader: 4 mowing patterns with sheen, multi-scale colour variation, wear (goalmouths, centre, linesman strips), divots, wet look with puddles and rain ripples
- ✅ Time of day: day, sunset, night; weather: clear, cloudy, rain (particles + wet pitch), fog (volumetric at High quality)
- ✅ Cinematic pre-match intro (aerial orbit → crane over the roof → pitch-level dolly → rise to the broadcast camera) with caption; any key skips; toggle in match setup
- 🟡 Lighting is real-time (sky ambient + SSAO + shadows); **no baked lightmaps** — the geometry is generated at runtime, which Godot's LightmapGI cannot bake
- 🟡 Wet weather is visual only — ball friction and bounce are unchanged
- 🟡 Close-up grass is shader detail on a flat surface (no grass-blade geometry)
- 🟡 Styles are archetypes inspired by famous stadium types, not replicas; spectators are flat animated cards (by design, for performance)

## Footballers (Phase 3)
- ✅ Rigged, skinned MakeHuman-based footballer (CC0) with a game-engine skeleton, retargeted to Godot's humanoid profile
- ✅ One GLB with 52 shared shape keys: build (muscular / lean / heavy / slim), age, ethnic blends, ~35 face features (jaw, chin, nose, eyes, ears, cheeks, brows, head shape) and 9 expressions
- ✅ `CharacterLook`: deterministic per-player looks — skin texture + tint, face, build, height (≈1.60–1.95 m), 6 hairstyles + buzz cuts, hair colour, 6 eyebrow sets, 7 eye colours, 4 facial-hair styles; 300 seeds → ≥295 distinct players (tested)
- ✅ Kits generated from the body surface: shirt, long-sleeved keeper shirt, shorts, socks, closed boots, gloves; they follow every body shape key; patterns (stripes, hoops, halves, gradient…), collar/cuff trim, sock bands, boot sole/accent, back name + number, front number + crest, shorts number; home / away / keeper with clash resolution
- ✅ PBR-style skin shader (SSS, pore micro-relief, stubble/beard/goatee/chin-strap, buzz cut), alpha-tested hair/brow/lash shader with strand detail, CC0 iris textures
- ✅ Squad Viewer (main menu → SQUAD VIEWER): rotate/zoom any generated player, body / face / back / boots / hand views, home / away / keeper kit, animation preview
- 🟡 Realism: believable, varied and clean, but **not photorealistic** (texture resolution, hair cards and lighting are game-quality; no wrinkle/normal maps)
- 🟡 Facial expressions: shape keys exist and blink/expression API is implemented, but expressions are not yet driven during play
- ⬜ Real-player likenesses (no rights; original players only — by design)

## Animation (Phase 3)
- ✅ Skeletal animation with cross-fades; CC0 Quaternius idle / walk / jog / sprint / hit / get-up / throw / dance clips retargeted onto the character
- ✅ 21 original football clips + mirrored left-foot / other-side versions (`FootballAnims`): idle, kick, pass (side-foot), long ball, cross, chip, volley, dribble touch, header, standing tackle, slide tackle, throw-in, keeper ready / high dive / low dive / catch / punch, two celebrations, missed-chance and conceded reactions
- ✅ Contact sync: each kick/header/throw clip starts so its contact frame lands on the simulation's real contact moment; kicking foot chosen from the ball's side
- ✅ Locomotion rate matched to ground speed from each clip's measured planted-foot speed (less foot sliding); hovering source-clip feet pulled to the turf; authored clips solve hip height so a foot stays planted (tested)
- ✅ Directional movement: sideways → lower body turns toward motion; backwards → cycle played in reverse
- ✅ Head tracks the ball (LookAtModifier3D); goal celebrations / conceded reactions / missed-shot reaction in matches
- ✅ LOD: close-up detail (lashes, teeth, tongue, pores, knit) only within 6 m of the camera; "Simple" player-model setting for weak GPUs
- 🟡 No foot IK yet (TwoBoneIK3D planned); no dedicated strafe/back-pedal clips (approximated); no turn-on-the-spot clip
- 🟡 Keeper dive and slide clips are authored key poses — readable but stiffer than motion capture

## Football database & squads (Phase 5 — 2026-12-11, details in DATABASE.md)
- ✅ JSON database in `data/database/`, split into meta, nations, competitions, stadiums, teams, players, kits and appearances
- ✅ 322 fictional players, 14 clubs in 2 leagues, 4 national teams, 8 nations, 4 competitions. Generated deterministically; all ratings labelled internal, not official
- ✅ Player record: id, names, nationality, date of birth and age, height, weight, foot, weak foot, primary/secondary positions, shirt number, overall, potential, 28 attributes, goalkeeper attributes, appearance references
- ✅ Attributes drive gameplay: 9 newly wired attributes (agility, balance, crossing, long shots, marking, interceptions, jumping, composure, weak foot) plus GK kicking, each with a measured effect in `test_database`. Height drives head height and character size, weight drives build
- ✅ Team system:
  - Starting XI, bench and reserves
  - Formation and tactics preset
  - Captain, plus penalty, free-kick and corner takers; designated takers really take the set pieces
  - Home and away kits
  - Home stadium ("Home team's ground" in match setup)
- ✅ Squad screen (main menu → SQUADS & DATABASE):
  - Swap players, auto-pick the XI, edit formation, tactics and roles
  - Player details; edit short name and shirt number
  - Transfers, releases and free-agent signings
  - Save or revert, CSV export and import
- ✅ Squad Viewer (3D) shows database players with their own appearance, height and build
- ✅ In-match substitutions (5 per team, made at stoppages; computer manager for AI teams; Pause → SUBSTITUTIONS)
- ✅ CSV/JSON import and export:
  - In game, and via `tools/db_tool.ps1` (validate, export, import, revert, generate)
  - Provenance enforced: every imported row names a source with licence, season and retrieval date
- 🟡 Competitions are data only: league, cup and tournament modes are not built (shown as text, not buttons)
- ⬜ Real-world data: none shipped; the importer is ready for properly licensed data

## Game modes (2026-12-11)
**Kick Off**
- ✅ Friendlies with any teams, kits, stadium, time/weather, difficulty, format (11v11 / 5v5) and length.
- ✅ Quick rematch: REMATCH (same set-up) and SWAP HOME / AWAY on the full-time screen.

**Training** (seven drills, personal bests saved; bot runs never write them)
- ✅ Free practice, Shooting Challenge, 1v1 Attack (earlier phases).
- ✅ Passing Practice: 60 s, three moving team-mates, pass to the highlighted one; 20 m+ passes score double.
- ✅ Dribbling Challenge: 7-gate slalom against the clock; a missed gate adds 3 s; lower time is better.
- ✅ Free-Kick Practice: 10 kicks from 18–30 m against a 4-man wall at 9.15 m and the AI keeper.
- ✅ Penalty Practice: 5 penalties to take, then 5 to save as the goalkeeper (user-controlled dive).
- 🟡 Not played by a person yet: difficulty of the new drills is unknown (bot results below).

**Penalty shoot-out**
- ✅ Standalone mode (main menu) and after a drawn knock-out tie: coin toss, alternating takers in
  squad order (best five first, keepers last), ABAB order, early finish when one side can't catch up,
  sudden death after five each, correct winner.
- ✅ Player-controlled shooting (normal shot controls) and goalkeeping (stick = side, up = high,
  shoot / pass = dive; early guess or late read; a diving body blocks, not only the hands).
- 🟡 The post-match report after a standalone shoot-out shows the 0–0 match stats (no shoot-out stats tab).

**Tournament**
- ✅ Four formats: league, league home-and-away, groups + knock-out, knock-out cup (byes for odd counts).
- ✅ Fixture generation (round robin / seeded groups / bracket), tables with points, goal difference,
  goals scored, then head-to-head points (last resort: alphabetical); AI fixtures simulated from team strength.
- ✅ Golden boot and player stats tab, bracket view, trophy ceremony (3-D cup, confetti).
- ✅ Tournament autosave after every round + 3 manual slots.
- 🟡 Knock-out draws go straight to penalties (no extra time).

**Career**
- ✅ Pick a club in any league; season schedule (double round robin), league table, matchdays played
  in the engine or simulated; multiple seasons with promotion of age, retirements and new youth.
- ✅ Budgets and wages; transfer windows; negotiation (bid → accepted / counter / rejected, max 3 bids,
  then wage and contract length); incoming offers you can accept or reject; releases with pay-off;
  contract renewals; expiring contracts leave at season end.
- ✅ Player development (weekly from minutes and ratings, season step by age), youth intake / promotion.
- ✅ Fatigue carried between matches, injuries with recovery time (excluded from selection), auto cover.
- ✅ Board objectives (league position, budget), board confidence (sacked below 15), achievements,
  stadium expansion, inbox.
- 🟡 Simplified: AI clubs only top up their squads (no AI-to-AI transfer market); no cups inside a career;
  the match simulator is a strength-based model, not the engine.

**Custom club**
- ✅ Name, short name, city, colours (18-colour palette), 7 kit patterns for home and away, crest shape
  and initials, formation, squad level (Amateur … Elite) and home stadium (style, name, capacity).
- ✅ Builds a full 23-player squad, joins a league, and is selectable in Kick Off, Tournament and Career.
- ✅ Edit or delete later; stored in the user database (`user://database/`).

**Save system**
- ✅ Separate slots per mode (autosave + 3 manual), SHA-256-checksummed envelope, atomic write with a
  backup copy, automatic recovery from the backup if a file is corrupted, version stamp + migration
  (tournament v1 → v2), import of the old single tournament file.

- ✅ Replay Theatre (saved highlights).

- Purpleshoe port, phases 1–2: UI accent recoloured to purple (`UITheme.ACCENT` / `ACCENT2`); match effects
  (whistle, kicks, bounce, post, net, ooh, applause) and menu music now load recorded files from
  `assets/audio/purpleshoe/` with the synth as fallback. UCL / Madrid audio not copied (pending licence check).

## Next actions
- Play the new modes and drills yourself; tune drill difficulty and the shoot-out keeper from real play.
- Cups inside a career; an AI-to-AI transfer market. (Extra time done in the audit.)
- Roadmap after the audit: see DEVELOPMENT_PLAN.md "Roadmap after the audit".
0. Look at the stadiums in person (all 6 styles × 3 times × 4 weathers) and say which look wrong.
1. Human playtest with keyboard and gamepad; tune pass frequency, shot volume, keeper save rate.
3. Missing laws listed above.
