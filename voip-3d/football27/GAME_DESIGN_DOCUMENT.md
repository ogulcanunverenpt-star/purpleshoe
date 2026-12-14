# FOOTBALL 27 — Game Design Document

Status legend: ✅ implemented & tested · 🟡 partial · ⬜ planned

## 1. Vision
A realistic, readable, offline 3D football simulation with its **own identity**:
"The beautiful game, engineered." Physical authenticity of the ball and players
(simulation games), football intelligence in positioning and decisions (tactical
games), and pick-up-and-play controls and short sessions (mobile-style accessibility).

Pillars
1. **The ball is real.** Every pass, shot, bounce and curl comes from one physical model
   (drag, Magnus spin, grass bounce, rolling resistance). No scripted trajectories.
2. **Attributes matter.** Pace, control, passing, finishing, curve, tackling and goalkeeping
   change outcomes measurably (unit-tested).
3. **Readable presentation.** Broadcast framing, a clean HUD, clear feedback for every action.
4. **Respect the player.** Honest difficulty, no pay-to-win, fully offline, fast menus.

## 2. Identity
- Name **FOOTBALL 27**; palette midnight navy `#0B1020`, electric lime `#C6FF3D`, cyan `#24E0FF`.
- Typography: system Bahnschrift / Segoe UI (no bundled fonts).
- All clubs, players and the "FOOTBALL 27 Arena" are fictional and generated.
  Initial clubs: **FC Meridian** (red/white) and **Harbourside Rovers** (blue).

## 3. Modes
| Mode | Status | Description |
|---|---|---|
| Training Ground (free play) | ✅ | Striker + AI teammate vs AI keeper; stats; player switching; ball reset |
| Shooting Challenge | ✅ | 60 s, random spots 17–28 m, top corner = 2 pts, saved personal best |
| 1v1 Attack | ✅ | 10 attempts vs pressing defender + keeper, saved personal best |
| Exhibition match | ✅ | 11 v 11 or 5-a-side vs AI (or watch AI vs AI); 6 fictional clubs, 4-3-3 / 4-4-2, length 4–90 min; full laws below |
| Set-piece training | ⬜ | later (set pieces themselves are in matches) |
| Season / career | ⬜ | Phase 6 |

## 4. Controls (keyboard + Xbox-style pad) ✅
| Action | Keyboard | Pad |
|---|---|---|
| Move (camera-relative) | WASD / arrows | Left stick |
| Sprint | Shift | RT |
| Pass (hold for power) | J | A |
| Shoot (hold) / tackle without ball | K | B |
| Through ball | L | Y |
| Lofted pass / cross (from wide, final third) / slide tackle without ball | I | X |
| Chip shot | O | RS click |
| Walk / jockey | Ctrl | LS click |
| Slide tackle | C | — |
| Finesse (curled) shot | U | RB |
| Knock-on (push ball into space) | Space | LT |
| Standing tackle | E | — |
| Switch player | Q | LB |
| Camera toggle | V | Back |
| Reset ball (free play) | R | D-pad up |
| Controls panel | H | D-pad down |
| Pause | Esc / P | Start |

All of the above are rebindable (Controls → Customise, or Pause → Controls), keyboard and pad,
with conflicts swapped automatically. Near a dropping ball, any kick input becomes a header or
volley.

Match laws implemented: kick-off, goals, throw-ins, corners, goal kicks, direct/indirect free
kicks (wall 9.15 m), penalties, offside, fouls (careless/reckless/excessive), advantage, yellow,
second yellow, red (DOGSO), half-time with change of ends, stoppage time, full-time.
Not yet: handball, back-pass, keeper 6-second rule, substitutions, injuries, extra time.

Kick input model: press → power meter fills over 0.95 s → release strikes. Requests are
buffered for 0.45 s so first-time shots and passes work as the ball arrives. Aim is the
movement direction; with no input, passes go to the best teammate in front and shots go to
the larger gap beside the keeper.

## 5. Gameplay systems
### 5.1 Ball ✅
- Mass 0.43 kg, radius 0.11 m. Drag with drag crisis (Cd 0.40 → 0.23 between 9–14 m/s).
- Magnus lift `a = K(ω × v)`, lift coefficient capped at 0.35; spin decays in flight.
- Grass bounce: restitution 0.72 → 0.45 with impact speed; friction impulse couples spin.
- Sliding → rolling transition (thin-shell inertia), rolling resistance (FIFA-like roll distances).
- Goal frame collisions (posts / bar, lively), nets absorb energy, advertising boards rebound.

### 5.2 Players ✅ / 🟡
- Speed 6.8–9.5 m/s from Pace; acceleration from Acceleration; turn-rate falls with speed;
  sharp turns at speed brake first (momentum). Stamina drains when sprinting, recovers jogging.
- Close control: touch frequency, lead distance and touch error depend on Dribbling and sprint.
- First touch: trap speed limit from Ball Control; heavier error for faster balls.
- Kicks: wind-up → contact (only if the ball is in reach) → follow-through.
- Execution error from skill, power, running speed, body angle, ball height, pressure.
  Overhit shots (power > 88 %) tend to rise.
- Standing tackle with timing window; success from Tackling vs Dribbling, ball exposure,
  strength and angle (from behind is penalised). Failed tackle = stumble.
- 🟡 Headers, volleys as a distinct technique, shielding, skill moves, slide tackles — planned.

### 5.3 AI ✅ / 🟡
- **Goalkeeper:** angle play on the ball–goal line, depth by distance and positioning attribute;
  reacts after his reaction time; predicts the ball with the real physics; sets, shuffles or
  dives (reach from Diving); catch vs parry from Handling and ball speed; rushes 1v1s;
  claims loose balls in his box; distributes by throw/roll or clearance.
- **Support teammate:** offers a forward/diagonal angle, runs onto passes, shoots when in range
  with a clear lane, otherwise picks the best pass (feet or through ball).
- **Defender:** goal-side jockeying at a stand-off distance, engages and tackles (more likely
  after a heavy touch), intercepts loose balls, clears.
- 🟡 Team shape (Formation) exists and is tested but not yet driving 22 players.

### 5.4 Rules ✅ / ⬜
- ✅ Goal (whole ball over the line between posts, under bar), out of play, penalty area.
- ⬜ Offside, fouls/cards, restarts (throw-in, corner, goal kick), match clock/halves.

## 6. Presentation
- ✅ Procedural stadium: striped pitch with all IFAB markings, wear, goals with diamond nets,
  animated LED boards, four stands with animated painted crowd that celebrates goals,
  roofs, floodlight towers, corner flags, sky, shadows, SSAO, glow.
- ✅ Cameras: Broadcast (three distances) and Pro (behind player); goal shake.
- ✅ HUD: drill card, stats, timer, announcements, toasts, player card + stamina, power meter,
  radar, controls panel. Main menu over a live 3D scene, settings, pause, results screens.
- ✅ Procedural audio: kicks, bounces, post, net, whistle, crowd bed, cheer, groan, UI.
- 🟡 Player models are procedural primitive humanoids with procedural animation — readable but
  far from AAA. Planned: rigged CC0 humanoid + motion library, face variety, kit textures.
- ⬜ Commentary, replays, weather, night lighting.

## 7. Difficulty
Amateur / Professional / World Class scale the keeper (reaction, reach, handling) and the
defender's aggression. Planned: AI decision quality and positional discipline per level.

## 8. Success criteria for Phase 1 (met)
Runnable Windows project; playable training ground with physics ball, controllable player,
AI teammate/keeper/defender, three real drills, menus and settings; automated tests; docs.
