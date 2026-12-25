import { util } from '@kit.ArkTS';
import curl from 'libcylcurlnapi.so';
import { CurlArgs, CurlResult } from 'libcylcurlnapi.so';
import {
  CylCronet, CylEngineOptions, CylExchange, CylHeaders, CylHeadersBuilder, CylIOException, CylNetworkEngine, CylRequest,
  CylResponse, CylResponseBody
} from 'cyl-curl-networking';

export interface CylCurlEngineOptions {
  /** Host name to IP address (HTTPDNS) for every port and every redirect (`CURLOPT_CONNECT_TO`). */
  hostMappings?: Record<string, string>;
  /** CA certificates to trust, in PEM (`CURLOPT_CAINFO_BLOB`). Absent: the system's CA file (ran on an emulator). */
  caCertificatesPem?: string;
  /**
   * The read timeout: once connected, a transfer that sends and receives nothing for this long fails with
   * `curl error 28`. Milliseconds; default 60000, 0 means no limit. A negative value throws. Connecting is bounded by
   * the client's connect timeout.
   */
  readTimeoutMillis?: number;
  /** Try HTTP/3 first and fall back to HTTP/2 or 1.1. Default false: HTTP/2 over TCP. */
  http3?: boolean;
}

/**
 * [EN] The libcurl engine: curl with OpenSSL, nghttp2 and ngtcp2/nghttp3 (HTTP/1.1, HTTP/2, opt-in HTTP/3), built by
 * `scripts/build-libcurl-harmonyos.sh` and called through the Node-API module `libcylcurlnapi.so`.
 * Bodies are decoded (gzip, deflate). Create the engine once and share it.
 * [CN] libcurl 引擎：curl + OpenSSL + nghttp2 + ngtcp2/nghttp3（HTTP/3 需开启），经 Node-API 模块调用；响应体已解码。
 */
export class CylCurlEngine implements CylNetworkEngine {
  readonly name: string = 'libcurl';
  private readonly hostMappings: Record<string, string>;
  private readonly caCertificatesPem: string | undefined;
  private readonly connectTo: string[];
  private readonly readTimeoutMillis: number;
  private readonly http3: boolean;

  /** Throws `Error` for a host with `:` or white space, or an address with white space, brackets or `%`. */
  constructor(options?: CylCurlEngineOptions) {
    this.hostMappings = options?.hostMappings ?? {};
    this.caCertificatesPem = options?.caCertificatesPem;
    this.connectTo = connectToLines(this.hostMappings);
    this.readTimeoutMillis = options?.readTimeoutMillis ?? 60000;
    if (this.readTimeoutMillis < 0) {
      throw new Error('timeout < 0');
    }
    this.http3 = options?.http3 ?? false;
  }

  newExchange(request: CylRequest, options: CylEngineOptions): CylExchange {
    const args: CurlArgs = {
      url: encodeUrl(request.url),
      method: request.method,
      headers: curlHeaderLines(request),
      body: request.body === undefined ? undefined : request.body.bytes,
      connectTimeoutMs: options.connectTimeoutMillis,
      readTimeoutMs: this.readTimeoutMillis,
      followRedirects: options.followRedirects,
      caPem: this.caCertificatesPem,
      connectTo: this.connectTo,
      http3: this.http3,
    };
    return new CurlExchange(this.name, request, args);
  }

  /** curl's version line, for example `libcurl/8.24.0 OpenSSL/3.5.10 zlib/1.3 nghttp2/1.71.0`. */
  static version(): string {
    return curl.version();
  }
}

class CurlExchange implements CylExchange {
  private readonly engineName: string;
  private readonly request: CylRequest;
  private readonly args: CurlArgs;
  private taskId: number = -1;
  private canceled: boolean = false;

  constructor(engineName: string, request: CylRequest, args: CurlArgs) {
    this.engineName = engineName;
    this.request = request;
    this.args = args;
  }

  async execute(): Promise<CylResponse> {
    if (this.canceled) {
      throw new CylIOException('Canceled');
    }
    this.taskId = curl.create();
    let result: CurlResult;
    try {
      result = await curl.perform(this.taskId, this.args);
    } catch (e) {
      const message = (e as Error).message;
      const found = /^curl error (\d+)/.exec(message);
      const code = found === null ? 0 : parseInt(found[1], 10);
      // Curl error 42 is "aborted by callback", which is what cancel() causes.
      if (this.canceled || message === 'Canceled') {
        throw new CylIOException('Canceled', code);
      }
      throw new CylIOException(message, code);
    }
    const parsed = parseHeaders(result.headers);
    const body = new CylResponseBody(parsed.headers.get('Content-Type'), result.body);
    return new CylResponse(this.request, result.code, parsed.message, parsed.headers, body, result.url,
      protocolName(result.httpVersion), this.engineName);
  }

  cancel(): void {
    this.canceled = true;
    if (this.taskId >= 0) {
      curl.cancel(this.taskId);
    }
  }
}

class ParsedHeaders {
  readonly message: string;
  readonly headers: CylHeaders;

  constructor(message: string, headers: CylHeaders) {
    this.message = message;
    this.headers = headers;
  }
}

/**
 * `Name: value` lines for `CURLOPT_HTTPHEADER`. A request without `Content-Type` sends none (curl would add a form
 * type to a body), and `Expect: 100-continue` is turned off, as in OkHttp.
 */
function curlHeaderLines(request: CylRequest): string[] {
  const lines: string[] = [];
  request.headers.forEach((name: string, value: string) => {
    lines.push(value.length === 0 ? name + ';' : name + ': ' + value);
  });
  if (request.body !== undefined && request.headers.get('Content-Type') === undefined) {
    lines.push('Content-Type:');
  }
  if (request.headers.get('Expect') === undefined) {
    lines.push('Expect:');
  }
  // A server that compresses a range sends a piece of a gzip stream, which cannot be decoded.
  if (request.headers.get('Range') !== undefined && request.headers.get('Accept-Encoding') === undefined) {
    lines.push('Accept-Encoding: identity');
  }
  return lines;
}

/**
 * `host::address:` lines for `CURLOPT_CONNECT_TO` (every port, the same port), so redirects stay on the mapping.
 * IPv6 addresses are put in brackets. The same rule as the Android engine (`CYLCurlEngine.connectToLines`).
 */
function connectToLines(hostMappings: Record<string, string>): string[] {
  // Converted before the check, which lower-cases: that would turn a capital sigma into the final form.
  const converted: Record<string, string> = {};
  Object.keys(hostMappings).forEach((host: string) => {
    const ascii = asciiHost(host).toLowerCase();
    if (converted[ascii] !== undefined && converted[ascii] !== hostMappings[host]) {
      throw new Error('two addresses for one host: ' + host);
    }
    converted[ascii] = hostMappings[host];
  });
  const checked = CylCronet.checkHostMappings(converted);
  return Object.keys(checked).sort().map((host: string): string => {
    const address = checked[host];
    return host + '::' + (address.indexOf(':') >= 0 ? '[' + address + ']' : address) + ':';
  });
}

/**
 * The URL as curl needs it (as `CYLCurlEngine.encodeUrl` on Android): a space, a non-ASCII character or
 * another character a URL cannot hold becomes its UTF-8 percent escapes; an existing `%XX` and the URL's own delimiters
 * stay, and a non-ASCII host becomes punycode.
 */
function encodeUrl(url: string): string {
  const schemeEnd = url.indexOf('://') + 3;
  let authorityEnd = schemeEnd;
  while (authorityEnd < url.length && '/?#'.indexOf(url.charAt(authorityEnd)) < 0) {
    authorityEnd++;
  }
  const authority = url.substring(schemeEnd, authorityEnd);
  // OkHttp ends the authority at a backslash, curl does not: the two would connect to different hosts.
  // A space or control character has no place there either: a NUL would end the URL in the native code.
  if (/[\\\x00-\x20\x7f]/.test(authority)) {
    throw new CylIOException('invalid host: ' + authority);
  }
  const at = authority.lastIndexOf('@');
  const hostPort = authority.substring(at + 1);
  let portAt = hostPort.lastIndexOf(':');
  if (portAt <= hostPort.lastIndexOf(']')) {
    portAt = -1;
  }
  const host = portAt >= 0 ? hostPort.substring(0, portAt) : hostPort;
  // Without this, curl takes the host of "http:///name" from the path, past the check above.
  if (host.length === 0) {
    throw new CylIOException('invalid host: ' + authority);
  }
  let out = url.substring(0, schemeEnd) + authority.substring(0, at + 1) + asciiHost(host) + hostPort.substring(host.length);
  const rest: Uint8Array = new util.TextEncoder().encodeInto(url.substring(authorityEnd));
  const hex = '0123456789ABCDEF';
  for (let i = 0; i < rest.length; i++) {
    const c = rest[i];
    const ch = String.fromCharCode(c);
    if (c > 32 && c < 127 && '"<>\\^`{|}'.indexOf(ch) < 0) {
      out += ch;
    } else {
      out += '%' + hex.charAt(c >> 4) + hex.charAt(c & 15);
    }
  }
  return out;
}

/**
 * An ASCII host without percent escapes stays as it is (escapes are decoded first, as curl would). Another one is mapped as UTS #46 nontransitional does for the usual spellings, the rule
 * of OkHttp and the Android engine (NFKC, which also turns full-width letters and dots into plain ones; lower case; the
 * ideographic full stop separates labels; `ß` stays), and its non-ASCII labels become `xn--` punycode. This is not the
 * whole mapping table of the standard.
 *
 * The mapping can turn a compatibility character into a URL delimiter (`U+FF0F` into `/`, `U+FF20` into `@`, `U+2100`
 * into `a/c`) after the authority was cut out, so such a result is refused: curl would connect to another host.
 */
function asciiHost(host: string): string {
  // "[...%25zone]" stays.
  const escaped = host.indexOf('%') >= 0 && !host.startsWith('[');
  if (!escaped && isAscii(host)) {
    return host;
  }
  const decoded = escaped ? decodedHost(host) : host;
  // Code points the standard ignores: soft hyphen, zero width space, word joiner, variation selectors, BOM.
  const kept = decoded.replace(/[\u00ad\u200b\u2060\ufe00-\ufe0f\ufeff]/g, '');
  // toLowerCase would turn a capital sigma at the end of a word into the final form, which the standard does not.
  const mapped = kept.normalize('NFKC').replace(/\u03a3/g, '\u03c3').toLowerCase();
  const labels = mapped.split(/[.\u3002]/);
  const emptyLabel = labels.some((label: string, i: number): boolean => label.length === 0 && (i === 0 || i < labels.length - 1));
  if (emptyLabel || /[\x00-\x20\x7f-\x9f\/\\?#@:%\[\]<>^|"`{}]/.test(mapped)) {
    throw new CylIOException('invalid host: ' + host);
  }
  return labels.map((label: string): string => isAscii(label) ? label : 'xn--' + punycode(label))
    .join('.');
}

function decodedHost(host: string): string {
  try {
    return decodeURIComponent(host);
  } catch (e) {
    throw new CylIOException('invalid host: ' + host);
  }
}

function isAscii(text: string): boolean {
  for (let i = 0; i < text.length; i++) {
    if (text.charCodeAt(i) > 127) {
      return false;
    }
  }
  return true;
}

/** RFC 3492. */
function punycode(label: string): string {
  const points: number[] = [];
  for (let i = 0; i < label.length; i++) {
    const point = label.codePointAt(i) as number;
    points.push(point);
    if (point > 0xffff) {
      i++;
    }
  }
  let out = '';
  points.forEach((point: number) => {
    if (point < 128) {
      out += String.fromCharCode(point);
    }
  });
  const basic = out.length;
  let handled = basic;
  if (basic > 0) {
    out += '-';
  }
  let n = 128;
  let delta = 0;
  let bias = 72;
  while (handled < points.length) {
    let next = 0x7fffffff;
    points.forEach((point: number) => {
      if (point >= n && point < next) {
        next = point;
      }
    });
    delta += (next - n) * (handled + 1);
    n = next;
    for (let i = 0; i < points.length; i++) {
      if (points[i] < n) {
        delta++;
      }
      if (points[i] !== n) {
        continue;
      }
      let q = delta;
      for (let k = 36; ; k += 36) {
        const t = k <= bias ? 1 : (k >= bias + 26 ? 26 : k - bias);
        if (q < t) {
          break;
        }
        out += punycodeDigit(t + (q - t) % (36 - t));
        q = Math.floor((q - t) / (36 - t));
      }
      out += punycodeDigit(q);
      delta = handled === basic ? Math.floor(delta / 700) : Math.floor(delta / 2);
      delta += Math.floor(delta / (handled + 1));
      let k = 0;
      while (delta > 455) {
        delta = Math.floor(delta / 35);
        k += 36;
      }
      bias = k + Math.floor(36 * delta / (delta + 38));
      delta = 0;
      handled++;
    }
    delta++;
    n++;
  }
  return out;
}

function punycodeDigit(value: number): string {
  return 'abcdefghijklmnopqrstuvwxyz0123456789'.charAt(value);
}

/**
 * The status message and headers of the last response in curl's raw header lines (redirects and 1xx responses come
 * before it). The body is already decoded, so `Content-Encoding` and `Content-Length` are dropped, as OkHttp does.
 */
function parseHeaders(raw: string): ParsedHeaders {
  let message = '';
  let builder = new CylHeadersBuilder();
  raw.split(/\r\n|\n/).forEach((line: string) => {
    if (line.startsWith('HTTP/')) {
      const first = line.indexOf(' ');
      const second = first < 0 ? -1 : line.indexOf(' ', first + 1);
      message = second < 0 ? '' : line.substring(second + 1);
      builder = new CylHeadersBuilder();
    } else if (line.indexOf(':') > 0 && line.charCodeAt(0) > 32) {
      const colon = line.indexOf(':');
      try {
        builder.add(line.substring(0, colon).trim(), line.substring(colon + 1).trim());
      } catch (e) {
        // A header line the server sent with an invalid name is skipped.
      }
    }
  });
  let headers = builder.build();
  if (headers.get('Content-Encoding') !== undefined) {
    headers = headers.newBuilder().removeAll('Content-Encoding').removeAll('Content-Length').build();
  }
  return new ParsedHeaders(message, headers);
}

/** `CURL_HTTP_VERSION_*` from `CURLINFO_HTTP_VERSION`. */
function protocolName(version: number): string {
  switch (version) {
    case 1: return 'http/1.0';
    case 2: return 'http/1.1';
    case 3: return 'h2';
    case 30: return 'h3';
    default: return '';
  }
}
