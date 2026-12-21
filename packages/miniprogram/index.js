/**
 * The CYLCronet API for WeChat mini programs.
 *
 * A mini program cannot load native code, so there is no Cronet here: requests go through `wx.request`, which runs on
 * the WeChat client's own network stack. The API matches the other platform wrappers so shared code can call it:
 *  - `enableHttp2` / `enableQuic` are passed to `wx.request` (WeChat decides whether to use them).
 *  - `setHostMappings` cannot work: `wx.request` resolves DNS itself, the URL's domain must be on the mini program's
 *    allow list, and a request to an IP address fails the TLS host check. It logs a warning and does nothing.
 *  - `userAgent` is ignored: WeChat does not let a mini program set the User-Agent header.
 */
'use strict';

let options = null;
let warned = false;

function api() {
  if (typeof wx === 'undefined' || typeof wx.request !== 'function') {
    throw new TypeError('cyl-curl-networking-miniprogram: wx.request is not available');
  }
  return wx;
}

function start(startOptions) {
  const o = startOptions || {};
  options = {
    enableQuic: o.enableQuic !== false,
    enableHttp2: o.enableHttp2 !== false,
  };
  return setHostMappings(o.hostMappings);
}

function setHostMappings(hostMappings) {
  if (!warned && hostMappings && Object.keys(hostMappings).length > 0) {
    warned = true;
    console.warn('cyl-curl-networking-miniprogram: host mappings are not supported in mini programs and are ignored');
  }
  return Promise.resolve();
}

/** A repeated header may arrive as an array; join it like the native wrappers do. */
function flattenHeaders(header) {
  const out = {};
  Object.keys(header || {}).forEach((name) => {
    const value = header[name];
    out[name] = Array.isArray(value) ? value.join(', ') : String(value);
  });
  return out;
}

/**
 * Sends one request. Resolves with `{ url, status, headers, body }`, where `body` is an ArrayBuffer.
 * Rejects with an Error whose `code` is `network` (or `not_started` before `start`).
 */
function request(url, init) {
  const i = init || {};
  if (!options) {
    const e = new Error('call start() first');
    e.code = 'not_started';
    return Promise.reject(e);
  }
  return new Promise((resolve, reject) => {
    api().request({
      url,
      method: (i.method || 'GET').toUpperCase(),
      header: i.headers || {},
      data: i.body,
      responseType: 'arraybuffer',
      dataType: 'other',
      enableHttp2: options.enableHttp2,
      enableQuic: options.enableQuic,
      success(res) {
        resolve({ url, status: res.statusCode, headers: flattenHeaders(res.header), body: res.data });
      },
      fail(err) {
        const e = new Error(err?.errMsg || 'request failed');
        e.code = 'network';
        reject(e);
      },
    });
  });
}

/** For tests only. */
function _reset() {
  options = null;
  warned = false;
}

const client = require('./client');

module.exports = {
  start, setHostMappings, request, _reset,
  CylHttpClient: client.CylHttpClient, CylCall: client.CylCall, CylIOException: client.CylIOException,
  checkHostMappings: client.checkHostMappings,
};
