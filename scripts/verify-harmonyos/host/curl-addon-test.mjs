// Run by host-check.sh, in CI on Linux.
// Loads cylcurlnapi.node (cyl_curl_napi.cpp built against Node-API and this computer's libcurl) and calls
// create / perform / cancel against scripts/verify-ios/server.py on two ports.
// Usage: node curl-addon-test.mjs <addon> <ca.pem> <other-ca.pem> <port> <second port>
import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import { createHash } from 'node:crypto';

const [addonPath, caPath, otherCaPath, port, secondPort] = process.argv.slice(2);
const caPem = readFileSync(caPath, 'utf8');
const otherCaPem = readFileSync(otherCaPath, 'utf8');
const addon = { exports: {} };
process.dlopen(addon, addonPath);
const curl = addon.exports;

const base = `https://api.cyl.test:${port}`;
// api.cyl.test does not resolve: every request below reaches the server only through the mapping.
const connectTo = ['api.cyl.test::127.0.0.1:'];
const text = (buffer) => Buffer.from(buffer).toString('utf8');
const args = (path, extra = {}) => ({
  url: base + path, method: 'GET', headers: ['Expect:'], connectTimeoutMs: 5000, readTimeoutMs: 60000, followRedirects: true, caPem, connectTo, ...extra,
});
const run = (path, extra) => curl.perform(curl.create(), args(path, extra));
const failure = async (promise) => {
  try { await promise; } catch (e) { return e.message; }
  throw new Error('expected a rejection');
};

const cases = {
  async version() {
    assert.match(curl.version(), /^libcurl\//);
  },
  async getJson() {
    const r = await run('/json');
    assert.equal(r.code, 200);
    assert.equal(text(r.body), '{"server":"A","length":0}');
    assert.ok(r.httpVersion >= 2, 'httpVersion ' + r.httpVersion);
  },
  async postDigest() {
    const body = Uint8Array.from({ length: 1000 }, (_, i) => (i * 7 + 3) % 256);
    const r = await run('/digest', { method: 'POST', body: body.buffer, headers: ['Content-Type:', 'Expect:'] });
    assert.equal(text(r.body), createHash('sha256').update(body).digest('hex'));
  },
  async redirectFollowed() {
    const r = await run('/redirect');
    assert.equal(r.code, 200);
    assert.ok(r.url.endsWith('/after-redirect-close'), r.url);
  },
  async redirectToAnotherPortKeepsTheMapping() {
    const target = `https://api.cyl.test:${secondPort}/json`;
    const r = await run('/goto?url=' + encodeURIComponent(target));
    assert.equal(r.code, 200);
    assert.equal(r.url, target);
  },
  async redirectKeepsTheMethodOfAPut() {
    const target = `${base}/method`;
    const body = Uint8Array.from([1, 2, 3]);
    const r = await run('/goto307?url=' + encodeURIComponent(target), { method: 'PUT', body: body.buffer });
    assert.equal(r.code, 200);
    assert.equal(text(r.body), 'PUT');
  },
  async redirectNotFollowed() {
    const r = await run('/redirect', { followRedirects: false });
    assert.equal(r.code, 302);
    assert.match(r.headers, /^location: \/after-redirect-close\r?$/im);
  },
  async gzipDecoded() {
    const r = await run('/gzip');
    assert.equal(text(r.body), 'hello gzip');
  },
  async errorStatusResolves() {
    assert.equal((await run('/status404')).code, 404);
    assert.equal((await run('/status503')).code, 503);
  },
  async cancel() {
    const id = curl.create();
    const started = Date.now();
    const pending = failure(curl.perform(id, args('/slow')));
    curl.cancel(id);
    assert.equal(await pending, 'Canceled');
    assert.ok(Date.now() - started < 4000);
    curl.cancel(id); // after completion: unknown id, no-op
    curl.cancel(987654);
  },
  async cancelQueued() {
    const ids = Array.from({ length: 32 }, () => curl.create());
    const slow = ids.map((id) => failure(curl.perform(id, args('/slow'))));
    const id = curl.create();
    const started = Date.now();
    const queued = failure(curl.perform(id, args('/slow')));
    curl.cancel(id);
    assert.equal(await queued, 'Canceled');
    assert.ok(Date.now() - started < 4000);
    ids.forEach((other) => curl.cancel(other));
    await Promise.all(slow);
  },
  async readTimeout() {
    assert.match(await failure(run('/slow', { readTimeoutMs: 1000 })), /^curl error 28: /);
  },
  async untrustedCa() {
    assert.match(await failure(run('/json', { caPem: otherCaPem })), /^curl error 60: /);
  },
  async refusedPort() {
    const message = await failure(run('/json', { url: 'https://api.cyl.test:1/json' }));
    assert.match(message, /^curl error 7: /);
  },
};

// A hanging DNS lookup: host-check.sh preloads slow_dns.c, which holds the lookup of hang.cyl.test for 12 s. Without
// CURLMOPT_QUICK_EXIT, closing the handle of a failed request waits for that lookup, so the time limits below would fail.
const slowDnsLog = process.env.CYL_SLOW_DNS_LOG;
const [, major, minor] = curl.version().match(/^libcurl\/(\d+)\.(\d+)/);
const quickExit = Number(major) > 8 || (Number(major) === 8 && Number(minor) >= 20);
const marks = (word) => (existsSync(slowDnsLog) ? readFileSync(slowDnsLog, 'utf8').split('\n').filter((line) => line === word).length : 0);
const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
const until = async (condition, ms) => {
  for (const end = Date.now() + ms; !condition(); await sleep(20)) assert.ok(Date.now() < end, 'not reached in ' + ms + ' ms');
};
const hanging = (extra) => args('', { url: `https://hang.cyl.test:${port}/json`, connectTo: [], ...extra });

const dnsCases = {
  async cancelEndsAHangingLookup() {
    const before = marks('enter');
    const id = curl.create();
    const pending = failure(curl.perform(id, hanging()));
    await until(() => marks('enter') > before, 5000);
    const started = Date.now();
    curl.cancel(id);
    assert.equal(await pending, 'Canceled');
    assert.ok(Date.now() - started < 3000, 'took ' + (Date.now() - started) + ' ms');
  },
  async connectTimeoutEndsAHangingLookup() {
    const before = marks('enter');
    const started = Date.now();
    assert.match(await failure(curl.perform(curl.create(), hanging({ connectTimeoutMs: 1000 }))), /^curl error 28: /);
    assert.ok(Date.now() - started < 4000, 'took ' + (Date.now() - started) + ' ms');
    assert.ok(marks('enter') > before);
  },
  async aRequestSucceedsWhileALookupHangs() {
    assert.ok(marks('enter') > marks('return'), 'no lookup is hanging');
    assert.equal((await run('/json')).code, 200);
  },
  async lookupsReturnAfterTheirHandlesWereClosed() {
    await until(() => marks('return') === marks('enter'), 30000);
    await sleep(200);
    assert.equal((await run('/json')).code, 200);
  },
};
if (slowDnsLog && quickExit) {
  Object.assign(cases, dnsCases);
} else {
  assert.ok(!process.env.CYL_SLOW_DNS_REQUIRED, 'the hanging DNS cases must run: ' + curl.version());
  console.log('NOT RUN: the hanging DNS cases (Linux with libcurl 8.20 or later)');
}

let failed = 0;
for (const [name, body] of Object.entries(cases)) {
  try {
    await body();
    console.log('pass ' + name);
  } catch (e) {
    failed++;
    console.log('FAIL ' + name + ': ' + e.message);
  }
}
console.log(`${Object.keys(cases).length - failed}/${Object.keys(cases).length} passed`);
process.exit(failed === 0 ? 0 : 1);
