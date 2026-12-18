// Unverified: written without DevEco Studio (2026-12-18).
import curl from 'libcylcurlnapi.so';
import { CurlArgs, CurlResult } from 'libcylcurlnapi.so';
import {
  CylEngineOptions, CylExchange, CylHeaders, CylHeadersBuilder, CylIOException, CylNetworkEngine, CylRequest,
  CylResponse, CylResponseBody
} from 'cyl-curl-networking';

export interface CylCurlEngineOptions {
  /** Host name to IP address, for any port: `CURLOPT_RESOLVE` lines are built per request from the URL's port. */
  hostMappings?: Record<string, string>;
  /** CA certificates to trust, in PEM (`CURLOPT_CAINFO_BLOB`). Absent: the system's CA file (path unverified). */
  caCertificatesPem?: string;
}

/**
 * [EN] The libcurl engine: curl with OpenSSL and nghttp2 (HTTP/1.1, HTTP/2), built by
 * `scripts/build-libcurl-harmonyos.sh` and called through the Node-API module `libcylcurlnapi.so`.
 * Bodies are decoded (gzip, deflate). Create the engine once and share it.
 * [CN] libcurl 引擎：curl + OpenSSL + nghttp2，经 Node-API 模块调用；响应体已解码。
 */
export class CylCurlEngine implements CylNetworkEngine {
  readonly name: string = 'libcurl';
  private readonly hostMappings: Record<string, string>;
  private readonly caCertificatesPem: string | undefined;

  constructor(options?: CylCurlEngineOptions) {
    this.hostMappings = options?.hostMappings ?? {};
    this.caCertificatesPem = options?.caCertificatesPem;
  }

  newExchange(request: CylRequest, options: CylEngineOptions): CylExchange {
    const args: CurlArgs = {
      url: request.url,
      method: request.method,
      headers: curlHeaderLines(request),
      body: request.body === undefined ? undefined : request.body.bytes,
      connectTimeoutMs: options.connectTimeoutMillis,
      followRedirects: options.followRedirects,
      caPem: this.caCertificatesPem,
      resolve: resolveLines(this.hostMappings, request.url),
    };
    return new CurlExchange(this.name, request, args);
  }

  /** curl's version line, for example `libcurl/8.17.0 OpenSSL/3.5.9 zlib/1.3 nghttp2/1.68.0`. */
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
  return lines;
}

/** `host:port:ip` for every mapping, for the port of the URL. IPv6 addresses are put in brackets. */
function resolveLines(hostMappings: Record<string, string>, url: string): string[] {
  const port = urlPort(url);
  return Object.keys(hostMappings).sort().map((host: string): string => {
    const ip = hostMappings[host];
    const address = ip.indexOf(':') >= 0 && !ip.startsWith('[') ? '[' + ip + ']' : ip;
    return host + ':' + port + ':' + address;
  });
}

function urlPort(url: string): number {
  const schemeEnd = url.indexOf('://');
  const secure = schemeEnd >= 0 && url.substring(0, schemeEnd).toLowerCase() === 'https';
  let authority = url.substring(schemeEnd + 3);
  const end = authority.search(/[/?#]/);
  if (end >= 0) {
    authority = authority.substring(0, end);
  }
  authority = authority.substring(authority.lastIndexOf('@') + 1);
  const colon = authority.lastIndexOf(':');
  if (colon >= 0 && colon > authority.lastIndexOf(']')) {
    const port = parseInt(authority.substring(colon + 1), 10);
    if (!isNaN(port)) {
      return port;
    }
  }
  return secure ? 443 : 80;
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
