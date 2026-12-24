// HTTP/2 (TLS, ALPN) server for CYLCurlHTTP2Tests. Run by unit.sh. usage: cat <cert> <key> | node h2_server.js
// Every answer names the connection (x-session). Only Node's own modules.
'use strict';
const crypto = require('node:crypto');
const fs = require('node:fs');
const http2 = require('node:http2');

const PORT = 19448;
const sessions = new WeakMap();
let lastSession = 0;
const held = [];   // answers that wait: for /release, for a full gate, or for a reset
let resets = 0;
const spoiled = new WeakMap();   // connection -> what /deaf or /sour did to its further streams
const failedOnce = new Set();   // ids of /reset and /goaway requests that already failed once
const seen = new Map();         // id -> how many /reset and /goaway requests arrived with it

const bytes = (count) => Buffer.from(Uint8Array.from({ length: count }, (_, i) => (i * 31 + 7) % 251));
const sha256 = (data) => crypto.createHash('sha256').update(data).digest('hex');

function answer(stream, body, headers = {}) {
  if (stream.destroyed || stream.closed) return;
  stream.respond({ ':status': 200, 'content-length': body.length, 'x-session': sessions.get(stream.session), ...headers });
  stream.end(body);
}

const release = () => held.splice(0).forEach((waiting) => waiting());

// A stream that was reset or cancelled no longer counts.
function hold(stream, waiting) {
  held.push(waiting);
  stream.on('close', () => {
    const at = held.indexOf(waiting);
    if (at >= 0) held.splice(at, 1);
  });
}

const pem = fs.readFileSync(0);   // certificate and key on standard input: OpenSSL finds its block in the same text
// The paths that look at or release what the server holds, the same over both protocols; null for another path.
function control(url) {
  if (url.pathname === '/seen') return Buffer.from(String(seen.get(url.searchParams.get('of')) || 0));
  if (url.pathname === '/held') return Buffer.from(String(held.length));
  if (url.pathname !== '/release') return null;
  const released = held.length;
  release();
  return Buffer.from(String(released));
}

const count = (id) => { if (id) seen.set(id, (seen.get(id) || 0) + 1); };

// HTTP/1.1 too: libcurl repeats over it what was reset with HTTP_1_1_REQUIRED.
const server = http2.createSecureServer({ cert: pem, key: pem, allowHTTP1: true });
server.on('request', (request, response) => {
  if (request.httpVersionMajor !== 1) return;   // HTTP/2 requests are answered as streams
  const url = new URL(request.url, 'https://localhost');
  count(url.searchParams.get('id'));
  const chunks = [];
  request.on('data', (chunk) => chunks.push(chunk));
  request.on('end', () => {
    const body = Buffer.concat(chunks);
    const text = control(url) ?? `${body.length} ${sha256(body)}`;
    response.writeHead(200, { 'content-length': text.length, 'x-session': 'http1', 'x-resets': String(resets) });
    response.end(text);
  });
});
server.on('session', (session) => sessions.set(session, String(++lastSession)));
server.on('stream', (stream, headers) => {
  const url = new URL(headers[':path'], 'https://localhost');
  const wanted = Number(url.searchParams.get('count') || 0);
  stream.on('error', () => {});   // a reset or cancelled stream is what some tests are about
  console.log(sessions.get(stream.session), headers[':method'], headers[':path']);
  // A connection that died without a reset: its further streams get no answer. Or one whose further streams are all reset.
  const spoil = spoiled.get(stream.session);
  if (spoil === 'deaf') return;
  if (spoil === 'sour') { stream.close(http2.constants.NGHTTP2_INTERNAL_ERROR); return; }
  if (url.pathname === '/deaf' || url.pathname === '/sour') spoiled.set(stream.session, url.pathname.slice(1));

  const id = url.searchParams.get('id');
  const code = Number(url.searchParams.get('code') ?? http2.constants.NGHTTP2_INTERNAL_ERROR);
  count(id);
  const fail = !failedOnce.has(id);   // without an id every time, with one only the first time
  if (url.pathname === '/reset' && fail) {   // resets the upload once some of it has arrived
    if (id) failedOnce.add(id);
    let arrived = 0;
    stream.on('data', (chunk) => {
      arrived += chunk.length;
      if (arrived >= 64 * 1024 && !stream.closed) {
        resets += 1;
        stream.close(code);
      }
    });
    return;
  }
  if (url.pathname === '/goaway' && fail) {   // GOAWAY that says this stream was never processed
    failedOnce.add(id);
    if (stream.id < 3) { answer(stream, Buffer.from('goaway needs an earlier stream')); return; }
    stream.session.goaway(code, stream.id - 2);
    return;
  }
  if (url.pathname === '/half') {   // half a body, then the connection is as dead as after /deaf
    spoiled.set(stream.session, 'deaf');
    stream.respond({ ':status': 200, 'content-length': 100 });
    stream.write(Buffer.alloc(50, 'x'));
    return;
  }
  if (url.pathname === '/see-other') {   // 303 before the body has arrived, to a target that never answers
    stream.respond({ ':status': 303, location: '/never', 'content-length': 0 });
    stream.end();
    return;
  }
  if (url.pathname === '/never') return;
  if (url.pathname === '/refuse') {   // an early 403 whose body never ends, and the upload is never read
    stream.respond({ ':status': 403, 'content-length': 100 });
    stream.write('refused');
    return;
  }
  if (url.pathname === '/later-reset') {   // no answer, then a reset after `ms`
    setTimeout(() => { if (!stream.closed) stream.close(http2.constants.NGHTTP2_INTERNAL_ERROR); }, Number(url.searchParams.get('ms')));
    return;
  }
  const chunks = [];
  stream.on('data', (chunk) => chunks.push(chunk));
  stream.on('end', () => {
    const body = Buffer.concat(chunks);
    const report = () => answer(stream, Buffer.from(`${body.length} ${sha256(body)}`), { 'x-resets': String(resets) });
    if (url.pathname === '/bytes') {
      const data = bytes(wanted);
      answer(stream, data, { 'x-sha256': sha256(data) });
    } else if (url.pathname === '/upload' || url.pathname === '/reset') {   // /reset: what is sent again
      report();
    } else if (url.pathname === '/hold') {
      hold(stream, report);
    } else if (url.pathname === '/gate') {   // answers nobody until `count` requests are open at the same time
      hold(stream, report);
      if (held.length >= wanted) release();
    } else {
      answer(stream, control(url) ?? Buffer.from(`h2 ${headers[':method']}`));
    }
  });
});
server.listen(PORT, '127.0.0.1', () => console.log('ready', PORT));
