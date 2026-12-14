// Runs the compiled module (lib/) against a mocked `react-native`. Usage: npm test
const test = require('node:test');
const assert = require('node:assert');
const Module = require('node:module');

const calls = [];
const fakeNative = {
  start: async (o) => { calls.push(['start', o]); return null; },
  setHostMappings: async (m) => { calls.push(['setHostMappings', m]); return null; },
  request: async (...args) => { calls.push(['request', ...args]); return { url: args[0], status: 200, headers: {}, bodyBase64: '' }; },
};
const realLoad = Module._load;
Module._load = function (request, ...rest) {
  if (request === 'react-native') return { NativeModules: { CylCronet: fakeNative } };
  return realLoad.call(this, request, ...rest);
};
const CylCronet = require('../lib/index.js').default;

test('start fills in defaults', async () => {
  calls.length = 0;
  await CylCronet.start({ enableQuic: false, hostMappings: { 'a.example': '1.2.3.4' } });
  assert.deepStrictEqual(calls[0], ['start', {
    enableQuic: false, enableHttp2: true, enableBrotli: true, userAgent: null, hostMappings: { 'a.example': '1.2.3.4' },
  }]);
});

test('request passes defaults', async () => {
  calls.length = 0;
  const r = await CylCronet.request('https://a.example/');
  assert.strictEqual(r.status, 200);
  assert.deepStrictEqual(calls[0], ['request', 'https://a.example/', 'GET', {}, null]);
});

test('setHostMappings forwards the map', async () => {
  calls.length = 0;
  await CylCronet.setHostMappings({ b: '::1' });
  assert.deepStrictEqual(calls[0], ['setHostMappings', { b: '::1' }]);
});
