// Unverified: written without DevEco Studio (2026-12-18).
import { util } from '@kit.ArkTS';
import { CylHeaders } from './CylHeaders';
import { CylRequest } from './CylRequest';

/** A response body read in full. */
export class CylResponseBody {
  readonly contentType: string | undefined;
  private readonly data: ArrayBuffer;

  constructor(contentType: string | undefined, data: ArrayBuffer) {
    this.contentType = contentType;
    this.data = data;
  }

  /** A copy of the bytes. */
  bytes(): ArrayBuffer {
    return this.data.slice(0);
  }

  /** The body as text, in the charset of `Content-Type` or UTF-8. */
  string(): string {
    let charset = 'utf-8';
    const type = this.contentType;
    if (type !== undefined) {
      const parts = type.split(';');
      for (let i = 1; i < parts.length; i++) {
        const part = parts[i].trim();
        if (part.toLowerCase().startsWith('charset=')) {
          charset = part.substring(8).trim().replace(/"/g, '').toLowerCase();
        }
      }
    }
    let decoder: util.TextDecoder;
    try {
      decoder = util.TextDecoder.create(charset);
    } catch (e) {
      decoder = util.TextDecoder.create('utf-8');
    }
    return decoder.decodeToString(new Uint8Array(this.data));
  }

  contentLength(): number {
    return this.data.byteLength;
  }
}

/**
 * An HTTP response, like OkHttp's `Response`. The body is already read. `url` is the final URL after redirects.
 * `protocol` is `http/1.1`, `h2`, `h3` or empty when the engine cannot tell. `engine` is the engine's name.
 */
export class CylResponse {
  readonly request: CylRequest;
  readonly code: number;
  readonly message: string;
  readonly headers: CylHeaders;
  readonly body: CylResponseBody;
  readonly url: string;
  readonly protocol: string;
  readonly engine: string;

  constructor(request: CylRequest, code: number, message: string, headers: CylHeaders,
    body: CylResponseBody, url: string, protocol: string, engine: string) {
    this.request = request;
    this.code = code;
    this.message = message;
    this.headers = headers;
    this.body = body;
    this.url = url;
    this.protocol = protocol;
    this.engine = engine;
  }

  get isSuccessful(): boolean {
    return this.code >= 200 && this.code <= 299;
  }

  get isRedirect(): boolean {
    return this.code === 300 || this.code === 301 || this.code === 302 || this.code === 303 ||
      this.code === 307 || this.code === 308;
  }

  header(name: string): string | undefined {
    return this.headers.get(name);
  }

  toString(): string {
    return 'CylResponse{engine=' + this.engine + ', protocol=' + this.protocol + ', code=' + this.code +
      ', url=' + this.url + '}';
  }
}
