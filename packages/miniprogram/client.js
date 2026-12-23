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
    if (address.includes(':')) {
      const colons = address.split(':').length - 1;
      if (colons < 2 || !/^[0-9a-fA-F:.]+$/.test(address)) {
        throw new CylIOException('invalid_argument', `host mapping: "${address}" is not an IP address without a port`);
      }
    }
    out[host] = address;
  });
  return out;
}

/** UTF-8 in plain JavaScript: not every WeChat base library has TextDecoder. A lone surrogate becomes U+FFFD. */
function utf8Bytes(text) {
  const out = [];
  for (const ch of text) {
    let c = ch.codePointAt(0);
    if (c >= 0xd800 && c <= 0xdfff) c = 0xfffd;
    if (c < 0x80) out.push(c);
    else if (c < 0x800) out.push(0xc0 | (c >> 6), 0x80 | (c & 63));
    else if (c < 0x10000) out.push(0xe0 | (c >> 12), 0x80 | ((c >> 6) & 63), 0x80 | (c & 63));
    else out.push(0xf0 | (c >> 18), 0x80 | ((c >> 12) & 63), 0x80 | ((c >> 6) & 63), 0x80 | (c & 63));
  }
  return new Uint8Array(out);
}

/** Lenient: an invalid sequence becomes U+FFFD, a leading byte order mark is dropped. */
function utf8Text(buffer) {
  const bytes = new Uint8Array(buffer);
  let out = '';
  let i = 0;
  while (i < bytes.length) {
    const b = bytes[i++];
    let n = 0;
    let c = b;
    let min = 0;
    if (b >= 0x80) {
      if (b >= 0xc2 && b <= 0xdf) { n = 1; c = b & 31; min = 0x80; }
      else if (b >= 0xe0 && b <= 0xef) { n = 2; c = b & 15; min = 0x800; }
      else if (b >= 0xf0 && b <= 0xf4) { n = 3; c = b & 7; min = 0x10000; }
      else { out += '\ufffd'; continue; }
      let k = 0;
      for (; k < n && (bytes[i] & 0xc0) === 0x80; k++) c = (c << 6) | (bytes[i++] & 63);
      if (k < n || c < min || c > 0x10ffff || (c >= 0xd800 && c <= 0xdfff)) c = 0xfffd;
    }
    out += String.fromCodePoint(c);
  }
  return out.startsWith('\ufeff') ? out.slice(1) : out;
}

function headerLines(headers) {
  if (!headers) return [];
  return Array.isArray(headers) ? headers.map((p) => [p[0], p[1]]) : Object.keys(headers).map((n) => [n, headers[n]]);
}

/** `wx.request` takes one value per name: repeated names are joined (Cookie with "; ", the others with ", "). */
function headerObject(lines) {
  const out = {};
  for (const [name, value] of lines) {
    const separator = name.toLowerCase() === 'cookie' ? '; ' : ', ';
    out[name] = name in out ? out[name] + separator + value : value;
  }
  return out;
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
        timer = setTimeout(() => { this._timedOut = true; this._task?.abort?.(); }, o.callTimeoutMs);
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
        header: headerObject(headerLines(r.headers)),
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
          else reject(new CylIOException('network', err?.errMsg || 'request failed'));
        },
      });
    });
  }

  cancel() {
    if (this._canceled) return;
    this._canceled = true;
    this._task?.abort?.();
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
    if (!request?.url) throw new CylIOException('invalid_argument', 'url is required');
    return new CylCall(this, request);
  }
}

module.exports = { CylHttpClient, CylCall, CylIOException, checkHostMappings, _resetWarned() { warned = false; } };
