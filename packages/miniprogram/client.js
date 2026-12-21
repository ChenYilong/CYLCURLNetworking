/**
 * The OkHttp-style client for WeChat mini programs (UNVERIFIED: tested against a mocked `wx` only, never run in WeChat).
 *
 * Same shape as `CYLHttpClient` on Android and `CylHttpClient` on HarmonyOS, over `wx.request`:
 *  - there is one engine, `wx.request`; `engine` may be 'default' or 'wx'. 'okhttp', 'libcurl' and 'cronet' throw `unsupported`
 *    (a mini program cannot load native code), they are not faked;
 *  - `hostMappings` is checked like on the other platforms, then ignored with one warning (as `setHostMappings` in index.js);
 *  - `connectTimeoutMs` is ignored; `callTimeoutMs` aborts the request and rejects with `timeout`;
 *  - `followRedirects: false` throws `unsupported`: WeChat always follows redirects.
 */
'use strict';

class CylIOException extends Error {
  constructor(code, message) {
    super(message);
    this.name = 'CylIOException';
    this.code = code;
  }
}

/** Same rules as `CYLCurlEngine` (Android) and `CylCronet.checkHostMappings` (HarmonyOS). Returns a cleaned copy. */
function checkHostMappings(hostMappings) {
  const out = {};
  Object.keys(hostMappings || {}).forEach((rawHost) => {
    const address = String(hostMappings[rawHost]);
    const host = rawHost.toLowerCase();
    if (host.length === 0 || /[:\s]/.test(host)) {
      throw new CylIOException('invalid_argument', `host mapping: bad host name "${rawHost}"`);
    }
    if (address.length === 0 || /[\s[\]%]/.test(address)) {
      throw new CylIOException('invalid_argument', `host mapping: bad address "${address}" for ${rawHost}`);
    }
    if (address.indexOf(':') >= 0) {
      const colons = address.split(':').length - 1;
      if (colons < 2 || !/^[0-9a-fA-F:.]+$/.test(address)) {
        throw new CylIOException('invalid_argument', `host mapping: "${address}" is not an IP address without a port`);
      }
    }
    out[host] = address;
  });
  return out;
}

function utf8Bytes(text) {
  if (typeof TextEncoder !== 'undefined') return new TextEncoder().encode(text);
  const s = unescape(encodeURIComponent(text));
  const out = new Uint8Array(s.length);
  for (let i = 0; i < s.length; i += 1) out[i] = s.charCodeAt(i);
  return out;
}

function utf8Text(buffer) {
  const bytes = new Uint8Array(buffer);
  if (typeof TextDecoder !== 'undefined') return new TextDecoder('utf-8').decode(bytes);
  let s = '';
  for (let i = 0; i < bytes.length; i += 1) s += String.fromCharCode(bytes[i]);
  return decodeURIComponent(escape(s));
}

function headerLines(headers) {
  if (!headers) return [];
  return Array.isArray(headers) ? headers.map((p) => [p[0], p[1]]) : Object.keys(headers).map((n) => [n, headers[n]]);
}

let warned = false;

class CylCall {
  constructor(client, request) {
    this.client = client;
    this.request = request;
    this._executed = false;
    this._canceled = false;
    this._timedOut = false;
    this._task = null;
  }

  isExecuted() { return this._executed; }

  isCanceled() { return this._canceled; }

  /** Runs the call once. Rejects with `CylIOException` (`network`, `canceled`, `timeout`, `already_executed`). */
  execute() {
    if (this._executed) return Promise.reject(new CylIOException('already_executed', 'a call runs once; make a new one'));
    this._executed = true;
    if (this._canceled) return Promise.reject(new CylIOException('canceled', 'canceled'));
    const o = this.client.options;
    const r = this.request;
    return new Promise((resolve, reject) => {
      let timer = null;
      if (o.callTimeoutMs > 0) {
        timer = setTimeout(() => { this._timedOut = true; if (this._task && this._task.abort) this._task.abort(); }, o.callTimeoutMs);
      }
      const finish = () => { if (timer) clearTimeout(timer); };
      let body = r.body;
      if (typeof body === 'string') {
        const u = utf8Bytes(body); // exact UTF-8 bytes, whatever the platform does with a string
        body = u.buffer.slice(u.byteOffset, u.byteOffset + u.byteLength);
      }
      this._task = wx.request({
        url: r.url,
        method: (r.method || 'GET').toUpperCase(),
        header: Object.fromEntries(headerLines(r.headers)),
        data: body,
        responseType: 'arraybuffer',
        dataType: 'other',
        enableHttp2: o.enableHttp2,
        enableQuic: o.enableQuic,
        success: (res) => {
          finish();
          const lines = [];
          Object.keys(res.header || {}).forEach((name) => {
            const v = res.header[name];
            (Array.isArray(v) ? v : [v]).forEach((x) => lines.push([name, String(x)]));
          });
          const data = res.data;
          resolve({
            code: res.statusCode,
            message: '',
            url: r.url,
            protocol: '',
            engine: 'wx.request',
            isSuccessful: res.statusCode >= 200 && res.statusCode < 300,
            headers: lines,
            header: (name) => {
              const hit = lines.slice().reverse().find((l) => l[0].toLowerCase() === String(name).toLowerCase());
              return hit ? hit[1] : undefined;
            },
            bytes: () => new Uint8Array(data.slice(0)),
            text: () => utf8Text(data),
          });
        },
        fail: (err) => {
          finish();
          if (this._timedOut) reject(new CylIOException('timeout', 'call timed out'));
          else if (this._canceled) reject(new CylIOException('canceled', 'canceled'));
          else reject(new CylIOException('network', (err && err.errMsg) || 'request failed'));
        },
      });
    });
  }

  cancel() {
    if (this._canceled) return;
    this._canceled = true;
    if (this._task && this._task.abort) this._task.abort();
  }
}

class CylHttpClient {
  /** `options`: `engine`, `hostMappings`, `connectTimeoutMs`, `callTimeoutMs`, `followRedirects`, `enableHttp2`, `enableQuic`. */
  constructor(options) {
    const o = options || {};
    const engine = o.engine || 'default';
    if (engine !== 'default' && engine !== 'wx') {
      throw new CylIOException('unsupported', `engine "${engine}" does not exist in a mini program; only wx.request`);
    }
    if (o.followRedirects === false) {
      throw new CylIOException('unsupported', 'WeChat always follows redirects');
    }
    const mappings = checkHostMappings(o.hostMappings);
    if (!warned && Object.keys(mappings).length > 0) {
      warned = true;
      console.warn('cyl-curl-networking-miniprogram: host mappings are not supported in mini programs and are ignored');
    }
    this.options = {
      engine: 'wx',
      hostMappings: mappings,
      connectTimeoutMs: o.connectTimeoutMs || 0,
      callTimeoutMs: o.callTimeoutMs || 0,
      followRedirects: true,
      enableHttp2: o.enableHttp2 !== false,
      enableQuic: o.enableQuic !== false,
    };
  }

  get engine() { return this.options.engine; }

  newCall(request) {
    if (!request || !request.url) throw new CylIOException('invalid_argument', 'url is required');
    return new CylCall(this, request);
  }
}

module.exports = { CylHttpClient, CylCall, CylIOException, checkHostMappings, _resetWarned() { warned = false; } };
