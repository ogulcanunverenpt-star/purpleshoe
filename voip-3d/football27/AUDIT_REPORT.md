# FOOTBALL 27 — QA Audit Report

Audit date: **2026-12-11** · build audited: `d20607b` (game modes) → fixed build in the following commit.
Hardware: Intel Core Ultra 7 256V, Intel Arc 140V integrated GPU (8 GB shared), Windows 11, Godot 4.7.2.
All runs were automated, silent and off-screen (see `tools/run_godot.ps1`). **No person has played the
game yet**; every score below that depends on feel is marked as such and is held down for that reason.

## 1. How the audit was done
| Area | Method |
|---|---|
| Source / architecture | Read the core loop (`SimContext`, `MatchRules`, `FootballPlayer`, AI, keeper), settings and save code; compile check of every script (`tests/compile_all.gd`, 0 errors) |
| Automated tests | `tools/run_tests.ps1` (all suites), `tools/smoke_all.ps1` (7 drills), end-to-end flows (kick-off → pre-match → intro → goal → replay → half-time → full-time → highlights; knock-out tie → extra time → shoot-out → bracket) |
| AI / rules | Seeded AI-vs-AI metrics (`tests/ai_sim.gd`), full 90-minute headless matches (`tests/diag_match.gd --stamina`), per-stage profiling (`--profile`) |
| Visuals | 1920×1080 captures of match (night/day/sunset, broadcast and player cams), Squad Viewer face/body, menus; before/after in `docs/screenshots/` |
| Performance | New reproducible benchmark `tools/benchmark.ps1` (fixed seed 27, AI vs AI 11v11, English stadium at night, 60 s after 12 s warm-up, V-Sync off, all four presets) |

## 2. Scores (0–10)
Scale: **0–2** missing or broken · **3–4** works but clearly amateur · **5–6** competent indie ·
**7–8** strong indie / approaching commercial · **9–10** AAA-comparable. "Before" = build `d20607b`.

| # | Category | Criteria used | Before | After | Why (evidence) |
|---|---|---|---|---|---|
| 1 | Gameplay responsiveness | Input → action latency, control of momentum, kick wind-up, switching | 5 | 5 | Input is read every 120 Hz tick; kicks wait for the animated contact frame (≈0.2–0.3 s), which may feel sluggish. **Not playtested** — score cannot rise without a person playing |
| 2 | Ball physics | Scale/mass, drag, Magnus curve, bounce/spin, CCD, posts/nets, solver accuracy | 7 | 7 | Unit-tested trajectories, rebounds and solvers; credible curl and dip. Rain does not change ball behaviour |
| 3 | Player movement realism | Acceleration/turning momentum, stamina effect, foot sliding, collisions | 5 | 5 | Momentum, turning circles and stamina are modelled; locomotion speed is matched to clips. No strafe/back-pedal clips (back-pedal plays the run reversed), no foot IK |
| 4 | Player facial realism | Geometry, skin, eyes, hair, facial hair, variety, expressions | 2 | 3 | MPFB (CC0) faces with distinct shapes and skin tones, but smooth/androgynous, hair is a shell "helmet", no expressions. Fixed: beard shader painted dark bands under the eyes |
| 5 | Animation quality | Locomotion, football actions, blending, contact sync | 4 | 4 | CC0 mocap walk/jog/sprint; 21 hand-authored football clips are stiff; contact frames are synchronised with ball events |
| 6 | Stadium realism | Architecture, crowd, lighting, pitch, atmosphere | 5 | 5 | Six coherent procedural stadiums with roofs, boards, floodlights, weather. Crowd is flat cards. Fixed: black night shadow band over the near touchline, over-orange sunset |
| 7 | AI intelligence | Shape, passing, runs, pressing, shot selection, measurable tactical identity | 4 | 5 | Tactics are measurably distinct (low block line 22.7 m vs high press 29.1 m from goal, 4 seeds). Before: 0 goals in 3 seeded runs and very few shots; after: ~6 shots per team per 90 and 0–3 goals per match. Pass completion 62–70 % (real ≈ 80 %) |
| 8 | Goalkeeper intelligence | Positioning, reaction, diving, catching/parrying, distribution, crosses | 4 | 5 | Before: dived instantly and reached almost everything (86 % in the unit test, 0 goals in seeded matches). Now dive time is limited by distance and diving skill: 78 % in the unit test, goals happen. Back-pass rule respected |
| 9 | Football rule accuracy | Laws 1–17 coverage, restarts, offside, fouls/cards, timing, competitions | 6 | 7 | Offside, fouls, advantage, cards, penalties, all restarts, stoppage time, substitutions. Added: back-pass rule, extra time in knock-out ties. Missing: handball, keeper 6-second rule, double touch |
| 10 | UI aesthetics | Visual system, hierarchy, readability, consistency, resolutions | 6 | 6 | Consistent dark/lime design system, checked at four resolutions. Fixed: controls panel permanently covered the pitch (now fades after 12 s); bye shown as "Your team is out" |
| 11 | Audio immersion | Crowd, ball/foot SFX, whistle, music, commentary, mixing | 4 | 4 | All sound is synthesised in code; Windows TTS commentary. **Never listened to by a person** |
| 12 | Performance | 60 fps at 1080p, frame-time stability, memory, presets | 5 | 6 | See §4. High: avg 54 → 67–74 fps, GPU 17.5 → 12.7–14.2 ms. Not a locked 60 on High on this iGPU (p95 18–20 ms) |
| 13 | Game stability | Crashes, script errors, soft-locks, data safety | 6 | 7 | No script errors in any run. Fixed: automated runs could overwrite the player's settings file; knock-out bye soft-lock in the hub's wording. Exit-time leak warnings remain (tests only) |
| 14 | Overall entertainment | Would a player keep playing? | 4 | 4 | Many modes and a complete match loop, but feel, difficulty and fun are **unverified without a playtest** |

The scores are deliberately conservative: nothing here is AAA-comparable, and the gap is largest in faces,
animation and audio, which need assets, motion capture or human review rather than code.

## 3. Weaknesses by severity
**Critical** (crash / data loss / unplayable): none found.

**High**
| Issue | Status |
|---|---|
| Keepers saved almost every shot; seeded AI matches ended 0-0 | **Fixed** — physical dive time from distance and diving skill; AI shoots a little more readily |
| Automated / benchmark runs could save over the player's settings file | **Fixed** — `save_settings()` is a no-op in bot, benchmark and `--background` runs |
| Beard shader drew dark bands under the eyes, stubble invisible | **Fixed** — zones recalibrated, visible stubble, moustache and goatee placed correctly |
| No human playtest of feel, difficulty, audio or commentary | **Open** — needs a person |
| Faces and authored animations far from commercial quality | **Open** — needs better assets / mocap; documented limitation |

**Medium**
| Issue | Status |
|---|---|
| Substitute stamina hit 0 in ~18 minutes; no long-term fatigue | **Fixed** — stamina ceiling falls with minutes played (18–34 % over 90 min by stamina attribute); tired players hand over pressing and save sprints; substitutes are genuinely fresher |
| Back-pass rule missing (keeper handled deliberate foot passes) | **Fixed** — Law 12 back-pass, AI keeper plays it with his feet |
| Knock-out draws went straight to penalties | **Fixed** — two 15-minute halves of extra time with change of ends, then penalties |
| User team with a cup bye shown as "out" (no PLAY option message) | **Fixed** — bye recognised, explained in the hub |
| Night: one-light floodlight model threw a black stand shadow across the near touchline | **Fixed** — partial night shadows (four-corner floodlighting) |
| SSAO cost ≈5 ms per frame at 1080p on High | **Fixed** — half-resolution low-quality SSAO on High, full on Ultra; High MSAA 4× → 2× + FXAA |
| Controls panel covered the pitch in every match | **Fixed** — fades after 12 s, H toggles |
| AI pass completion 62–70 % (real ≈ 80 %), few crosses succeed | Open |
| Handball, keeper 6-second rule, double touch not implemented | Open |
| Ball prediction recompute ≈5 ms CPU every 0.2 s (hidden while GPU-bound) | Open |

**Low**: exit-time leak warnings in tests; 33 MB character GLB; ~2.5 GB process working set (≈280 MB is
the game's own static memory, the rest Vulkan driver/shader caches on a shared-memory iGPU); sunset crowd
still reads mostly in the home colour; career simplifications; no shoot-out stats tab.

## 4. Performance benchmark
`tools/benchmark.ps1` — 1920×1080 window (2027×1080 viewport reported), seed 27, AI vs AI 11v11 with
detailed players, English stadium at night, 60 s measured after 12 s warm-up, V-Sync off.

| Preset | Before avg fps | After avg fps | After p50 / p95 / p99 ms | After 1 % low | GPU ms | VRAM |
|---|---|---|---|---|---|---|
| Low | 132* | 85 | 11.3 / 16.4 / 18.9 | 53 | 11.0 | 533 MB |
| Medium | 95* | 79 | 11.9 / 19.0 / 21.4 | 47 | 12.1 | 570 MB |
| High | 54–69 | 67–74 | 14.8 / 19.7 / 22.7 | 44 | 14.2 | 686 MB |
| Ultra | 56* | 50 | 19.3 / 26.8 / 30.3 | 33 | 19.4 | 831 MB |

\* The before and after sweeps ran at different times while the machine owner was playing a film: GPU times
for the *unchanged* Low preset differ (6.5 ms vs 11.0 ms), so cross-session numbers are only comparable
roughly. Back-to-back A/B runs on the same session are the reliable comparison:
High before **54.1 fps / GPU 17.5 ms / p95 25.2 ms** → after **74.2 fps / GPU 12.7 ms / p95 17.7 ms**.

- **Bottleneck:** GPU-bound on every preset (render CPU 1.5–2.7 ms, simulation ≈1–3 ms per tick).
- **60 fps at 1080p:** achieved as an average on Low, Medium and High, but **not as a locked 60** on this
  integrated GPU — High's p95 frame is ~18–20 ms. For a steady 60 use Medium, or High with render scale 77 %
  and the 60 fps limit. Ultra is for discrete GPUs.
- **Spikes:** one-off multi-second frames appear the first time a preset runs (shader pipeline compilation,
  cached afterwards); 0–10 frames over 33 ms per minute after warm-up.
- **Memory:** static memory peak ≈ 274 MB; VRAM 533–831 MB; process working set ≈ 2.5 GB.

## 5. Comparison with the previous build
| Metric | Before | After |
|---|---|---|
| Unit tests | 100 / 100 | all pass (5 new audit tests) |
| Keeper save rate, unit-test shooting session | 86 % | 78 % |
| Seeded AI runs (3 × 10 sim-min) goals | 0 | 4 |
| Full 90-minute AI matches (6 seeds) | — | 0–2 goals per team, 2–8 shots per team |
| Lowest outfield stamina in a 45-min half trace | 0.07 (one player ran himself out) | 0.34; a substitute starts at a higher ceiling than the players he replaces (unit test) |
| High preset, back-to-back A/B | 54 fps, GPU 17.5 ms | 74 fps, GPU 12.7 ms |
| Night broadcast shot | black stand shadow band | evenly floodlit |

## 6. What needs people, assets or tools we do not have
- A playtest session (keyboard and gamepad) to tune responsiveness, difficulty, keeper and audio.
- Better character art: higher-resolution face textures, strand/card hair, facial rigs, motion-capture
  football actions (CC0 sources found so far cover only locomotion).
- Recorded audio (crowd, ball, commentary) under a free licence, or a human voice actor.
- A discrete-GPU machine to validate Ultra and the High preset's headroom.

## 7. Before / after screenshots
1920×1080 captures in `docs/screenshots/before/` (build `d20607b`) and `docs/screenshots/after/` (this build):
`match_broadcast` (English stadium, night: controls panel no longer covers the pitch, no black stand shadow),
`match_closeup` (German stadium, sunset player cam: softer grade), `face` (beard bands removed, moustache and
goatee placed), `body`, `match_day`, `menu`; `match_sunset_broadcast` is new. Match frames differ in content
between builds because the AI changed; the camera set-up and seed are the same.
