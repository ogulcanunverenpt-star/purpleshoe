# FOOTBALL 27 — Testing Report

Last full run: **2026-12-11**, Godot 4.7.2 stable, Windows 11, Intel Core Ultra 7 256V /
Arc 140V, window 1600×900 (UI authored at 1920×1080).

## 0. QA audit (2026-12-11) — summary
Full audit, scores and benchmark tables: **[AUDIT_REPORT.md](AUDIT_REPORT.md)**. Fixed in this pass: keeper
dive timing (save rate 86 % → 78 % in the unit test; seeded AI matches score again), long-term fatigue and
fresh substitutes (known issue #14), back-pass rule, extra time in knock-out ties, cup bye shown as
elimination, automated runs overwriting the player's settings, beard shader bands, night stand-shadow band,
over-orange sunset, controls panel covering the pitch, SSAO cost on High (back-to-back: 54 → 74 fps).
Runs after the fixes (all silent and off-screen):
- `tools/compile_all.gd`: 0 bad scripts. Unit tests: see §2 (`test_audit` adds 5).
- `tools/smoke_all.ps1`: 7 drills + 4 captures, exit 0, no script errors.
- End-to-end presentation flow (pre-match 1–4, goal, replay, half-time, full-time, highlights): OK.
- Knock-out cup, user team after a first-round bye: PLAY MATCH → pre-match → 0-0 → **extra time (periods 3
  and 4)** → full-time → shoot-out → CONTINUE → "fixture 2 recorded, round 2": OK.
- Full 90-minute headless AI matches (`diag_match.gd --half=300 --seconds=700`, seeds 11–16): scores 0-0,
  2-0, 0-1, 0-1, 1-0, 1-1; shots 1–8 per team. Stamina trace (`--stamina`): lowest outfield stamina in the
  first half 0.34 (was 0.07).
- Seeded AI metrics (`ai_sim.gd --seeds=1+2+3 --seconds=600`): 4 goals in 3 runs (was 0); pass completion
  62–66 %; 0.86 ms per tick.
- Windows build (`tools/build_windows.ps1`): .pck exported, runtime copied, off-screen smoke match from the
  built exe OK; a capture from the built exe shows stadium, players and HUD rendered.
- Benchmark (`tools/benchmark.ps1`, 1080p, AI 11v11, V-Sync off): Low 85 · Medium 79 · High 67–74 · Ultra
  50 fps average, GPU-bound on all presets (details and caveats in AUDIT_REPORT.md §4).

## 1. How to reproduce
```powershell
.\tools\benchmark.ps1 -Presets "0,1,2,3" -Seconds 60   # reproducible 11v11 benchmark (JSON in tests/output/bench)
.\tools\build_windows.ps1 -Zip                          # runnable Windows build in build/FOOTBALL27
.\tools\run_tests.ps1      # unit tests; non-zero exit on any failure or SCRIPT ERROR
.\tools\smoke_all.ps1      # 3 drill soaks (75 s simulated each, bot-driven) + 4 screenshots
.\tools\run_godot.ps1 -Timeout 600 -- --fixed-fps 60 -- --menu-panel=kickoff --bot --flow-test --intro --cutscenes --half-seconds=20 --test-goal=4 --watch-highlights --capture-dir=tests/output/flow --quit-frames=10500   # end-to-end presentation flow
.\tools\run_godot.ps1 -Timeout 400 -- --headless -s res://football27/tests/diag_match.gd -- --seconds=180 --seed=11   # AI match diagnostic
.\tools\run_godot.ps1 -Timeout 1500 -- --headless -s res://football27/tests/ai_sim.gd -- --seeds=1+2+3+4 --seconds=450   # seeded AI metrics
.\tools\run_godot.ps1 -Timeout 150 -- -- --scene=match --bot --ai-debug=2 --capture=tests/output/ai_debug2.png --capture-frames=2200   # AI overlay
.\tools\run_godot.ps1 -Timeout 300 -- --headless --fixed-fps 120 -- --scene=match --bot --half-seconds=40 --quit-frames=14000   # full match soak
.\tools\run_godot.ps1 -Timeout 120 -- -- --scene=match --bot --force-restart=corner --capture=tests/output/c.png --capture-frames=420
.\tools\run_godot.ps1 -Timeout 120 -- --headless -s res://football27/tests/bench.gd                     # micro-benchmarks
.\tools\run_godot.ps1 -Timeout 150 -- --disable-vsync -- --scene=training --drill=free --bot --perf --quit-frames=3000   # frame timing
.\tools\stadium_shots.ps1 -Stadium german -Time night -Weather rain -Shots "broadcast,wide,pitch,aerial,outside"   # stadium captures
.\tools\run_godot.ps1 -Timeout 200 -- -- --scene=match --stadium=international --time=night --weather=rain --bot --perf --quit-frames=1500
```

## 2. Unit tests — 105 / 105 passing
(`test_audit` adds 5 (2026-12-11): long-term fatigue ceiling and fresh substitutes; a tired presser hands over;
back-pass cannot be handled and is played with the feet; extra time in knock-out ties only; a user team with
a cup bye is still in the competition.)
(`test_modes` adds 14 (2026-12-11): shoot-out order / early finish / sudden death / simulation; engine
shoot-out kicks; a user keeper's right guess saves and wrong guess concedes; save store round trip,
backup and corruption recovery; tournament v1 → v2 migration; groups → knock-out; byes, penalties and
golden boot; head-to-head tie-break; career contracts and negotiation; season, injuries, development and
save/load; stadium upgrade and injury cover; custom club create / edit / delete.)
(`test_broadcast` adds 7 (2026-12-11): every camera mode at 3 heights stays above the grass, looks
near the action with a sane lens; height / distance settings move the camera; tele uses a long lens;
the dynamic camera widens with ball speed; camera gantries in all 6 stadiums are in open air and see
both touchlines; replay recording at 60 Hz, interpolation, clamping, exact restore of the live state and
the simulation continuing; 20 s ring buffer, marked moment → 7.5 s clip, pack / unpack identical, reel
cap keeps every goal; highlights file save / list / load with objects dropped from the config;
commentary uses every goal line across 40 goals with no immediate repeat, a save line returns only after
most of its bank, low-priority lines are paced, goals always speak, no gendered pronouns; every
synthesised sound is finite, audible and unclipped, the music loop is 4 bars at 110 bpm with a smooth seam.)
(`test_presentation` adds 7 (2026-12-11): xG reference values (6 m ≈ 0.47, penalty spot ≈ 0.20,
20 m ≈ 0.06), angle / pressure / chip effects and symmetry; per-player stats from match events
(completed / intercepted passes, saves, shots on target, goal + assist, fouls / cards), ratings and
man of the match; unrated players under 10 minutes; tournament fixtures (even and odd team counts,
each pair once, one match per team per round, home-and-away doubling); reproducible simulated results,
a full season's table sums, champion, save / load round trip; quick-sim favours the stronger side with
realistic goal totals; team line ratings and outfield star player.)
(`test_stadium` adds 7: unique preset names; tier headroom ≥ 2.2 m and ≥ 2 m under every overhang;
stands outside the boards; broadcast / pitch / aerial cameras in open air; atmosphere presets;
intro flight path never passes through stands or roofs and ends at the broadcast pose;
every style builds headless with a crowd and nothing solid inside the field of play.)

| Suite | Tests | What is verified |
|---|---|---|
| test_ball_physics | 12 | free-fall time (10 m in 1.42–1.48 s), grass rebound ratio 0.30–0.55, drag (30 m/s loses 15–35 % in 1 s), Magnus direction + size (1–5 m bend over 20 m), topspin dips vs backspin floats, skid→roll transition, 3-D roll == 1-D model (±2 %), roll distances, post rebound, net keeps the ball in goal, side netting, determinism |
| test_kick_solver | 5 | ground passes arrive at requested pace, lofted passes land within 1.2 m, driven + curled shots within 0.3 m of target, live 360 Hz ball matches the solver, execution error scales with skill |
| test_rules_and_team | 6 | goal-line rule (whole ball), out of play, penalty area, formation positions (256 checks), deterministic squads, attribute effects |
| test_player_and_ai | 5 | acceleration/top speed, sprint dribble + 90° turn keeps the ball, 18 m pass received, shots vs keeper, defender dispossesses a dribbler |
| test_match | 17 | throw-in award/spot/taker holds ball/back in play; goal kick vs corner by last touch, goal-area spot, opponents out of the box, 9.15 m at corners; goal + own goal scoring, kick-off positions (own halves, outside the circle); offside called on receiving, onside not called, no offside from a throw-in; foul → free kick at the spot + yellow, 9.15 m, second yellow → sent off, foul in box → penalty with legal positions + keeper on line; DOGSO → red; clock: waits for kick-off, half-time after 45+stoppage, ends swap, 2nd-half kick-off by other team, full-time 90+N; interception changes possession; chip clears a keeper 5 m out (6/6 goals); cross lands in the box near the striker; header redirects ball to goal; slide tackle wins ball from the front / fouls from behind; 45 m/s shots never penetrate the post; key rebinding swaps conflicts + resets; 180 s AI 11v11 and 90 s 5v5 flow checks (passing, completion ≥ 50 %/45 %, live ball > 60 %, no restart stall > 10 s, nobody leaves the stadium) |

| test_ai | 7 | all 5 formations: 11 slots + roles, right number of defenders, back line higher and shape longer when attacking; tactics presets, low block deeper and engaging later than a high press, score/clock adjustments (chasing late, protecting a lead, none early, base plan untouched); difficulty profiles strictly improve with level, softmax picks the best option 99 %+ at Legendary and less often at Beginner; carrier rates an open team-mate safer and more valuable than a marked one, threat/loss-cost shape; keeper reads a ball rolling into goal vs wide vs away; same seed ⇒ identical match; seeded 240 s 11v11 low block vs high press: possession, passes, completion, pass length, width, no swarming, low block's line ≥ 3 m deeper, high press closer to the carrier, nobody stuck, restarts taken, cost per tick |
| test_database | 10 | shipped database valid, labelled internal, all fictional, provenance recorded, generator deterministic and identical to the shipped files; record fields, age on birthday, overall weights by position, round trip, ratings → PlayerAttributes; **attribute effects measured**: long shots (27 m spread smaller, 11 m unchanged), crossing, composure under pressure, weak foot (1★ vs 5★), left-footer's weak side, agility turn rate, jumping, balance, interceptions win a near-tie loose ball, marking distance; TeamData conversion, every team (incl. national) playable with a home ground, designated penalty taker takes the penalty, appearance + height on the pitch; auto-pick (3 CBs in a back three), swap, transfer of a starter (XI refilled), release/sign, minimum squad size; CSV export → import identical, JSON export/import; documented update accepted (striker overall recomputed, formation/tactics changed), missing source / missing licence / invalid position rejected, rejected import leaves the database untouched, new player via squads.csv; appearance fields, BMI → build, unknown hairstyle reported, every appearance distinct; substitutions: GK only for GK, waits for a stoppage, fresh stamina and no inherited card, substitute's own ratings, limit 5, computer manager changes a tired player |
| test_characters | 3 | look generation deterministic, 300 seeds → ≥ 295 distinct, ≥ 5 hairstyles, ≥ 3 ethnic backgrounds, heights sane; GLB has the humanoid skeleton, all body/kit/hair meshes, ≥ 50 shape keys on the body and the same keys on the kit, look weights applied, exactly one hairstyle visible; all 21 football clips + mirrors exist, contact times inside the clips, grounded clips keep a foot within 4 cm of the floor at 12 sampled moments, backswing lifts the foot, kicking foot in front of the body at contact (both feet) |

Runner safety: a test passes only if it reaches its final `done()`, makes ≥ 1 assertion and
no assertion fails; the PowerShell wrapper also fails the run on any `SCRIPT ERROR`.
(An early version of the runner reported aborted tests as passes — found and fixed.)

## 2b. Phase 5 database runs (2026-12-11)
- `.\tools\db_tool.ps1 validate` → 322 players, 18 teams, VALID. `export --format=csv` writes the 9 CSV files.
- Full 11v11 bot match, FC Meridian vs Harbourside Rovers from the database (2 × 60 s halves, `--fixed-fps 120`):
  kick-off to full-time, 0 script errors, 5 AI substitutions between 57' and 82', no frame over 36 ms.
  Found in this run: the AI took off a player it had brought on 15 minutes earlier → computer managers
  now leave substitutes on unless they are exhausted.
- Bugs found by the new tests and fixed:
  - Transferring a starter left the old club with 10 starters (the replacement was erased right after being placed).
  - JSON loads appearance numbers as floats, so a CSV round trip changed them; they are now normalised on load.
  - An import row with an empty `data_source` silently kept the old source; such rows are now rejected.
- `smoke_all.ps1`: all drills run and captures OK (training now uses database teams).
- Screenshots inspected (`tests/output/`): `squads.png` (squad screen — the attribute table first overflowed
  and hid the goalkeeping ratings; compacted), `subs_panel.png` (pause → substitutions in a match),
  `match_setup.png` (Club default / Home team's ground options).

## 2c. UI redesign runs (2026-12-11)
- `tests/compile_all.gd` loads every script: 0 failures.
- Captures inspected (`tests/output/ui/`, `tests/output/res/`): main menu, training and team sub-menus,
  all 4 pre-match steps, tournament setup / mid-season hub / finished season, settings, squads, HUD in
  play, half-time report, full-time SUMMARY / STATS / PLAYER RATINGS / KEY MOMENTS, at 1600×900 plus
  1280×720, 1024×768 (4:3) and 2560×1080 (21:9) via `--window=WxH`.
- Bugs found in captures and fixed: menu entries stacked on each other (slide animation fought the
  container layout); full-screen sub-screens rendered at 0×0 (`set_anchors_preset` inside `_ready`
  kept the old rect); pre-match pages pushed off-screen (slide froze a pre-layout size into the anchors);
  team cards wider than the screen; feature card growing over the footer; goalkeeper chosen as
  "star player"; HUD visible behind the match report; squad screen still calling competitions "data only".
- Full 11v11 bot match (300 s halves, headless): kick-off → half-time → full-time, 10 AI substitutions,
  0 script errors. `smoke_all.ps1`: all drills pass, all captures OK.

## 2d. Broadcast presentation runs (2026-12-11)
All windowed runs off-screen and silent (`run_godot.ps1` background mode; window position verified at
(−30000, −30000) with valid captures).
- **End-to-end flow** (menu → pre-match TEAMS / CONDITIONS / LINE-UP / PREVIEW → KICK OFF → loading →
  stadium intro → walk-out with PA welcome → team sheets → kick-off → forced goal → commentary + PA goal
  announcement → celebration cam → instant replay (3 angles) → half-time shot + report → second half with
  AI substitutions announced → added-time board → full-time shot → player of the match → full-time report
  → highlights reel): completed, 0 script errors. Event screenshots inspected (`tests/output/flow4/`).
- **Full-length soak** (11v11, 300 s halves, headless `--fixed-fps 120`, with recorder, commentary, crowd
  intensity and footsteps active): kick-off → half-time → full-time, 1 highlight clip cut, 0 script errors.
  `run_tests.ps1` 86 / 86, `smoke_all.ps1` all drills and captures OK, `compile_all` 0 failures.
- **Replay Theatre**: a test highlights file (`tests/make_test_highlights.gd`) was listed, watched in the
  rebuilt Spanish stadium at sunset and the screen returned to the list; the test file was then deleted.
- **Camera modes**: all 8 captured in a bot match (free camera in training); tele / wide first looked at
  the inside of the stand (gantry inside the seating) → stadium-aware gantries with a line-of-sight test;
  re-captured in 3 stadium styles.
- **Bugs found and fixed**: forced-test shot hit the post / was saved (hook only); player of the match
  had been substituted off → falls back to the best-rated player still on; simultaneous substitutions
  made PA announcements overlap → queued; "1 minutes" wording; replay labels unreadable over the ad
  boards → panel; HT / FT orbit clipped the roof → wider, higher orbit; crowd "ooh", chant and excited
  layer clipped (peaks 2.4–6.0) → normalised (found by the new audio test); background audio synthesis
  outlived the AudioBank at quit → the task is awaited in `_exit_tree`.
- **Test runner bug**: `run_godot.ps1` returned exit code 0 for failing runs (PowerShell's
  `Start-Process` only reports `ExitCode` if the process handle was read). Fixed and verified with a
  script that exits 3. Earlier "exit 0" results rested on the printed pass / fail counts and the
  SCRIPT ERROR scan, which were correct.

## 2e. Game modes runs (2026-12-11, all silent and off-screen)
- `run_tests.ps1`: **100 passed, 0 failed**. `compile_all`: 0 failures.
- `smoke_all.ps1` (now 7 drills): exit code 0, 0 script errors. Bot results: shooting 0–5 goals from
  15–19 shots over several runs (same range as before), 1v1 0/10, passing 6–10 points,
  dribbling 20–29 s with 2–6 missed gates, free kicks 0–2 / 10, penalties 5–7 / 10. These measure the bot,
  not how hard the drills are for a person.
- End-to-end flows (`--flow-test --bot`):
  - Penalty shoot-out mode: pre-match pages 1–4 → shoot-out → "WIN 4-1 ON PENALTIES" report.
  - Tournament (groups): PLAY MATCH → pre-match → match → full-time → CONTINUE → hub, twice in a row;
    results recorded and the round's other fixtures simulated.
  - Tournament (knock-out cup): a 0-0 semi-final went to penalties (2-0), the report shows
    "PUERTOLUZ CF WIN 2-0 ON PENALTIES", CONTINUE recorded it in the bracket.
  - Career: PLAY MATCH → match (1-0) → result recorded, next fixture set, back to the career hub.
- Captures inspected: career setup / overview / squad / transfers, tournament groups hub and bracket,
  custom club form, shoot-out board, the four new drills, competition post-match reports.
- Bugs found and fixed during the runs: shoot-out preview script error (missing length row),
  retirements leaving a national XI with 10 players, career text overflowing, the black away-kit preview,
  "a ankle sprain", shoot-out board covering captions, the dribble bot watching the ball instead of its path,
  the user keeper's dive missing balls between body and hands, and CONTINUE not reached after a knock-out
  shoot-out in flow tests.

## 2f. Purpleshoe port: purple theme + recorded audio
- `tools/run_tests.ps1`: 105 passed, 0 failed, 0 script errors.
- `tools/run_godot.ps1 -- --headless -s res://football27/tests/compile_all.gd`: no script compile errors.
- `--import` run after copying `assets/audio/purpleshoe/`; the file-backed sounds were not played
  or listened to in a running build, so their loading at runtime is **not yet verified**.
- Not verified: the purple palette visually (no screenshot captured).

## 3. Gameplay soak tests (headless, `--fixed-fps 120`, AttackerBot as the user)
Event counts from representative runs (bot is deliberately simple — no skill moves):
| Drill | Duration | Result |
|---|---|---|
| Free Training | 75 s | 18–20 shots, 1–3 goals, 6–7 catches, 7–8 parries, 1–2 woodwork, outs reset correctly, no errors |
| Shooting Challenge | full 60 s | 16–19 shots, 1–7 goals (latest: 17 shots, 1 goal — keeper strong), drill finishes with results screen, records untouched by bot |
| 1v1 Attack | 10 rounds | exactly 10 outcomes; bot wins 1–2/10 (defender tackles, interceptions, saves, misses) |
All three: **0 script errors, 0 timeouts** (smoke_all.ps1 exit code 0).

## 3b. Match simulation (AI vs AI, headless)
- Full match soak (`--scene=match --bot --half-seconds=40`): kick-off → half-time → second half → full-time,
  stats overlay, **0 script errors**.
- `diag_match.gd`, 180 s per run, seeds 11 / 1 / 2 (after the final pass-lane fix):
  pass completion per team 75 % / 75 %, 100 % / 20 %, 73 % / 73 %; 3–8 shots per run; longest dead-ball
  spell 4.4–5.0 s; ~0.6 ms per 11v11 simulation tick.
- Bug found by the diagnostic and fixed: an opponent standing *in* the passing lane was rated "safe"
  (he only had his reaction time to beat) → passes intercepted within 0.2 s. Now any opponent within leg
  reach of the lane blocks it. Completion rose from ~50 % to ~75 %.
- Bug found by the clock test: `start_second_half()` did not roll new stoppage time → fixed.
- Clock ran while waiting for a kick-off (seen in a human-mode capture: 01:09 before kick-off) → fixed + tested.

## 3b-2. Football AI — seeded AI-vs-AI metrics (`tests/ai_sim.gd`, 2026-12-11)
4 seeds × 450 s of simulated play per configuration, Professional difficulty unless stated,
FC Meridian (4-3-3) v Harbourside Rovers (4-4-2). Rates scaled to 90 minutes of playing time
(players move in real time; only the match clock is compressed). **0 script errors.**

| Metric (mean of 4) | Balanced v Balanced | Legendary v Beginner | Possession v Counter-attack |
|---|---|---|---|
| Possession % | 49 / 50 | **58 / 41** | 54 / 45 |
| Passes per 90 | 540 / 534 | 264 / 435 | 486 / 522 |
| Pass completion % | 70 / 59 | **78 / 52** | 69 / 63 |
| Forward passes % | 28 / 35 | 51 / 44 | **20 / 38** |
| Shots per 90 | 18 / 9 | 24 / 12 | 15 / 15 |
| Average shot distance m | 16 / 16 | **8 / 22** | 17 / 13 |
| Goals per 90 | 3 / 9 | 6 / 3 | 0 / 3 |
| Fouls per 90 | 9 / 9 | **3 / 15** | 9 / 0 |
| Cards per 90 | 6 / 9 | 3 / 12 | 9 / 0 |
| Defensive line height m (from own goal line) | 25 / 26 | 26 / 24 | 28 / **19** |
| Defensive block length / width m | 36×37 / 36×40 | 36×37 / 27×39 | 36×37 / 36×38 |
| Nearest defender to the carrier m | 6.6 / 7.4 | 6.2 / 4.7 | 5.7 / 6.4 |
| In play % · longest stoppage | 78 % · 9.2 s | 75 % · 9.5 s | 78 % · 5.2 s |
| Cost per 120 Hz tick | 1.08 ms | 1.05 ms | 1.06 ms |

Reading:
- **Difficulty** changes decisions, not physics: Legendary keeps the ball longer, completes far more
  passes, shoots from much better positions and fouls far less (Beginner's rash tackles from behind
  give away fouls and cards).
- **Tactics** show up in the numbers: the counter-attacking side plays twice the share of forward
  passes and defends ~9 m deeper; the possession side passes sideways more.
- Possession, shots, fouls, cards and in-play time are in realistic ranges on average. Goals per
  90 swing between 0 and 9 per team: 30 minutes of play per configuration is too little to judge
  scoring rates.
- **Not realistic yet:** pass completion 59–70 % at equal level (real ≈ 80 %); crosses and lofted
  passes rarely find a team-mate; Legendary passes less often than real top sides (it carries the
  ball more).

Problems found by the harness and fixed during tuning:
- **Pressing zone inverted:** teams pressed high up the pitch and only contained near their own goal → fixed.
- **AI 11v11 cost 2.7 ms/tick:** the pitch-control grid was refreshed in one go. It is now spread one
  row per tick and the shape geometry cached per tick → 0.85–1.1 ms.
- **Own goals:** a defender carried the ball into his own net, and a keeper ignored a slow ball rolling
  in. Now no carries toward our own goal inside our box, a liability term near our own goal, back-passes only as a
  safe reset, and the keeper collects any loose ball predicted to cross his goal line.
- **Too many shots (36 per 90):** a missed shot now costs the possession → 9–18 per 90.
- **Over-confident passing:** predicted success was calibrated against simulated outcomes (passes rated
  80–100 % succeeded 74 %; after the fix 84–91 %). Lofted passes need a clear race win.

Visual check: the F3 overlay was captured in a rendered match (`ai_debug.png`, `ai_debug2.png`). The
first version's labels were huge and overlapping; now they're smaller, only the carrier shows decision scores,
and the space map is fainter.

## 3c. Phase 3 character runs
- smoke_all (3 drills + 4 captures) with the detailed players: **0 script errors**, all captures OK.
- Full bot 11v11 match soak (`--half-seconds=40`) with 22 detailed players: KO → HT → FT, **0 script errors**.
- Bug found by a test: the skeleton's cached global bone poses were stale right after seeking an
  animation, so the first grounding test passed vacuously and the run-speed calibration read wrong
  values (sprint "slower" than jog). Fixed by computing poses from the local bone chain
  (`FootballAnims.pose_global`); the test now also checks the pose actually changes.

## 4. Visual inspection (rendered captures in `tests/output/`, git-ignored)
Reviewed: main menu (live stadium, idle players, UI), free training (goal announcement,
keeper dive), shooting challenge (timer, HUD), 1v1; Phase 2: exhibition setup, key-binding screen,
settings, 11v11 kick-off (human mode), corner, free kick with wall, penalty. Issues found and fixed during review:
- Free-kick wall and corner shapes formed late (players still walking when the kick was ready) →
  set-piece shape players are now placed when the restart is ready, hidden by a 0.4 s broadcast cut.
- Main-menu info card overlapped the new overlay panels → hidden while an overlay is open.
- Controls panel text overflowed → widened, labels shortened.
- Goal-mouth wear rendered as brown blotches → reduced and smoothed.
- Near-stand shadow covered a third of the pitch → sun moved behind the main stand, higher.
- Broadcast camera too close / in front of the boards → pulled back and lowered.
- Radar translucent over bright areas, thin lines vanishing at UI scale → opaque, thicker lines.
- Anchored HUD panels used absolute `position` (would be off-screen) → anchor offsets.

Phase 3 (Squad Viewer / match captures), problems found by looking at renders and fixed:
- Exploding body/kit geometry: shape-key deltas were captured on top of each other → keys now captured
  from separately generated humans (max delta 1.3 m → ≤ 11 cm).
- Eyes, teeth and hair floating off the face (attachments not following face keys) → bound with
  Surface Deform to the full base mesh.
- Black eyes → PNG with alpha + alpha scissor; red-looking brown irises desaturated.
- Saw-tooth kit hems → hem loops flattened onto best-fit planes; socks poking through boots → socks stop at the ankle.
- Boots that showed toes → closed boots built from the foot's convex hull, shrink-wrapped and skinned.
- "Claw" hands (finger roll mismatch in retargeting) → finger tracks dropped, relaxed procedural curl.
- Goatee running down the neck → chin found from the geometry, beard zone stops under the jaw.
- Glossy "plastic" black hair → strand variation, lower specular; three unsuitable styles removed.
- No name/number on shirts and stripes drawn as hoops → glTF flips V; the kit shader now un-flips UV2.
- Low dive with the head in the turf, slide lying flat → poses corrected.

## 4b. Phase 4 stadium captures (inspected)
All six styles from wide, outside/aerial and pitch-level cameras; English night / sunset,
Spanish rain, German night, traditional fog; four frames of the intro; menus with the new
setup options. Issues found and fixed from the captures:
- Distant city cut off by the camera far plane (800 m) → 4,000 m; haze reduced so buildings read.
- Flat white surroundings → varied city lots (grass / paving / asphalt), darker paving.
- Night lit the whole city like daytime → surroundings, buildings, cars and trees darken at night;
  only floodlight spill near the stadium and street lights remain.
- Sunset too dark → stronger key light and ambient.
- Rain pitch washed out and glossy → lower specular, slight green-grey tint; SSR disabled (cost, artefacts).
- Fog hid the pitch → density reduced.
- Roof lamps oversized, gable roof too high → resized.
- Long screen messages overflowed → font size fits the longest line.
- Exhibition setup panel covered the menu tagline → overlays moved down, tagline hidden.

Spectator / seat instances per style: English 32.9k / 35.9k, Spanish 61.0k / 66.2k,
German 41.6k / 35.5k, traditional 10.6k / 8.3k, international 72.2k / 78.5k, training 133 / 560.

## 5. Performance
- Frame timing, free drill, High quality, V-Sync off: **120 fps** sustained, worst frame 8.3 ms in
  11 of 12 two-second windows; **one 50 ms hitch in 3,000 frames** (first large announcement /
  glyph + pipeline warm-up suspected — not yet confirmed).
- Micro-benchmarks: `BallPhysics.step` 0.012 ms; 3 s prediction 0.95 ms; ground-pass solve
  2.9 ms; lofted 0.76 ms; driven shot 0.38 ms; curled shot 1.0 ms.

- Phase 3, 11v11 with 22 detailed players, 1600×900, High: **≈95–115 fps**, worst frame 13–20 ms,
  0 hitches > 33 ms in 1,200-frame runs (one 66 ms hitch seen once while tuning the LOD distance).
- Phase 4, 11v11, detailed players, bot playing, 1600×900, High, V-Sync on (1,500 frames):
  international night rain **71–91 fps**; German day **66–92 fps**; English sunset fog **79–90 fps**;
  training ground **120 fps** (cap). Draw calls 320–430.
  Same command on the pre-Phase-4 build (commit `6b0c4cb`): **91–99 fps** → the new stadiums cost ≈15–20 %.
- **Stutter investigation (2026-12-11).** The "~60–75 ms hitch every ~240 frames" reported after
  Phase 4 was mostly a **measurement artefact**: `--perf` printed a line every 240 frames through
  a piped console, and that write could block a frame. `--perf` now buffers everything (per-window
  stats, every hitch with process / physics / render-CPU / render-GPU times, and `--log-events`
  lines) and prints at quit; hitch detection uses wall-clock time so it also works under
  `--fixed-fps`. `--perf-live` restores live printing.
- One **real** stutter remained, reproducible on every run: **≈130 ms freezes when the half-time
  and full-time screens open** (deterministic `--headless --fixed-fps 120` runs, 2/2 runs, same
  moment each time; +~310 objects). Cause: `UITheme.font()` / `display_font()` created a new
  `SystemFont` per label, so every screen re-resolved the Windows font and rebuilt glyph caches
  (~36 fonts for the stats screen). Fix: fonts are cached per weight. After the fix: half-time and
  full-time cause no hitch in headless (2 runs) or windowed runs; open play shows no reproducible
  spikes (headless game logic: worst frame 6.9 ms after warm-up over 1,800 frames).
- Residual: isolated 35–50 ms frames (rarely ~75–95 ms) that land on different frames from run to
  run, with normal script and render times. They were measured while another Godot session was
  running on the same laptop (shared Arc iGPU; frame rate dropped to 35–60 fps during those runs)
  and are more frequent with V-Sync on (vsync 10 vs no-vsync 2 per 3,000 frames under load).
  Treated as environment / present-side, not game code; to be re-measured on an idle machine.
- `footballer.glb` is 33 MB (52 dense shape keys on every mesh); first load + clip build ≈ 1–2 s.

## 6. Not tested (honest gaps)
- **No human playtesting yet** of input feel or of a full match played by a person (keyboard or
  gamepad). All gameplay verification is automated (unit tests, AI soaks, screenshots). Gamepad
  mappings and pad rebinding were not exercised with a physical controller.
- The rebinding screen was rendered and its logic unit-tested, but not clicked through by a person.
- Fullscreen toggle, V-Sync toggle and quality presets were not visually verified after switching
  (code paths run without errors at start-up; settings persist).
- Audio was synthesised and played without errors, but not listened to by a human (automated runs use
  the Dummy audio driver); the new music, crowd layers, footsteps and PA chime have only been checked
  numerically (level, clipping, loop seam).
- Text-to-speech commentary (*Captions + voice*) was not heard: automated runs never speak. Which voices
  exist depends on the Windows installation.
- Replays, cut-scenes and the theatre were checked from event screenshots, not watched as video; skipping
  with a real key / pad press was not exercised (the skip path is the same as the end of a sequence).
- Low/Medium/Ultra quality performance not measured; no other GPUs tested.
- Main-menu button navigation was not driven automatically (scene start-up verified only).
- Goal celebrations / conceded / missed-shot reactions are wired to match events but were not seen in a
  capture of a real goal (clips themselves were rendered in the Squad Viewer).
- Character animation was judged from still frames and short captures, not from video playback.
- Whether Godot generated mesh LODs for the shape-keyed meshes was not verified.
- Squads screen: rendered and its operations unit-tested, but not clicked through by a person;
  the in-game IMPORT CSV button was not exercised with real user files (the same importer is unit-tested).
- Substitutions panel: rendered in a match (`--open-subs`), changes tested in code; not made by a person in play.
- New UI: navigated only through capture hooks (`--menu-panel`, `--prematch-step`, `--postmatch-tab`,
  `--tournament-demo`); no person has clicked / pad-navigated through it, and transitions were seen as
  stills, not motion. Playing a tournament fixture through to CONTINUE was not driven end-to-end
  (the recording / simulation / table logic is unit-tested). Rumble untested without a pad.
  Display-mode / resolution / render-scale switching at run time not exercised.
- Stadiums: the crowd reactions (cheer, ooh, applause, wave) run without errors but were not watched
  in motion; Low / Medium quality stadium paths (painted crowd, no seats) not captured; the intro was
  checked from 4 still frames, not video; rain particles seen only in stills; cloudy weather not captured.

- Game modes: no person has played a shoot-out as keeper or taker (the keeper is unit-tested with
  scripted input), clicked through career negotiations or created a custom club in the UI (models are
  unit-tested; screens were rendered). The new drills were played only by the bot. A full career season
  was simulated in unit tests, not played match by match through the engine.

## 7. Known issues
| # | Issue | Severity | Plan |
|---|---|---|---|
| 1 | ~~Keeper too strong~~ improved: dive time limited by distance and diving skill (unit test 18 saves / 5 goals ≈ 78 %); still above the 65–70 % target | Low | tune with human play |
| 2 | Exit-time "ObjectDB instances leaked" warnings in test runs (SimContext ↔ player reference cycle in teardown) | Low (tests only) | add `SimContext.dispose()` |
| 3 | ~~Periodic hitch~~ fixed: was perf-print artefact + 130 ms half/full-time font rebuild. Residual rare 35–95 ms frames seen only under load from other processes; not re-measured on an idle machine | Low | re-check on an idle machine |
| 10 | No baked lighting; wet pitch is visual only; spectators are flat cards | Low | by design for runtime-generated stadiums |
| 4 | Characters are realistic-looking but not photorealistic; authored football clips are stiffer than mocap; no foot IK; no strafe / back-pedal clips | Medium | foot IK, more clips, higher-res textures |
| 9 | Exit-time "resources still in use" errors (scripts kept alive by the SimContext ↔ player cycle) | Low | same fix as #2 |
| 5 | AI pass completion 59–70 % at equal difficulty (real ≈ 80 %); crosses / lofted passes rarely succeed; scoring rates vary widely between short samples | Medium | longer seeded runs, tune receiving / first touch, playtesting |
| 7 | Laws not implemented: handball, keeper 6-second, double touch, throw-in directly into goal, in-match injuries (back-pass rule added in the audit) | Medium | later phase |
| 11 | Engine "Node not inside tree" / "get_node() with absolute paths" errors printed by `test_stadium` (floodlight heads built with `look_at` outside the scene tree); tests pass | Low (tests only) | use `look_at_from_position` / build transforms by hand |
| 12 | ~~Knock-out draws go straight to penalties~~ fixed: extra time (2 × 15 min, change of ends) then penalties | — | — |
| 18 | Post-match report after a standalone shoot-out shows the empty 0–0 match stats; no shoot-out stats tab | Low | add a shoot-out tab |
| 19 | Career simplifications: no AI-to-AI transfers (AI clubs only top up squads), no cups inside a career, simulated results from a strength model | Medium | later phase |
| 14 | ~~Substitute stamina drains to 0 in ~18 minutes~~ fixed: long-term fatigue ceiling by minutes played, fatigue-aware pressing / chasing / sprinting | — | — |
| 20 | Benchmark numbers vary up to ±30 % between sessions on the shared-memory laptop GPU (other programs, power state); compare back-to-back runs | Low | re-run on an idle machine |
| 21 | AI pass completion 62–70 % (real ≈ 80 %); 90-minute AI matches average ≈1.2 goals (real ≈2.7) | Medium | tune receiving, shot volume, playtesting |
| 15 | Short matches (e.g. 45 s halves) give thin report numbers (a handful of passes, few shots) — the stats match the rules counters; 10-minute matches give normal figures | Low | by design |
| 13 | One shipped keeper (FC Meridian) is rated 86 in a 79-rated XI: a generator outlier, valid but generous | Low | tune generator spread if it matters in play |
| 8 | Set-piece shapes are snapped into place (hidden by a cut) rather than walked into | Low | presentation choice |
| 6 | 1v1 drill difficulty against humans unknown (bot wins 1–2/10) | Medium | playtest + tune defender stand-off and tackle rates |
| 16 | Replay Theatre shows the clubs' current squads: if a squad changed since the match, faces / names differ from the original players (positions and actions are exact) | Low | store appearances in the highlights file |
| 17 | The `--test-goal` hook moves the ball directly, so its goal does not count as a shot in the stats | Low (test hook only) | — |
