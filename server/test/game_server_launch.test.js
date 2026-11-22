'use strict';

const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const { EventEmitter } = require('node:events');
const http = require('node:http');
const net = require('node:net');
const path = require('node:path');
const { PassThrough } = require('node:stream');
const test = require('node:test');
const { gameServerLaunch, ensurePortAvailable, waitForGameServer, sharedRoomHost, monitorIdleRoom } = require('../game_server_launch');

test('configured exported executable is used and missing exports fail explicitly', () => {
  const original = process.env.VOIP_3D_EXE;
  try {
    process.env.VOIP_3D_EXE = process.execPath;
    assert.deepEqual(gameServerLaunch(), {
      command: process.execPath,
      prefixArgs: ['--headless', '--'],
      cwd: path.dirname(process.execPath)
    });
    process.env.VOIP_3D_EXE = path.join(path.dirname(process.execPath), 'nonexistent-game-executable');
    assert.throws(() => gameServerLaunch(), /VOIP_3D_EXE does not exist/);
  } finally {
    if (original === undefined) delete process.env.VOIP_3D_EXE;
    else process.env.VOIP_3D_EXE = original;
  }
});

test('without an executable override the configured Godot runs the project', () => {
  const originalExe = process.env.VOIP_3D_EXE;
  const originalGodot = process.env.GODOT_PATH;
  try {
    delete process.env.VOIP_3D_EXE;
    process.env.GODOT_PATH = 'test-godot';
    assert.deepEqual(gameServerLaunch(), {
      command: 'test-godot',
      prefixArgs: ['--headless', '--path', path.resolve(__dirname, '..', '..', 'voip-3d'), '--'],
      cwd: path.resolve(__dirname, '..', '..', 'voip-3d')
    });
  } finally {
    if (originalExe === undefined) delete process.env.VOIP_3D_EXE;
    else process.env.VOIP_3D_EXE = originalExe;
    if (originalGodot === undefined) delete process.env.GODOT_PATH;
    else process.env.GODOT_PATH = originalGodot;
  }
});

test('shared rooms use the API request host unless explicitly configured', () => {
  assert.equal(sharedRoomHost('', '192.0.2.1'), '192.0.2.1');
  assert.equal(sharedRoomHost(undefined, 'localhost'), 'localhost');
  assert.equal(sharedRoomHost('game.example.test', '192.0.2.1'), 'game.example.test');
  assert.throws(() => sharedRoomHost('', ''), /Cannot determine an address/);
});

function fakeChild() {
  const child = new EventEmitter();
  child.stdout = new PassThrough();
  return child;
}

test('a listening port cannot be reserved', async () => {
  const server = net.createServer();
  await new Promise(resolve => server.listen(0, '0.0.0.0', resolve));
  try {
    await assert.rejects(ensurePortAvailable(server.address().port), { code: 'EADDRINUSE' });
  } finally {
    await new Promise(resolve => server.close(resolve));
  }
});

test('readiness waits for the correct marker and a working WebSocket handshake', async () => {
  const server = http.createServer();
  server.on('upgrade', (request, socket) => {
    const accept = crypto.createHash('sha1')
      .update(request.headers['sec-websocket-key'] + '258EAFA5-E914-47DA-95CA-C5AB0DC85B11')
      .digest('base64');
    setTimeout(() => {
      if (!socket.destroyed) socket.end(
        `HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: ${accept}\r\n\r\n`
      );
    }, 150);
  });
  await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
  try {
    const port = server.address().port;
    const child = fakeChild();
    const ready = waitForGameServer(child, port);
    child.stdout.write(`ROOM_SERVER_READY ${port + 1}\n`);
    child.emit('exit', 1, null);
    await assert.rejects(ready, /exited before readiness/);

    const healthy = fakeChild();
    const healthyReady = waitForGameServer(healthy, port);
    let settled = false;
    healthyReady.then(() => { settled = true; });
    healthy.stdout.write(`ROOM_SERVER_READY ${port}\n`);
    await new Promise(resolve => setTimeout(resolve, 50));
    assert.equal(settled, false);
    await healthyReady;
  } finally {
    await new Promise(resolve => server.close(resolve));
  }
});

test('readiness times out if the WebSocket handshake stalls', async () => {
  const server = net.createServer();
  server.on('connection', socket => {
    socket.on('error', () => {});
    socket.resume();
  });
  await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
  try {
    const port = server.address().port;
    const child = fakeChild();
    const ready = waitForGameServer(child, port, 150);
    child.stdout.write(`ROOM_SERVER_READY ${port}\n`);
    await assert.rejects(ready, /did not become ready/);
  } finally {
    await new Promise(resolve => server.close(resolve));
  }
});

test('spawn errors are propagated', async () => {
  const child = fakeChild();
  const ready = waitForGameServer(child, 12345);
  child.emit('error', new Error('spawn failed'));
  await assert.rejects(ready, /spawn failed/);
});

test('managed room stays alive while occupied and stops after the last peer leaves', async () => {
  const child = fakeChild();
  child.exitCode = null;
  child.signalCode = null;
  let killed = false;
  child.kill = () => {
    killed = true;
    setImmediate(() => child.emit('exit', 0, null));
    return true;
  };
  monitorIdleRoom(child, 'test', { idleMs: 50, checkMs: 10, warningMs: 1000 });
  child.stdout.write('ROOM_PEER_MONITOR_READY\nROOM_PEER_CONNECTED 42\n');
  await new Promise(resolve => setTimeout(resolve, 120));
  assert.equal(killed, false);
  child.stdout.write('ROOM_PEER_DISCONNECTED 42\n');
  await new Promise(resolve => setTimeout(resolve, 120));
  assert.equal(killed, true);
});

test('rooms without peer monitoring are not stopped', async () => {
  const child = fakeChild();
  child.exitCode = null;
  child.signalCode = null;
  let killed = false;
  child.kill = () => { killed = true; return true; };
  monitorIdleRoom(child, 'legacy', { idleMs: 30, checkMs: 10, warningMs: 1000 });
  await new Promise(resolve => setTimeout(resolve, 80));
  assert.equal(killed, false);
  child.emit('exit', 0, null);
});
