'use strict';

const assert = require('node:assert/strict');
const { spawn } = require('node:child_process');
const crypto = require('node:crypto');
const fs = require('node:fs');
const http = require('node:http');
const net = require('node:net');
const os = require('node:os');
const path = require('node:path');
const test = require('node:test');
const cookieSession = require('cookie-session');
const express = require('express');
const WebSocket = require('ws');

async function unusedPort() {
  const server = net.createServer();
  await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
  const port = server.address().port;
  await new Promise(resolve => server.close(resolve));
  return port;
}

async function waitFor(predicate, message, timeoutMs = 5000) {
  const deadline = Date.now() + timeoutMs;
  while (Date.now() < deadline) {
    const result = predicate();
    if (result) return result;
    await new Promise(resolve => setTimeout(resolve, 20));
  }
  throw new Error(typeof message === 'function' ? message() : message);
}

function cookies(response) {
  return response.headers.getSetCookie().map(value => value.split(';')[0]).join('; ');
}

async function socketClient(port, cookie, origin) {
  const socket = new WebSocket(`ws://127.0.0.1:${port}/socket.io/?EIO=4&transport=websocket`, {
    headers: { ...(cookie ? { Cookie: cookie } : {}), ...(origin ? { Origin: origin } : {}) }
  });
  const messages = [];
  socket.on('message', data => {
    const message = data.toString();
    messages.push(message);
    if (message === '2') socket.send('3');
  });
  await new Promise((resolve, reject) => {
    socket.once('open', resolve);
    socket.once('error', reject);
  });
  await waitFor(() => messages.find(message => message.startsWith('0')), 'Engine.IO handshake timed out');
  socket.send('40');
  return { socket, messages };
}

function sendAgentMessage(socket, key, payload) {
  const iv = crypto.randomBytes(12);
  const cipher = crypto.createCipheriv('aes-256-gcm', Buffer.from(key, 'hex'), iv);
  const plaintext = typeof payload === 'string' ? payload : JSON.stringify(payload);
  const encrypted = Buffer.concat([iv, cipher.update(plaintext), cipher.final(), cipher.getAuthTag()]);
  const header = Buffer.alloc(4);
  header.writeUInt32BE(encrypted.length);
  socket.write(Buffer.concat([header, encrypted]));
}

test('panel sockets require authentication and keep private messages private', { timeout: 30000 }, async t => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'purpleshoe-socket-test-'));
  const serverDir = path.resolve(__dirname, '..');
  for (const file of ['server.js', 'game_server_launch.js', 'game_web_proxy.js', 'matrix_handoff_store.js']) {
    fs.copyFileSync(path.join(serverDir, file), path.join(dir, file));
  }
  fs.cpSync(path.join(serverDir, 'views'), path.join(dir, 'views'), { recursive: true });
  fs.mkdirSync(path.join(dir, 'web-client'));
  fs.writeFileSync(path.join(dir, 'web-client', 'index.html'), '<!doctype html><html><head><title>Game</title></head><body>Game</body></html>');
  for (const file of ['index.js', 'index.pck', 'index.wasm', 'index.png', 'index.icon.png',
    'index.apple-touch-icon.png', 'index.audio.worklet.js', 'index.audio.position.worklet.js']) {
    fs.writeFileSync(path.join(dir, 'web-client', file), 'test');
  }

  const port = await unusedPort();
  const tcpPort = await unusedPort();
  const secret = crypto.randomBytes(32).toString('hex');
  const env = {
    ...process.env,
    NODE_PATH: [path.join(serverDir, 'node_modules'), process.env.NODE_PATH].filter(Boolean).join(path.delimiter),
    NODE_ENV: 'production',
    PORT: String(port),
    TCP_PORT: String(tcpPort),
    AES_KEY: crypto.randomBytes(32).toString('hex'),
    SESSION_SECRET: secret,
    JWT_SECRET: crypto.randomBytes(32).toString('hex'),
    ADMIN_USER: 'testadmin',
    ADMIN_PASS: 'testpassword',
    DATABASE_URL: '',
    POSTGRES_HOST: '',
    SERVER_SHARED_ROOM_IPC: ''
  };
  const child = spawn(process.execPath, [path.join(dir, 'server.js')], { cwd: dir, env });
  const sockets = [];
  let output = '';
  child.stdout.on('data', data => { output += data.toString(); });
  child.stderr.on('data', data => { output += data.toString(); });
  t.after(async () => {
    for (const socket of sockets) socket.terminate();
    if (child.exitCode === null && child.signalCode === null) {
      child.kill();
      await new Promise(resolve => child.once('exit', resolve));
    }
    fs.rmSync(dir, { recursive: true, force: true });
  });

  await waitFor(() => {
    if (child.exitCode !== null) throw new Error(`Server exited: ${output}`);
    return output.includes('HTTP UI listening');
  }, () => `Server did not start: ${output}`, 15000);
  const base = `http://127.0.0.1:${port}`;

  for (const pathname of ['/', '/index.html']) {
    const homepage = await fetch(`${base}${pathname}`);
    assert.equal(homepage.status, 200);
    assert.equal(homepage.headers.get('cross-origin-opener-policy'), 'same-origin');
    assert.equal(homepage.headers.get('cross-origin-embedder-policy'), 'require-corp');
    assert.equal(homepage.headers.get('x-content-type-options'), 'nosniff');
    assert.equal(homepage.headers.get('cache-control'), 'no-store');
    assert.match(await homepage.text(), /window\.PURPLESHOE_WEB_PROXY = true/);
  }
  const wasm = await fetch(`${base}/index.wasm`);
  assert.equal(wasm.status, 200);
  assert.match(wasm.headers.get('content-type'), /^application\/wasm/);
  const admin = await fetch(`${base}/admin`, { redirect: 'manual' });
  assert.equal(admin.status, 302);
  assert.equal(admin.headers.get('location'), '/login');

  const anonymous = await socketClient(port);
  sockets.push(anonymous.socket);
  await waitFor(() => anonymous.messages.find(message => message.startsWith('44')), 'Anonymous socket was not rejected');
  assert.equal(anonymous.messages.some(message => message.startsWith('42')), false);
  const events = await fetch(`${base}/events`, { redirect: 'manual' });
  assert.equal(events.status, 302);

  const crossOrigin = await fetch(`${base}/socket.io/?EIO=4&transport=polling`, {
    headers: { Origin: 'https://attacker.example' }
  });
  assert.equal(crossOrigin.status, 403);

  const loginPage = await fetch(`${base}/login`, { headers: { 'X-Forwarded-Proto': 'https' } });
  const token = (await loginPage.text()).match(/name="_csrf" value="([^"]+)"/)[1];
  const login = await fetch(`${base}/login`, {
    method: 'POST',
    redirect: 'manual',
    headers: { Cookie: cookies(loginPage), 'Content-Type': 'application/x-www-form-urlencoded', 'X-Forwarded-Proto': 'https' },
    body: new URLSearchParams({ username: 'testadmin', password: 'testpassword', _csrf: token })
  });
  assert.equal(login.status, 302);
  assert.equal(login.headers.get('location'), '/admin');
  assert(login.headers.getSetCookie().some(value => /;\s*secure/i.test(value) && /;\s*httponly/i.test(value) && /;\s*samesite=lax/i.test(value)));
  const cookie = cookies(login);
  const adminPage = await fetch(`${base}/admin`, { headers: { Cookie: cookie, 'X-Forwarded-Proto': 'https' } });
  assert.equal(adminPage.status, 200);

  const gameServer = http.createServer();
  const gameSockets = new WebSocket.Server({ server: gameServer });
  gameSockets.on('connection', socket => socket.on('message', data => socket.send(data)));
  t.after(async () => {
    for (const socket of gameSockets.clients) socket.terminate();
    await new Promise(resolve => gameSockets.close(resolve));
    if (gameServer.listening) await new Promise(resolve => gameServer.close(resolve));
  });
  let gamePort = 0;
  for (let candidate = 12810; candidate <= 12849; candidate++) {
    const error = await new Promise(resolve => {
      const onError = error => resolve(error);
      gameServer.once('error', onError);
      gameServer.listen(candidate, '127.0.0.1', () => {
        gameServer.off('error', onError);
        resolve(null);
      });
    });
    if (!error) {
      gamePort = candidate;
      break;
    }
    if (error.code !== 'EADDRINUSE') throw error;
  }
  assert.notEqual(gamePort, 0, 'No private game test port is available');
  const game = new WebSocket(`ws://127.0.0.1:${port}/game/${gamePort}`, { origin: base });
  sockets.push(game);
  await new Promise((resolve, reject) => {
    game.once('open', resolve);
    game.once('error', reject);
  });
  await new Promise(resolve => setTimeout(resolve, 5500));
  const echoed = new Promise((resolve, reject) => {
    game.once('message', data => resolve(data.toString()));
    game.once('error', reject);
  });
  game.send('game-test');
  assert.equal(await echoed, 'game-test');

  for (const [pathname, origin] of [[`/game/${gamePort}`, 'https://attacker.example'], ['/game/8000', base]]) {
    const status = await new Promise((resolve, reject) => {
      const denied = new WebSocket(`ws://127.0.0.1:${port}${pathname}`, { origin });
      denied.once('unexpected-response', (request, response) => {
        response.resume();
        resolve(response.statusCode);
      });
      denied.once('open', () => reject(new Error('Invalid game proxy request was accepted')));
      denied.once('error', reject);
    });
    assert.equal(status, 403);
  }

  const sessionApp = express();
  sessionApp.use(cookieSession({ name: 'sid', secret }));
  sessionApp.get('/', (req, res) => {
    req.session = { username: 'testadmin', authed: true, is2FARequired: true };
    res.end('ok');
  });
  const sessionServer = http.createServer(sessionApp);
  await new Promise(resolve => sessionServer.listen(0, '127.0.0.1', resolve));
  const pendingResponse = await fetch(`http://127.0.0.1:${sessionServer.address().port}/`);
  const pendingCookie = cookies(pendingResponse);
  await new Promise(resolve => sessionServer.close(resolve));
  const pending = await socketClient(port, pendingCookie);
  sockets.push(pending.socket);
  await waitFor(() => pending.messages.find(message => message.startsWith('44')), 'Pending 2FA socket was not rejected');
  const pendingEvents = await fetch(`${base}/events`, { headers: { Cookie: pendingCookie }, redirect: 'manual' });
  assert.equal(pendingEvents.status, 403);

  const sender = await socketClient(port, cookie, base);
  const observer = await socketClient(port, cookie);
  sockets.push(sender.socket, observer.socket);
  await waitFor(() => sender.messages.find(message => message.startsWith('40')), 'Authenticated sender was rejected');
  await waitFor(() => observer.messages.find(message => message.startsWith('40')), 'Authenticated observer was rejected');

  sender.socket.send('42' + JSON.stringify(['server_send_chat', {
    sender: 'forged', recipient: 'some-agent', message: 'private-test-message'
  }]));
  const privateEvent = await waitFor(
    () => sender.messages.find(message => message.includes('private-test-message')),
    'Private message was not echoed to its sender'
  );
  assert.equal(JSON.parse(privateEvent.slice(2))[1].sender, 'testadmin');

  sender.socket.send('42' + JSON.stringify(['server_send_chat', {
    recipient: 'ALL', message: 'public-test-message'
  }]));
  await waitFor(() => observer.messages.find(message => message.includes('public-test-message')), 'Public message was not broadcast');
  assert.equal(observer.messages.some(message => message.includes('private-test-message')), false);

  const agent = net.createConnection({ port: tcpPort, host: '127.0.0.1' });
  let agentBuffer = Buffer.alloc(0);
  const agentMessages = [];
  agent.on('data', data => {
    agentBuffer = Buffer.concat([agentBuffer, data]);
    while (agentBuffer.length >= 4 && agentBuffer.length >= 4 + agentBuffer.readUInt32BE(0)) {
      const length = agentBuffer.readUInt32BE(0);
      const frame = agentBuffer.subarray(4, 4 + length);
      agentBuffer = agentBuffer.subarray(4 + length);
      const decipher = crypto.createDecipheriv('aes-256-gcm', Buffer.from(env.AES_KEY, 'hex'), frame.subarray(0, 12));
      decipher.setAuthTag(frame.subarray(-16));
      agentMessages.push(Buffer.concat([decipher.update(frame.subarray(12, -16)), decipher.final()]).toString());
    }
  });
  t.after(() => agent.destroy());
  await new Promise((resolve, reject) => {
    agent.once('connect', resolve);
    agent.once('error', reject);
  });
  sendAgentMessage(agent, env.AES_KEY, 'HOSTNAME:agent-b');
  await waitFor(() => output.includes('Agent registered: agent-b'), 'Agent did not register');
  sender.socket.send('42' + JSON.stringify(['server_send_chat', {
    recipient: 'agent-b', message: 'private-to-agent-test'
  }]));
  await waitFor(() => agentMessages.find(message => message.includes('private-to-agent-test')), 'Agent did not receive private message');
  assert.equal(observer.messages.some(message => message.includes('private-to-agent-test')), false);
  sendAgentMessage(agent, env.AES_KEY, {
    type: 'chat_message', sender: 'agent-a', recipient: 'agent-b', message: 'agent-private-test'
  });
  await waitFor(() => output.includes('Chat [agent-a -> agent-b]'), 'Agent message was not processed');
  assert.equal(observer.messages.some(message => message.includes('agent-private-test')), false);
  sendAgentMessage(agent, env.AES_KEY, {
    type: 'chat_message', sender: 'agent-a', recipient: 'testadmin', message: 'panel-private-test'
  });
  await waitFor(() => observer.messages.find(message => message.includes('panel-private-test')), 'Panel recipient did not receive agent message');

  const recent = await fetch(`${base}/recent`, { headers: { Cookie: cookie } });
  assert.equal(recent.status, 200);
  const logs = await recent.text();
  assert.equal(logs.includes('private-test-message'), false);
  assert.equal(logs.includes('private-to-agent-test'), false);
  assert.equal(logs.includes('agent-private-test'), false);
  assert.equal(logs.includes('panel-private-test'), false);
});
