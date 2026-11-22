'use strict';

const fs = require('node:fs');
const net = require('node:net');
const path = require('node:path');
const readline = require('node:readline');

function sharedRoomHost(configuredHost, requestHost) {
  const host = String(configuredHost || '').trim() || String(requestHost || '').trim();
  if (!host) throw new Error('Cannot determine an address for the shared game room.');
  return host;
}

function ensurePortAvailable(port) {
  return new Promise((resolve, reject) => {
    const probe = net.createServer();
    probe.once('error', reject);
    probe.listen({ host: '0.0.0.0', port, exclusive: true }, () => probe.close(resolve));
  });
}

function waitForGameServer(child, port, timeoutMs = 30000) {
  return new Promise((resolve, reject) => {
    let output = '';
    let checking = false;
    let finished = false;
    let socket;
    const timer = setTimeout(() => finish(new Error(`Game server on port ${port} did not become ready.`)), timeoutMs);
    function finish(error) {
      if (finished) return;
      finished = true;
      clearTimeout(timer);
      if (socket) socket.destroy();
      child.stdout.off('data', onData);
      child.off('error', onError);
      child.off('exit', onExit);
      if (error) reject(error);
      else resolve();
    }
    function onError(error) { finish(error); }
    function onExit(code, signal) {
      finish(new Error(`Game server on port ${port} exited before readiness (${code === null ? signal : code}).`));
    }
    function onData(data) {
      if (checking) return;
      output = (output + data.toString()).slice(-8192);
      if (!output.split(/\r?\n/).some(line => line.trim() === `ROOM_SERVER_READY ${port}`)) return;
      checking = true;
      socket = net.createConnection({ host: '127.0.0.1', port });
      socket.once('connect', () => finish());
      socket.once('error', error => finish(error));
    }
    child.stdout.on('data', onData);
    child.once('error', onError);
    child.once('exit', onExit);
  });
}

function monitorIdleRoom(child, label, options = {}) {
  const idleMs = options.idleMs ?? 120000;
  const checkMs = options.checkMs ?? 10000;
  const warningMs = options.warningMs ?? 30000;
  const peers = new Set();
  let deadline = Date.now() + idleMs;
  let ready = false;
  let stopping = null;
  const lines = readline.createInterface({ input: child.stdout, crlfDelay: Infinity });
  lines.on('line', (line) => {
    if (line === 'ROOM_PEER_MONITOR_READY') {
      ready = true;
      return;
    }
    const event = /^ROOM_PEER_(CONNECTED|DISCONNECTED) (\d+)$/.exec(line);
    if (!event) return;
    if (event[1] === 'CONNECTED') peers.add(event[2]);
    else {
      peers.delete(event[2]);
      if (peers.size === 0) deadline = Date.now() + idleMs;
    }
  });
  const warning = setTimeout(() => {
    if (!ready) console.warn(`[RoomManager] ${label} lacks peer monitoring; idle shutdown is disabled.`);
  }, warningMs);
  warning.unref();
  const check = setInterval(() => {
    if (!ready || peers.size !== 0 || stopping || Date.now() < deadline ||
        child.exitCode !== null || child.signalCode !== null) return;
    console.log(`[RoomManager] Stopping idle room ${label}.`);
    let onExit;
    stopping = new Promise((resolve) => {
      onExit = resolve;
      child.once('exit', onExit);
    });
    if (!child.kill()) {
      child.off('exit', onExit);
      stopping = null;
      console.error(`[RoomManager] Could not stop idle room ${label}.`);
    }
  }, checkMs);
  check.unref();
  const cleanup = () => {
    clearTimeout(warning);
    clearInterval(check);
    lines.close();
  };
  child.once('exit', cleanup);
  child.once('error', cleanup);
  return {
    renew() { deadline = Date.now() + idleMs; },
    get stopping() { return stopping; }
  };
}

function gameServerLaunch() {
  const projectDir = path.resolve(__dirname, '..', 'voip-3d');
  const exportedGame = process.env.VOIP_3D_EXE || "C:\\Users\\osman\\Favorites\\voip-3d.exe";
  if (process.env.VOIP_3D_EXE || fs.existsSync(exportedGame)) {
    if (!fs.existsSync(exportedGame)) {
      throw new Error(`VOIP_3D_EXE does not exist: ${exportedGame}`);
    }
    return { command: exportedGame, prefixArgs: ['--headless', '--'], cwd: path.dirname(exportedGame) };
  }

  const configPath = path.join(__dirname, 'godot-path.local.json');
  const config = fs.existsSync(configPath) ? JSON.parse(fs.readFileSync(configPath, 'utf8').replace(/^\uFEFF/, '')) : {};
  const command = process.env.GODOT_PATH || config.godotPath || 'godot';
  return { command, prefixArgs: ['--headless', '--path', projectDir, '--'], cwd: projectDir };
}

module.exports = { gameServerLaunch, ensurePortAvailable, waitForGameServer, sharedRoomHost, monitorIdleRoom };
