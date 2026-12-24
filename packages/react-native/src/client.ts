/**
 * The OkHttp-style client for React Native. This TypeScript part is tested with a fake transport; the native bridges
 * are in android/src/engines and ios/Engines.
 *
 * Same shape as `CYLHttpClient` on Android and `CylHttpClient` on HarmonyOS: a client holds the engine and the
 * settings, `newCall(request)` returns a call that runs once and can be cancelled. The existing `CylCronet` API
 * (index.ts) is unchanged.
 */

/** Android: any of the three. iOS: the engine is chosen at build time by the Swift package trait; `okhttp` is rejected there. */
export type CylEngine = 'default' | 'okhttp' | 'libcurl' | 'cronet';

export type CylErrorCode =
  | 'invalid_argument'
  | 'not_started'
  | 'network'
  | 'canceled'
  | 'timeout'
  | 'already_executed'
  | 'unsupported';

export class CylIOException extends Error {
  constructor(public readonly code: CylErrorCode, message: string) {
    super(message);
    this.name = 'CylIOException';
  }
}

export interface CylClientOptions {
  /** Default `default`: OkHttp on Android, the trait's engine on iOS. */
  engine?: CylEngine;
  /** Host name to IP address (HTTPDNS). Same rules as Android and HarmonyOS, see `checkHostMappings`. */
  hostMappings?: Record<string, string>;
  /** 0 = the engine's default. Cronet has no connect timeout and ignores it. */
  connectTimeoutMs?: number;
  /** 0 = none. Enforced here: the call is cancelled and rejects with `timeout`. */
  callTimeoutMs?: number;
  followRedirects?: boolean;
}

export interface CylRequest {
  url: string;
  /** Default GET. */
  method?: string;
  headers?: Record<string, string> | Array<[string, string]>;
  /** UTF-8 text or bytes. */
  body?: string | Uint8Array;
}

export interface CylResponse {
  code: number;
  message: string;
  url: string;
  /** `http/1.1`, `h2`, `h3` or empty when the engine cannot tell. */
  protocol: string;
  /** The engine that sent the request: `OkHttp`, `libcurl` or `Cronet`. */
  engine: string;
  isSuccessful: boolean;
  headers: Array<[string, string]>;
  header(name: string): string | undefined;
  bytes(): Uint8Array;
  text(): string;
}

/** The native side. `execute` rejects with an object that has a `code` of `CylErrorCode`. */
export interface CylTransport {
  newClient(config: Required<CylClientOptions>): Promise<number>;
  execute(
    clientId: number,
    callId: number,
    url: string,
    method: string,
    headers: Array<[string, string]>,
    bodyBase64: string | null,
  ): Promise<{ code: number; message: string; url: string; protocol: string; engine: string; headers: Array<[string, string]>; bodyBase64: string }>;
  cancel(callId: number): Promise<void>;
  closeClient(clientId: number): Promise<void>;
}

/**
 * Same rules as `CYLCurlEngine` (Android) and `CylCronet.checkHostMappings` (HarmonyOS): a host may not be empty or
 * contain `:` or white space; an address may not be empty or have white space, brackets, a `%` zone or a port.
 * Host names are lower-cased. Returns the cleaned copy.
 */
export function checkHostMappings(hostMappings: Record<string, string> | undefined): Record<string, string> {
  const out: Record<string, string> = {};
  for (const [rawHost, address] of Object.entries(hostMappings ?? {})) {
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
  }
  return out;
}

declare function setTimeout(handler: () => void, ms: number): unknown;
declare function clearTimeout(id: unknown): void;
// The tsconfig has no DOM lib, so the two timer functions are declared above.
const B64 = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';

/** UTF-8 in plain JavaScript: not every Hermes version in the supported range has TextDecoder. A lone surrogate becomes U+FFFD. */
export function utf8Encode(text: string): Uint8Array {
  const out: number[] = [];
  for (const ch of text) {
    let c = ch.codePointAt(0) as number;
    if (c >= 0xd800 && c <= 0xdfff) c = 0xfffd;
    if (c < 0x80) out.push(c);
    else if (c < 0x800) out.push(0xc0 | (c >> 6), 0x80 | (c & 63));
    else if (c < 0x10000) out.push(0xe0 | (c >> 12), 0x80 | ((c >> 6) & 63), 0x80 | (c & 63));
    else out.push(0xf0 | (c >> 18), 0x80 | ((c >> 12) & 63), 0x80 | ((c >> 6) & 63), 0x80 | (c & 63));
  }
  return new Uint8Array(out);
}

/** For a lead byte of a multi-byte sequence: continuation count, first bits, smallest code point allowed. */
function leadByte(b: number): [number, number, number] | undefined {
  if (b >= 0xc2 && b <= 0xdf) return [1, b & 31, 0x80];
  if (b >= 0xe0 && b <= 0xef) return [2, b & 15, 0x800];
  if (b >= 0xf0 && b <= 0xf4) return [3, b & 7, 0x10000];
  return undefined;
}

/** Lenient: an invalid sequence becomes U+FFFD, a leading byte order mark is dropped. */
export function utf8Decode(bytes: Uint8Array): string {
  let out = '';
  let i = 0;
  while (i < bytes.length) {
    const b = bytes[i++];
    if (b < 0x80) { out += String.fromCodePoint(b); continue; }
    const lead = leadByte(b);
    if (!lead) { out += '\ufffd'; continue; }
    const [n, bits, min] = lead;
    let c = bits;
    let k = 0;
    for (; k < n && (bytes[i] & 0xc0) === 0x80; k++) c = (c << 6) | (bytes[i++] & 63);
    const bad = k < n || c < min || c > 0x10ffff || (c >= 0xd800 && c <= 0xdfff);
    out += String.fromCodePoint(bad ? 0xfffd : c);
  }
  return out.startsWith('\ufeff') ? out.slice(1) : out;
}

export function toBase64(bytes: Uint8Array): string {
  let out = '';
  for (let i = 0; i < bytes.length; i += 3) {
    const n = (bytes[i] << 16) | ((bytes[i + 1] ?? 0) << 8) | (bytes[i + 2] ?? 0);
    out += B64[(n >> 18) & 63] + B64[(n >> 12) & 63];
    out += i + 1 < bytes.length ? B64[(n >> 6) & 63] : '=';
    out += i + 2 < bytes.length ? B64[n & 63] : '=';
  }
  return out;
}

export function fromBase64(text: string): Uint8Array {
  let end = text.length;
  while (end > 0 && text[end - 1] === '=') end--;
  const clean = text.slice(0, end);
  const out = new Uint8Array(Math.floor((clean.length * 3) / 4));
  let o = 0;
  for (let i = 0; i < clean.length; i += 4) {
    const a = B64.indexOf(clean[i]);
    const b = B64.indexOf(clean[i + 1]);
    const c = i + 2 < clean.length ? B64.indexOf(clean[i + 2]) : -1;
    const d = i + 3 < clean.length ? B64.indexOf(clean[i + 3]) : -1;
    out[o++] = (a << 2) | (b >> 4);
    if (c >= 0) out[o++] = ((b & 15) << 4) | (c >> 2);
    if (d >= 0) out[o++] = ((c & 3) << 6) | d;
  }
  return out;
}

function headerLines(headers: CylRequest['headers']): Array<[string, string]> {
  if (!headers) return [];
  return Array.isArray(headers) ? headers.map(([n, v]) => [n, v]) : Object.entries(headers);
}

/** The checks of Android's `CYLRequest.Builder`, so a request fails the same way on every platform. */
export function checkRequest(request: CylRequest): void {
  const method = (request.method ?? 'GET').toUpperCase();
  const hasBody = request.body !== undefined && request.body !== null;
  let problem: string | undefined;
  if (!/^https?:\/\//i.test(request.url ?? '')) problem = `expected an http or https URL: ${request.url}`;
  else if (!/^[A-Z]+$/.test(method)) problem = `invalid method: ${method}`;
  else if (hasBody && (method === 'GET' || method === 'HEAD')) problem = `method ${method} must not have a body`;
  else if (!hasBody && ['POST', 'PUT', 'PATCH'].includes(method)) problem = `method ${method} must have a body`;
  if (problem) throw new CylIOException('invalid_argument', problem);
}

function toResponse(raw: Awaited<ReturnType<CylTransport['execute']>>): CylResponse {
  const data = fromBase64(raw.bodyBase64);
  const lines = raw.headers;
  return {
    code: raw.code, message: raw.message, url: raw.url, protocol: raw.protocol, engine: raw.engine,
    isSuccessful: raw.code >= 200 && raw.code < 300,
    headers: lines,
    header: (name) => [...lines].reverse().find(([n]) => n.toLowerCase() === name.toLowerCase())?.[1],
    bytes: () => data.slice(),
    text: () => utf8Decode(data),
  };
}

export class CylCall {
  private executed = false;
  private canceled = false;
  private timedOut = false;
  private readonly callId: number;
  private static next = 1;

  constructor(private readonly client: CylHttpClient, readonly request: CylRequest) {
    this.callId = CylCall.next++;
  }

  isExecuted(): boolean { return this.executed; }
  isCanceled(): boolean { return this.canceled; }

  /** Runs the call once. Rejects with `CylIOException` (`network`, `canceled`, `timeout`, ...). */
  async execute(): Promise<CylResponse> {
    if (this.executed) throw new CylIOException('already_executed', 'a call runs once; make a new one');
    this.executed = true;
    if (this.canceled) throw new CylIOException('canceled', 'canceled');
    const { transport, clientId, options } = this.client.internals();
    let timer: unknown;
    // Rejects on its own: the native cancel is asynchronous and can take a moment (a transfer in DNS or connect), and it must
    // not delay the timeout.
    const expired = new Promise<never>((_, reject) => {
      if (options.callTimeoutMs > 0) {
        timer = setTimeout(() => {
          this.timedOut = true;
          void transport.cancel(this.callId);
          reject(new CylIOException('timeout', 'call timed out'));
        }, options.callTimeoutMs);
      }
    });
    try {
      const body = this.request.body;
      const bytes = typeof body === 'string' ? utf8Encode(body) : body;
      const send = async () => {
        const id = await clientId();
        // cancel() or the timer may have run while the native client was being made: the native side does not know
        // this call yet, so it must not be sent.
        if (this.timedOut) throw new CylIOException('timeout', 'call timed out');
        if (this.canceled) throw new CylIOException('canceled', 'canceled');
        return transport.execute(
          id, this.callId, this.request.url, (this.request.method ?? 'GET').toUpperCase(),
          headerLines(this.request.headers), bytes ? toBase64(bytes) : null,
        );
      };
      const raw = await Promise.race([send(), expired]);
      return toResponse(raw);
    } catch (e) {
      throw this.failure(e);
    } finally {
      if (timer) clearTimeout(timer);
    }
  }

  private failure(e: unknown): CylIOException {
    if (e instanceof CylIOException) return e;
    const code = (e as { code?: string })?.code;
    if (this.timedOut) return new CylIOException('timeout', 'call timed out');
    if (this.canceled || code === 'canceled') return new CylIOException('canceled', 'canceled');
    return new CylIOException((code as CylErrorCode) ?? 'network', (e as Error)?.message ?? 'request failed');
  }

  cancel(): void {
    if (this.canceled) return;
    this.canceled = true;
    if (this.executed) void this.client.internals().transport.cancel(this.callId);
  }
}

export class CylHttpClient {
  private id: Promise<number> | undefined;
  private readonly config: Required<CylClientOptions>;

  /** Pass the transport the package provides (see `createClient` in index.ts), or a fake in tests. */
  constructor(private readonly transport: CylTransport, options: CylClientOptions = {}) {
    this.config = {
      engine: options.engine ?? 'default',
      hostMappings: checkHostMappings(options.hostMappings),
      connectTimeoutMs: options.connectTimeoutMs ?? 10_000,
      callTimeoutMs: options.callTimeoutMs ?? 0,
      followRedirects: options.followRedirects ?? true,
    };
  }

  get engine(): CylEngine { return this.config.engine; }

  newCall(request: CylRequest): CylCall {
    checkRequest(request);
    return new CylCall(this, request);
  }

  /** Releases the native client. Calls already sent keep running; cancel them first if needed. */
  async close(): Promise<void> {
    const pending = this.id;
    this.id = undefined;
    const id = await pending?.catch(() => undefined);
    if (id !== undefined) await this.transport.closeClient(id);
  }

  /** @internal */
  internals() {
    return {
      transport: this.transport,
      options: this.config,
      clientId: () =>
        (this.id ??= this.transport.newClient(this.config).catch((e: unknown) => {
          this.id = undefined; // a failed start is not kept: the next call tries again
          throw e;
        })),
    };
  }
}
