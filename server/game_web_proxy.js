'use strict';

const http = require('node:http');

function proxyGameUpgrade(request, socket, head) {
  const match = /^\/game\/(\d+)$/.exec(request.url);
  const port = match ? Number(match[1]) : 0;
  let validOrigin = false;
  try {
    const origin = new URL(request.headers.origin);
    validOrigin = ['http:', 'https:'].includes(origin.protocol) &&
      origin.host.toLowerCase() === String(request.headers.host || '').toLowerCase();
  } catch (error) {
    validOrigin = false;
  }
  if (!match || !((port >= 12810 && port <= 12849) || (port >= 12882 && port <= 12900)) || !validOrigin) {
    socket.end('HTTP/1.1 403 Forbidden\r\nConnection: close\r\n\r\n');
    return;
  }

  const upstream = http.request({
    host: '127.0.0.1',
    port,
    path: '/',
    headers: { ...request.headers, host: `127.0.0.1:${port}` }
  });
  upstream.setTimeout(5000, () => upstream.destroy(new Error('Game proxy upstream timed out')));
  upstream.on('upgrade', (response, upstreamSocket, upstreamHead) => {
    upstream.setTimeout(0);
    upstreamSocket.setTimeout(0);
    socket.write(`HTTP/1.1 ${response.statusCode} ${response.statusMessage}\r\n`);
    for (let i = 0; i < response.rawHeaders.length; i += 2) {
      socket.write(`${response.rawHeaders[i]}: ${response.rawHeaders[i + 1]}\r\n`);
    }
    socket.write('\r\n');
    if (head.length) upstreamSocket.write(head);
    if (upstreamHead.length) socket.write(upstreamHead);
    upstreamSocket.on('error', error => console.error('Game proxy upstream socket error:', error.message));
    upstreamSocket.on('close', () => socket.destroy());
    socket.on('close', () => upstreamSocket.destroy());
    upstreamSocket.pipe(socket).pipe(upstreamSocket);
  });
  upstream.on('response', response => {
    console.error(`Game proxy upstream rejected the upgrade: ${response.statusCode}`);
    response.resume();
    socket.end('HTTP/1.1 502 Bad Gateway\r\nConnection: close\r\n\r\n');
  });
  upstream.on('error', error => {
    console.error('Game proxy error:', error.message);
    if (!socket.destroyed) socket.end('HTTP/1.1 502 Bad Gateway\r\nConnection: close\r\n\r\n');
  });
  socket.on('error', error => {
    console.error('Game proxy client error:', error.message);
    upstream.destroy();
  });
  socket.on('close', () => upstream.destroy());
  upstream.end();
}

module.exports = { proxyGameUpgrade };
