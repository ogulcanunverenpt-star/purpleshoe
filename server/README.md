# PurpleShoe Docker deployment

The Compose stack runs Traefik, the Node server and PostgreSQL. From this directory run:

```sh
docker compose up --build
```

Before starting:

- Copy `.env.example` to `.env` and configure `SERVER_IP` (the publicly reachable game-server IP),
  `AES_KEY`, `JWT_SECRET`, `SESSION_SECRET`, `POSTGRES_PASSWORD`, `ADMIN_USER`, and `ADMIN_PASS`.
  `AES_KEY` must be 32 bytes encoded as 64 hexadecimal characters. Set `ACME_EMAIL` for
  Let's Encrypt notifications.
- Point your domain to this host, replace `example.com` in `traefik-routes.yml` with that domain,
  and allow TCP ports 80 and 443 to reach Traefik. Let's Encrypt uses HTTP-01 on port 80.
- Allow TCP ports 12810-12849 and 12882-12900 for direct game-room connections. These ports use
  unencrypted WebSockets. The web client uses same-origin `/game/<port>` WebSocket proxying;
  HTTPS through Traefik protects those browser connections.
- Keep the Linux executable, its matching PCK, and the matching TwoVoIP Linux `.so` in
  `purpleshoelinux`. The export must include
  the room readiness and managed-room peer-monitoring protocols expected by the room manager.
  The open world starts before the web server and is restarted if it exits. Other shared and
  portal rooms start on demand and stop after two minutes without connected peers.
  If the export lacks peer monitoring, an explicit warning is logged and idle shutdown is disabled
  for that room rather than disconnecting players.
  Compose sets `VOIP_3D_EXE` to the bundled Linux executable. Outside Compose, set
  `VOIP_3D_EXE` explicitly to use an exported game; otherwise `GODOT_PATH` (or `godot` on
  PATH) runs the adjacent `voip-3d` project.
- Place the Godot web export in `web-client`. Both export directories are local-only and are not
  included in Git; supply the matching builds before running Docker Compose.
- Enable **Extensions Support** in the Godot Web export preset. If the project has no local
  `export_presets.cfg`, copy `../voip-3d/web_export_presets.cfg.example` to
  `../voip-3d/export_presets.cfg`. Do not overwrite existing presets: enable the option in their
  Web preset instead. Deploy the complete
  export together, including `index.side.wasm` and the generated `libtwovoip.web.*.wasm`; mixing
  these with an older `index.js` or `index.wasm` will prevent the game from loading.

The web game is available at `https://<your-domain>/` and the management panel at
`https://<your-domain>/admin` once the certificate has been issued. Node also publishes HTTP port
3000 directly as requested. Connections to port 3000 are **not encrypted** and can expose login
credentials and tokens; use HTTPS for real accounts. Browser microphone and other secure-context
features may not work over direct HTTP.

Existing game clients may need their API URL changed or a new build. PostgreSQL is not published to
the host. The legacy TCP agent and MediaMTX ports are not published or started.

PostgreSQL 19 uses a new `postgres19_data` volume and starts with an empty database. Existing
PostgreSQL 16 volumes and `data.db` are not imported or deleted. Migrate data separately if needed;
never mount an old PostgreSQL data directory directly into a new major version.

The Traefik certificate store persists in `traefik_acme`. Protect the Docker host and its volumes:
the certificate store and `.env` contain private keys or credentials.
