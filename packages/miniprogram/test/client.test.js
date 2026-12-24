// Runs client.js against a mocked `wx` global. Usage: npm test
const test = require('node:test');
const assert = require('node:assert');

let last;
let behaviour;
global.wx = {
  request(o) {
    last = o;
    const task = { aborted: false, abort() { this.aborted = true; if (behaviour.onAbort) behaviour.onAbort(o); } };
    if (behaviour.success) setImmediate(() => o.success(behaviour.success));
    if (behaviour.fail) setImmediate(() => o.fail(behaviour.fail));
    return task;
  },
};
const { CylHttpClient, CylIOException, checkHostMappings } = require('../index.js');
const buf = (s) => { const b = Buffer.from(s); return b.buffer.slice(b.byteOffset, b.byteOffset + b.length); };

test('only the wx engine exists; the others throw unsupported', () => {
  assert.strictEqual(new CylHttpClient().engine, 'wx');
  assert.strictEqual(new CylHttpClient({ engine: 'wx' }).engine, 'wx');
  for (const engine of ['okhttp', 'libcurl', 'cronet']) {
    assert.throws(() => new CylHttpClient({ engine }), (e) => e instanceof CylIOException && e.code === 'unsupported');
  }
  assert.throws(() => new CylHttpClient({ followRedirects: false }), (e) => e.code === 'unsupported');
});

test('host mappings: same rules as the other platforms, then ignored with one warning', () => {
  assert.deepStrictEqual(checkHostMappings({ 'A.Test': '203.0.113.7', 'b.test': '2001:db8::1' }), { 'a.test': '203.0.113.7', 'b.test': '2001:db8::1' });
  for (const bad of [{ '': '1.2.3.4' }, { 'a:1': '1.2.3.4' }, { a: '' }, { a: '1.2.3.4:8443' }, { a: '[::1]' }, { a: '2001:db8::1%wlan0' }]) {
    assert.throws(() => checkHostMappings(bad), (e) => e.code === 'invalid_argument', JSON.stringify(bad));
  }
  const warnings = [];
  const w = console.warn;
  console.warn = (m) => warnings.push(m);
  require('../client.js')._resetWarned();
  new CylHttpClient({ hostMappings: { 'a.test': '203.0.113.7' } });
  new CylHttpClient({ hostMappings: { 'a.test': '203.0.113.7' } });
  console.warn = w;
  assert.strictEqual(warnings.length, 1);
});

test('a call maps the request and the response', async () => {
  behaviour = { success: { statusCode: 201, header: { 'Set-Cookie': ['a=1', 'b=2'], X: 3 }, data: buf('héllo') } };
  const r = await new CylHttpClient({ enableQuic: false }).newCall({ url: 'https://a.test/x', method: 'put', headers: { k: 'v' }, body: 'x' }).execute();
  assert.strictEqual(last.method, 'PUT');
  assert.deepStrictEqual(last.header, { k: 'v' });
  assert.strictEqual(last.enableQuic, false);
  assert.deepStrictEqual(Array.from(new Uint8Array(last.data)), [0x78]);
  assert.strictEqual(r.code, 201);
  assert.strictEqual(r.isSuccessful, true);
  assert.strictEqual(r.engine, 'wx.request');
  assert.strictEqual(r.text(), 'héllo');
  assert.deepStrictEqual(r.headers.filter((l) => l[0] === 'Set-Cookie'), [['Set-Cookie', 'a=1'], ['Set-Cookie', 'b=2']]);
  assert.strictEqual(r.header('x'), '3');
});

test('a call runs once', async () => {
  behaviour = { success: { statusCode: 200, header: {}, data: buf('') } };
  const call = new CylHttpClient().newCall({ url: 'https://a.test/' });
  await call.execute();
  await assert.rejects(() => call.execute(), (e) => e.code === 'already_executed');
});

test('network error, cancel and timeout', async () => {
  behaviour = { fail: { errMsg: 'request:fail timeout' } };
  await assert.rejects(() => new CylHttpClient().newCall({ url: 'https://a.test/' }).execute(), (e) => e.code === 'network' && /fail/.test(e.message));

  const c = new CylHttpClient().newCall({ url: 'https://a.test/' });
  c.cancel();
  await assert.rejects(() => c.execute(), (e) => e.code === 'canceled');

  let call;
  behaviour = { onAbort: (o) => setImmediate(() => o.fail({ errMsg: 'request:fail abort' })) };
  call = new CylHttpClient().newCall({ url: 'https://a.test/' });
  const p = call.execute();
  await new Promise((r) => setImmediate(r));
  call.cancel();
  await assert.rejects(p, (e) => e.code === 'canceled');

  behaviour = { onAbort: (o) => setImmediate(() => o.fail({ errMsg: 'request:fail abort' })) };
  await assert.rejects(() => new CylHttpClient({ callTimeoutMs: 10 }).newCall({ url: 'https://a.test/' }).execute(), (e) => e.code === 'timeout');
});

test('repeated request headers are joined, and binary text does not throw', async () => {
  behaviour = { success: { statusCode: 200, header: {}, data: new Uint8Array([0xef, 0xbb, 0xbf, 0xff, 0x61]).buffer } };
  const r = await new CylHttpClient().newCall({ url: 'https://a.test/', headers: [['A', '1'], ['A', '2'], ['Cookie', 'a=1'], ['Cookie', 'b=2']] }).execute();
  assert.deepStrictEqual(last.header, { A: '1, 2', Cookie: 'a=1; b=2' });
  assert.strictEqual(r.text(), '\ufffda');
});

test('request checks match Android', () => {
  const client = new CylHttpClient();
  for (const bad of [{ url: '' }, { url: 'ftp://a.test/' }, { url: 'https://a.test/', body: 'x' }, { url: 'https://a.test/', method: 'post' }]) {
    assert.throws(() => client.newCall(bad), (e) => e.code === 'invalid_argument', JSON.stringify(bad));
  }
});

test('utf-8 body and text round trip', async () => {
  const s = 'a%20 h\u00e9 \u2713 \u{1F600}';
  behaviour = { success: { statusCode: 200, header: {}, data: buf(s) } };
  const r = await new CylHttpClient().newCall({ url: 'https://a.test/', method: 'POST', body: s + '\ud800' }).execute();
  assert.deepStrictEqual(Buffer.from(last.data), Buffer.from(s + '\ud800'));
  assert.strictEqual(r.text(), s);
});
