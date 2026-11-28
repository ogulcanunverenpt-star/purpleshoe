'use strict';

const fs = require('node:fs');
const crypto = require('node:crypto');
const http = require('node:http');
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
    let request;
    let retryTimer;
    let lastError;
    const timer = setTimeout(() => finish(new Error(
      `Game server on port ${port} did not become ready${lastError ? `: ${lastError.message}` : '.'}`
    )), timeoutMs);
    function finish(error) {
      if (finished) return;
      finished = true;
      clearTimeout(timer);
      clearTimeout(retryTimer);
      if (request) request.destroy();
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
    function retry(error) {
      if (finished || retryTimer) return;
      lastError = error;
      request = null;
      retryTimer = setTimeout(() => {
        retryTimer = null;
        probe();
      }, 250);
    }
    function probe() {
      if (finished) return;
      const key = crypto.randomBytes(16).toString('base64');
      const accept = crypto.createHash('sha1')
        .update(key + '258EAFA5-E914-47DA-95CA-C5AB0DC85B11').digest('base64');
      request = http.request({
        host: '127.0.0.1', port, path: '/',
        headers: {
          Connection: 'Upgrade', Upgrade: 'websocket',
          'Sec-WebSocket-Key': key, 'Sec-WebSocket-Version': '13'
        }
      });
      request.once('upgrade', (response, socket) => {
        socket.destroy();
        request = null;
        if (response.statusCode !== 101 || response.headers['sec-websocket-accept'] !== accept) {
          retry(new Error('Invalid WebSocket upgrade response.'));
          return;
        }
        finish();
      });
      request.once('response', (response) => {
        response.resume();
        retry(new Error(`WebSocket upgrade returned HTTP ${response.statusCode}.`));
      });
      request.once('error', retry);
      request.end();
    }
    function onData(data) {
      if (checking) return;
      output = (output + data.toString()).slice(-8192);
      if (!output.split(/\r?\n/).some(line => line.trim() === `ROOM_SERVER_READY ${port}`)) return;
      checking = true;
      probe();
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
  const exportedGame = "/home/ogulcan/Desktop/purplecutable/voip-3d.x86_64";//process.env.VOIP_3D_EXE;
  if (exportedGame) {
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
