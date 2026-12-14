# FOOTBALL 27 — Install, Launch, Controls and Graphics Guide

## 1. Requirements
- Windows 10/11, 64-bit, a Vulkan 1.3 GPU (tested on Intel Arc 140V integrated graphics).
- About 250 MB of disk space for the built game (more for the source project).
- Keyboard, or an Xbox / PlayStation-style gamepad.
- Offline: no account or internet connection needed.

## 2. Install and launch

### Option A: the built game (recommended for playing)
1. Build it once from the project folder (≈2 minutes; it uses the Godot runtime already installed):
   ```powershell
   .\tools\build_windows.ps1 -Zip
   ```
2. Open `build\FOOTBALL27\` and double-click **FOOTBALL27.exe**, or copy that folder (or
   `build\FOOTBALL27_windows.zip`) to any Windows PC and run it there. Keep `FOOTBALL27.exe` and
   `FOOTBALL27.pck` together.

`FOOTBALL27.exe` is the unmodified, MIT-licensed Godot 4.7.2 runtime; the game itself is in `FOOTBALL27.pck`.

### Option B: run from source
1. Install Godot 4.7.2 stable (standard build) to `%LOCALAPPDATA%\Programs\Godot\`.
2. From the project folder:
   ```powershell
   & "$env:LOCALAPPDATA\Programs\Godot\Godot_v4.7.2-stable_win64.exe" --path .
   ```
   The first launch imports assets (about a minute).

### Saves and settings
Settings, records, tournaments, careers, custom clubs and highlights are stored in
`%APPDATA%\Godot\app_userdata\FOOTBALL 27\`. Each mode has an autosave plus three manual slots; every
save keeps a checksum and a backup and restores the backup automatically if a file is damaged.

## 3. Controls
Every action can be remapped in **Settings → Controls** (keyboard and gamepad separately). Press **H** in
a match or drill to show this list on screen; it hides itself after 12 seconds.

| Action | Keyboard | Gamepad (Xbox / PlayStation) |
|---|---|---|
| Move | W A S D or arrow keys | Left stick |
| Sprint | Shift | RT / R2 |
| Walk / jockey | Ctrl | Left-stick click / L3 |
| Short pass (hold for power) | J | A / ✕ |
| Shoot (hold for power) · tackle when defending | K | B / ○ |
| Through ball | L | Y / △ |
| Lob pass · cross · slide tackle when defending | I | X / □ |
| Finesse (curled) shot | U | RB / R1 |
| Chip shot | O | Right-stick click / R3 |
| Knock-on (push the ball ahead) | Space | LT / L2 |
| Standing tackle | E | — (B / ○ when defending) |
| Slide tackle | C | — (X / □ when defending) |
| Switch player | Q | LB / L1 |
| Change camera | V | View / Share |
| Reset ball (training) | R | D-pad up |
| Controls panel | H | D-pad down |
| Pause (substitutions, settings, quit) | Esc or P | Menu / Options |

**Penalty shoot-outs:** as the taker, aim with the stick/keys and hold shoot for power; as the keeper,
hold a direction and press pass, shoot, finesse or lob to dive that way (finesse or lob = a high dive;
no direction = stay central).
**Replays and cut-scenes:** press any key or pad button to skip.

## 4. Graphics settings guide
Open **Settings → Display & graphics**. All options apply immediately and are saved.

| Setting | Options | What it does / cost |
|---|---|---|
| Quality preset | Low · Medium · High · Ultra | See the table below |
| Display mode | Windowed · Borderless fullscreen · Exclusive fullscreen | Exclusive fullscreen gives the lowest latency |
| Resolution (windowed) | 1280×720 · 1600×900 · 1920×1080 · 2560×1440 | Window size |
| Render scale | 50 % · 67 % · 77 % · 100 % | Renders the 3D view at a lower resolution and upscales with AMD FSR 1. The biggest single performance lever; the UI stays sharp |
| Frame-rate limit | Unlimited · 30 · 60 · 120 · 144 | Caps fps to save power/heat; 60 gives the most even pacing on a 60 Hz screen |
| V-Sync | On / Off | On removes tearing but adds a little latency |
| Player models | Simple · Detailed | Detailed = full characters; Simple = lightweight bodies for weak GPUs |

| Preset | Shadows | Ambient occlusion | Anti-aliasing | Crowd / stadium | Measured avg fps* |
|---|---|---|---|---|---|
| Low | off | off | FXAA | painted crowd, no seats, no glow | 85 |
| Medium | 4 cascades, 90 m | off | FXAA | 3D crowd cards, glow | 79 |
| High (default) | 4 cascades, 110 m | half-res, low quality | MSAA 2× + FXAA | + individual seats, volumetric fog in fog weather | 67–74 |
| Ultra | 4 cascades, 170 m | full quality + SSIL | MSAA 4× | everything, most rain particles | 50 |

\* 11v11 at 1920×1080 on an Intel Arc 140V integrated GPU, V-Sync off (`tools/benchmark.ps1`, see
`AUDIT_REPORT.md`). On that GPU, **Medium** or **High with 77 % render scale and the 60 fps limit** gives the
steadiest 60 fps. A mid-range discrete GPU should run High or Ultra at 60 fps.

Other options: **Camera** (eight modes, height and distance); **Accessibility** (text size,
colour-blind team markers, reduce motion, camera shake); **Gameplay** (difficulty, match length,
auto-switch, replays, cut-scenes, commentary as captions or Windows text-to-speech).

## 5. Troubleshooting
- **Black window or crash at start:** update the GPU driver (Vulkan 1.3 is required).
- **Low frame rate:** lower Render scale first, then the Quality preset; close other GPU-heavy programs
  (video playback shares an integrated GPU).
- **Short stutter the first time a stadium or preset is used:** Godot compiles shaders once and caches them.
- **Reset settings:** delete `settings.cfg` in the save folder above.
