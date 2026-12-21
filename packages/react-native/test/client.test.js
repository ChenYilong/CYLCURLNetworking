// Runs the compiled client (lib/) against a fake transport. Usage: npm test
const test = require('node:test');
const assert = require('node:assert');
const Module = require('node:module');
const realLoad = Module._load;
Module._load = function (request, ...rest) {
  if (request === 'react-native') return { NativeModules: {} };
  return realLoad.call(this, request, ...rest);
};
const { CylHttpClient, checkHostMappings, toBase64, fromBase64, CylIOException } = require('../lib/client.js');

function fake(handler) {
  const calls = [];
  return {
    calls,
    newClient: async (c) => { calls.push(['newClient', c]); return 7; },
    execute: async (...a) => { calls.push(['execute', ...a]); return handler(...a); },
    cancel: async (id) => { calls.push(['cancel', id]); },
    closeClient: async (id) => { calls.push(['closeClient', id]); },
  };
}
const ok = (body = '') => async () => ({
  code: 200, message: 'OK', url: 'https://a.test/x', protocol: 'h2', engine: 'libcurl',
  headers: [['Content-Type', 'text/plain'], ['X', '1'], ['x', '2']], bodyBase64: toBase64(Buffer.from(body)),
});

test('base64 round trip', () => {
  for (const s of ['', 'a', 'ab', 'abc', 'héllo ✓']) {
    assert.strictEqual(Buffer.from(fromBase64(toBase64(Buffer.from(s)))).toString(), s);
    assert.strictEqual(toBase64(Buffer.from(s)), Buffer.from(s).toString('base64'));
  }
});

test('host mappings follow the Android and HarmonyOS rules', () => {
  assert.deepStrictEqual(checkHostMappings({ 'A.Test': '203.0.113.7', 'b.test': '2001:db8::1' }), { 'a.test': '203.0.113.7', 'b.test': '2001:db8::1' });
  for (const bad of [{ '': '1.2.3.4' }, { 'a:1': '1.2.3.4' }, { 'a b': '1.2.3.4' }, { a: '' }, { a: '1.2.3.4:8443' }, { a: '[::1]' }, { a: '2001:db8::1%wlan0' }, { a: 'host:name' }]) {
    assert.throws(() => checkHostMappings(bad), (e) => e instanceof CylIOException && e.code === 'invalid_argument', JSON.stringify(bad));
  }
});

test('a call sends the request through the transport and reads the response', async () => {
  const t = fake(ok('hi'));
  const client = new CylHttpClient(t, { engine: 'libcurl', hostMappings: { 'a.test': '203.0.113.7' } });
  const r = await client.newCall({ url: 'https://a.test/x', method: 'put', headers: { A: 'b' }, body: 'abc' }).execute();
  assert.strictEqual(t.calls[0][1].engine, 'libcurl');
  assert.strictEqual(t.calls[0][1].connectTimeoutMs, 10000);
  assert.deepStrictEqual(t.calls[1].slice(1, 2), [7]);
  assert.deepStrictEqual(t.calls[1].slice(4), ['PUT', [['A', 'b']], 'YWJj']);
  assert.strictEqual(r.text(), 'hi');
  assert.strictEqual(r.header('x'), '2');
  assert.strictEqual(r.isSuccessful, true);
  assert.strictEqual(r.engine, 'libcurl');
});

test('a call runs once', async () => {
  const call = new CylHttpClient(fake(ok())).newCall({ url: 'https://a.test/' });
  await call.execute();
  await assert.rejects(() => call.execute(), (e) => e.code === 'already_executed');
  assert.strictEqual(call.isExecuted(), true);
});

test('cancel before and during execute', async () => {
  const c1 = new CylHttpClient(fake(ok())).newCall({ url: 'https://a.test/' });
  c1.cancel();
  await assert.rejects(() => c1.execute(), (e) => e.code === 'canceled');
  const t = fake(() => new Promise((_, reject) => setTimeout(() => reject({ code: 'canceled', message: 'x' }), 20)));
  const c2 = new CylHttpClient(t).newCall({ url: 'https://a.test/' });
  const p = c2.execute();
  await new Promise((r) => setTimeout(r, 5));
  c2.cancel();
  await assert.rejects(p, (e) => e.code === 'canceled');
  assert.ok(t.calls.some((c) => c[0] === 'cancel'));
});

test('callTimeout cancels and rejects with timeout', async () => {
  const t = fake(() => new Promise((_, reject) => setTimeout(() => reject({ code: 'canceled', message: 'x' }), 60)));
  const call = new CylHttpClient(t, { callTimeoutMs: 10 }).newCall({ url: 'https://a.test/' });
  await assert.rejects(() => call.execute(), (e) => e.code === 'timeout');
  assert.ok(t.calls.some((c) => c[0] === 'cancel'));
});

test('native errors keep their code', async () => {
  const t = fake(async () => { throw { code: 'not_started', message: 'engine' }; });
  await assert.rejects(() => new CylHttpClient(t).newCall({ url: 'https://a.test/' }).execute(), (e) => e.code === 'not_started');
});

test('one native client for many calls, closed once', async () => {
  const t = fake(ok());
  const client = new CylHttpClient(t);
  await client.newCall({ url: 'https://a.test/1' }).execute();
  await client.newCall({ url: 'https://a.test/2' }).execute();
  await client.close();
  assert.strictEqual(t.calls.filter((c) => c[0] === 'newClient').length, 1);
  assert.deepStrictEqual(t.calls.at(-1), ['closeClient', 7]);
});
