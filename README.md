# PurpleShoe

PurpleShoe is a multiplayer football game with a connected open-world social hub. Explore a
continuous world, meet other players, and enter football activities through in-world portals.

## Game overview

The main game is in [`voip-3d/`](./voip-3d/), a Godot 4 project. Its default entry point is the
account and lobby flow in `lobby.tscn`.

- **11-a-side football:** Each side has ten field players and a goalkeeper. A human player controls
  their selected player while the remaining teammates are controlled by the game's football AI.
  The match portal plays against the ROBOT team; lobby match invitations let two players control
  the HUMAN and ROBOT teams against each other.
- **Free kicks:** A two-player mode focused on aiming, shooting, goalkeeping, and competing to the
  target score.
- **Open-world exploration:** Walk or drive between the city, countryside, and old town; discover
  districts and pursue the Grand Tour goal of reaching the old-town plaza.
- **Social play:** Meet other players, use spatial voice chat, send messages, and join football
  matches or voice-chat rooms through portals and invitations.

The game does not play background music; sound effects and ambient sounds remain enabled.

## RL academy training

The optional PyTorch trainer can run short situations inspired by
[Google Research Football's academy scenarios](https://github.com/google-research/football/tree/master/gfootball/scenarios)
using PurpleShoe's own match physics. `empty_goal`, `run_to_score_with_keeper`,
`pass_and_shoot_with_keeper`, and `3_vs_1_with_keeper` select progressively
more involved situations with fixed starting positions. The nearest attacker is controlled by one policy;
other active players use the existing scripted AI. Each episode ends on a goal,
opponent possession, stoppage, or after 20 seconds of simulated play.

Install the existing `rl/requirements.txt` dependencies in a Python environment,
then run, for example:

```powershell
python rl\train.py --godot "C:\path\to\Godot_console.exe" --scenario empty_goal --iterations 20
```

Train the other scenarios using the same `--checkpoints` directory to continue
from the latest checkpoint. The trainer reports the number of goals, turnovers,
stoppages, and timeouts in each iteration. Omit `--scenario` to retain full-match training.
Checkpoints default to `rl/checkpoints`; training takes repeated episodes and a
checkpoint is not evidence that the policy has mastered a skill. These are
adaptations, not Google-trained weights. Goalkeeper learning remains disabled
for academy training.

## Live match RL

On Windows, run `npm.cmd start` in `server`, then open `start script-rl.bat` from the project
root and select Script AI or RL. The selection applies to new matches hosted on this computer
under the same Windows account, including portal and invited matches; running matches keep their
current AI. `start-rl.bat` selects RL directly. Both launchers open the game without reserving
a game-room port. In RL mode, the launcher starts or reuses the local trainer. Portal,
direct-hosted, and invited 11-a-side matches connect from the
match server to the trainer at `127.0.0.1:7777`. Humans retain control of their selected
players; the policy controls the other players on both teams and learns during matches.
Free-kick and social modes are unchanged.

Keep the trainer window open. If the trainer is unavailable or disconnects, an error is
logged and the affected players use scripted AI. The server and trainer must run on the
same machine unless `RL_TRAINER_HOST` is set on the game server; `RL_TRAINER_PORT` changes
the port on both the server and trainer. If room servers use an exported game rather than
the source project, rebuild and deploy its executable and matching PCK after game changes.
The trainer loads `rl/checkpoints/latest.pt` when available; without a checkpoint it starts
with untrained weights. Learning takes time and does not guarantee strong play.

To check the academy bridge against headless Godot, set `GODOT_BIN` to the Godot
console executable and run `python rl\academy_test.py`.

## Screenshots

### Login

![PurpleShoe login screen](./screenshots/login.png)

### Character selection

![Character selection with the goalkeeper selected](./screenshots/character-selection.png)

### Game lobby

![Game lobby match invitation setup](./screenshots/game-lobby.png)

### Football match

![HUMAN versus ROBOT football match](./screenshots/football-match.png)

### Free kick

![Free-kick striker facing the goal](./screenshots/free-kick.png)

### Goalkeeper

![Goalkeeper defending a free kick](./screenshots/goalkeeper.png)

### Open world

![Exploring the downtown open world](./screenshots/open-world.png)

### Lamborghini

![Driving the Lamborghini through downtown](./screenshots/lamborghini.png)

## Highlights

- Football movement, dribbling, passing, shooting, tackling, formations, restart situations, and
  AI-controlled teammates and opponents.
- Match and free-kick lobbies, team and role selection, invitations, and online presence.
- A streamed open world with multiple districts, ambient traffic, pedestrians, NPCs, vehicles,
  changing time and weather, and local discovery saves.
- Matrix-based messaging and voice-chat integration, including a responsive web client.
- WebSocket networking for browser-compatible play and UDP/ENet for desktop and Android builds.

## Technology stack

| Area | Technology |
| --- | --- |
| Game client | Godot 4.7, GDScript, Godot MultiplayerAPI |
| Real-time game networking | WebSocket or UDP/ENet |
| Messaging and identity | Matrix; `matrix-js-sdk` in the web client |
| Web messaging client | Vanilla JavaScript, Vite |
| Bundled service source | Node.js, Express, Socket.IO, PostgreSQL/SQLite libraries |
| World and asset utilities | Python |

The game project and bundled services have separate responsibilities and setup requirements. The
`server/` directory runs the account API and manages game rooms as well as a legacy firewall-agent
and log-management service. The install script prepares the game and server dependencies but does
not start the Node service. Server credentials and local environment settings are intentionally not
included; configure services from their supplied example files before deploying them.

## Requirements

- Windows with PowerShell for the included install/check script.
- Godot 4.7 or a compatible Godot 4.7 build. The project is configured for the GL Compatibility
  renderer.
- Node.js 20.19+ or 22.12+ for the Matrix web client (Vite 7); Node.js 18+ for the bundled Node
  service.
- Python 3 only if you need to regenerate open-world data or restore assets.

## Run the game on Windows

### 1. Install and launch the game

Clone the repository and run the installer from its root:

```powershell
git clone https://github.com/ogulcanunverenpt-star/purpleshoe.git
Set-Location .\purpleshoe
.\install.ps1
```

The installer installs missing server dependencies, imports Godot resources, checks the game and
open-world scenes, saves the Godot executable path for the server, and launches the game. It does
not start the Node service.

If Godot is not on `PATH` or in the installer's default Downloads location, pass its executable
explicitly:

```powershell
.\install.ps1 -GodotPath 'C:\Tools\Godot_v4.7.2-stable_win64.exe'
```

Use `.\install.ps1 -Editor` instead to open the project in the Godot editor after the checks.

### 2. Start the server

In a second PowerShell terminal, go to the repository's `server` directory and start the service
before logging in to the game:

```powershell
Set-Location .\server
npm start
```

The service starts the shared game rooms and all portal rooms before accepting API requests. This
starts 19 headless Godot processes and can take time and substantial memory. Wait for the
`Rooms ready` message and for the API to start before logging in. Leave the terminal open while
playing; stop the service with Ctrl+C. If startup reports an occupied port, stop the other service
using that port and retry. The local API uses TCP 3000, the legacy listener uses TCP 8000, and the
game rooms use WebSocket TCP ports 12882–12900. Private rooms use TCP
12810–12849. Port 12806 is for manually hosted games, not the shared open world.

The defaults are for a game client on the same machine. For LAN access set `SERVER_HOST` in
`server/.env` to the server's reachable LAN address, configure the client API URL accordingly, and
allow the required TCP ports through the firewall. `GODOT_PATH` or `VOIP_3D_EXE` can override the
Godot path saved by the installer. If using an export, rebuild it after updating the project so it
includes the room-readiness protocol. Restart the service after changing configuration.

For Android on the same LAN, the debug build's API URL must point to the server's LAN address on
TCP 3000 (not the phone's `127.0.0.1`). The shared open world uses WebSocket TCP 12897; allow both
ports through the firewall. When `SERVER_HOST` is unset, shared-room replies use the API request's
host; set `SERVER_HOST` explicitly to a reachable address for private invitations or deployments
where the API and game servers have different addresses. TCP 8000 is the legacy agent protocol,
not the HTTP API or a WebSocket endpoint. Restart the Node server and export and install a new APK
after updating; an existing APK does not contain client fixes.
The generated `voip-3d/android/` build directory is ignored by Git; install the Android build
template from Godot's **Project > Install Android Build Template** menu before exporting.
Character selection waits for the game server to accept the player before opening the world. If
the connection fails, its address and the error remain visible there for troubleshooting.

In the voice room, hold **Push to Talk (V)** and grant microphone access when prompted; if a
permission prompt appears, release and press the button again after granting it. Approach a portal
to reveal its **E · Enter** button, including **Enter Lobby** at the game-lobby portal.

Windows release exports use the production API by default. To test an export against the local
service, start it from PowerShell with:

```powershell
$env:PURPLESHOE_SERVER_URL = 'http://127.0.0.1:3000'
.\voip-3d.exe
```

Release builds accept HTTPS URLs or HTTP loopback URLs for this override. Rebuild the export after
updating the project; previously exported executables do not include these fixes.

You can also open `voip-3d/project.godot` directly in Godot. To run the open-world scene on its own,
select `voip-3d/openworld/main.tscn`.

### Play a football match

- **Against AI:** Enter the MATCH PORTAL in the world. You control the HUMAN team against ROBOT.
- **Multiplayer:** Enter the GAME LOBBY portal, choose Match, invite a friend and create the room.
  Both players choose opposite HUMAN or ROBOT teams; the match starts when both have joined. Each
  player controls one footballer at a time, with AI controlling the remaining teammates.

## Networking and services

The game can use WebSocket or UDP/ENet transport. Browser clients require WebSocket; browser
deployments served over HTTPS must connect through `wss://`. UDP/ENet is available to desktop and
Android clients. A server listens on one transport at a time.

For manual testing, an open-world multiplayer server can be started from the game project directory
instead of the Node-managed server (do not run both on the same port):

```powershell
godot --headless --path . -- --server --mode overland --transport ws --port 12897
```

For details about shared rooms, portal ports, transport selection, and the web deployment
requirements, see [`voip-3d/openworld/INTEGRATION.md`](./voip-3d/openworld/INTEGRATION.md).

The Matrix web client is in `server/cundai/`. To run its development server:

```powershell
Set-Location .\server\cundai
npm install
npm run dev
```

The client needs a Matrix account and a configured API for the secure in-game session handoff.
Production deployments must use HTTPS. The Node service source is in `server/`; use its
`.env.example` as a starting point and supply your own secrets and service configuration. Do not
commit credentials, database files, uploads, or generated dependencies.

For Docker Compose, set `POSTGRES_PASSWORD`, `AES_KEY`, `JWT_SECRET`, and `SESSION_SECRET` in
`server/.env`. Use separate cryptographically random values; `AES_KEY` must be 32 bytes encoded as
64 hexadecimal characters. The environment file is excluded from Git and Docker build contexts.
Keep the existing AES key when existing encrypted data must remain readable. Changing the password
in `.env` does not change it in an existing PostgreSQL volume: update the database user's password
to match before restarting the application. Previously committed credentials should be rotated.

## Controls

### Football match

| Input | Action |
| --- | --- |
| Arrow keys | Move |
| E | Sprint |
| D | Shoot / tackle |
| Shift + D | Power shot (hold, then release) |
| S | Short pass |
| A | Long pass / sliding tackle |
| W | Through ball |
| Q + W | Lofted through ball |
| C | Mark / control an incoming ball |
| R / T | Curve a shot left / right |
| F + D/S/W/A + arrows | Curve a shot, pass, through ball or cross using the arrow direction |
| Q | Switch player |
| G | Goalkeeper control |

For a pass or shot, use the arrows to choose the direction and hold the action key to adjust its
power; release it to kick. Short passes and through balls are assisted toward a teammate in that
direction. Running with `E` does not interrupt a charged action. On a human-controlled set piece,
aim with the mouse and use the same pass, through-ball, cross or shot keys (or left click to shoot);
release the action key to kick. `Q` switches to the nearest teammate.
With `F`, left/right selects the curve direction and diagonal input produces less curve than a
sideways direction. Free kicks in the attacking half use one defender, or four within 10 metres of
the opposing penalty area; free kicks in the taker's own half have no wall. Goalkeepers can dive
only while the ball is in their own six-yard box.
At corners, eight attacking field players line up in and just outside the penalty area. Attacking-half
free kicks also place players around the penalty area, while all players stay in their own half
until kickoff.
Power shots have a short wind-up and can be interrupted if possession is lost. Mobile players
have separate power-shot and control buttons. The goal camera effect does not slow the match.

### Open world

| Input | Action |
| --- | --- |
| WASD or arrow keys | Move |
| Space | Jump |
| E | Use a nearby portal |
| V | Push to talk |

Touch controls are available on supported mobile screens. Portal and vehicle interactions are
prompted in the world.

## To do

- Improve football match gameplay with FIFA-style pacing and mechanics.
- Improve the free-kick mode's stadium atmosphere and gameplay.

## Project layout

```text
.
├── install.ps1             # Windows import, scene checks, and launch helper
├── server/
│   └── cundai/              # Matrix web messaging client
└── voip-3d/
    ├── lobby.tscn           # Default game entry scene
    ├── football_match_controller.gd
    ├── free_kick_controller.gd
    └── openworld/            # Open-world scenes, data, scripts, and assets
```

## Licensing and third-party assets

This repository contains components and assets with different licensing terms; there is no single
license that covers everything. The Godot project includes an MIT license in
[`voip-3d/LICENSE`](./voip-3d/LICENSE). The EmacArt asset terms in
[`voip-3d/LICENSE.txt`](./voip-3d/LICENSE.txt) allow use in personal and commercial projects but
do not allow reselling or redistributing the assets as standalone files or as an asset pack.

The integrated open-world source and its third-party assets have separate terms. Its upstream
project does not provide a single license covering all included material. Review the applicable
asset and source licenses before redistributing or publishing a build.
