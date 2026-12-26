// Runs index.js against a mocked `wx` global. Usage: npm test
const test = require('node:test');
const assert = require('node:assert');

let lastCall;
let nextResult;
global.wx = {
  request(o) {
    lastCall = o;
    if (nextResult.fail) o.fail(nextResult.fail);
    else o.success(nextResult.success);
  },
};
const lib = require('../index.js');

test('request before start rejects with not_started', async () => {
  lib._reset();
  await assert.rejects(lib.request('https://a.example/'), { code: 'not_started' });
});

test('request maps options and the response', async () => {
  lib._reset();
  await lib.start({ enableQuic: false });
  nextResult = { success: { statusCode: 201, header: { 'Set-Cookie': ['a=1', 'b=2'], X: 3 }, data: new ArrayBuffer(2) } };
  const r = await lib.request('https://a.example/', { method: 'post', headers: { k: 'v' }, body: 'x' });
  assert.strictEqual(lastCall.method, 'POST');
  assert.strictEqual(lastCall.enableQuic, false);
  assert.strictEqual(lastCall.enableHttp2, true);
  assert.strictEqual(lastCall.responseType, 'arraybuffer');
  assert.deepStrictEqual(lastCall.header, { k: 'v' });
  assert.strictEqual(r.status, 201);
  assert.deepStrictEqual(r.headers, { 'Set-Cookie': 'a=1, b=2', X: '3' });
  assert.strictEqual(r.body.byteLength, 2);
});

test('a failure rejects with code network', async () => {
  lib._reset();
  await lib.start();
  nextResult = { fail: { errMsg: 'request:fail timeout' } };
  await assert.rejects(lib.request('https://a.example/'), { code: 'network', message: 'request:fail timeout' });
});

test('host mappings warn once and are ignored', async () => {
  lib._reset();
  const warnings = [];
  const realWarn = console.warn;
  console.warn = (m) => warnings.push(m);
  try {
    await lib.start({ hostMappings: { 'a.example': '1.2.3.4' } });
    await lib.setHostMappings({ 'a.example': '1.2.3.5' });
  } finally {
    console.warn = realWarn;
  }
  assert.strictEqual(warnings.length, 1);
});
// Temporary: makes SonarCloud analyze this file in pull request 35; reverted by the next commit.
