// Unverified: written without DevEco Studio (2026-12-18).
import { util } from '@kit.ArkTS';
import { CylHeaders, CylHeadersBuilder } from './CylHeaders';

/** A request body held in memory. `contentType` is sent as `Content-Type` unless the request sets that header. */
export class CylRequestBody {
  readonly contentType: string | undefined;
  readonly bytes: ArrayBuffer;

  constructor(contentType: string | undefined, bytes: ArrayBuffer) {
    this.contentType = contentType;
    this.bytes = bytes;
  }

  /** A string becomes UTF-8 bytes. */
  static create(content: string | ArrayBuffer, contentType?: string): CylRequestBody {
    if (typeof content === 'string') {
      const encoded: Uint8Array = new util.TextEncoder().encodeInto(content);
      const copy = new Uint8Array(encoded.byteLength);
      copy.set(encoded);
      return new CylRequestBody(contentType, copy.buffer as ArrayBuffer);
    }
    return new CylRequestBody(contentType, content);
  }
}

/** An HTTP request. Build it with `CylRequestBuilder`, as with OkHttp's `Request.Builder`. */
export class CylRequest {
  readonly url: string;
  readonly method: string;
  /** The request's own headers, with `Content-Type` from `body` added when absent. */
  readonly headers: CylHeaders;
  /** The headers the request set itself: `newBuilder` starts from these, so a new body brings its own `Content-Type`. */
  readonly ownHeaders: CylHeaders;
  readonly body: CylRequestBody | undefined;

  constructor(url: string, method: string, headers: CylHeaders, body?: CylRequestBody) {
    this.url = url;
    this.method = method;
    this.body = body;
    this.ownHeaders = headers;
    const type = body === undefined ? undefined : body.contentType;
    if (type === undefined || headers.get('Content-Type') !== undefined) {
      this.headers = headers;
    } else {
      this.headers = headers.newBuilder().add('Content-Type', type).build();
    }
  }

  header(name: string): string | undefined {
    return this.headers.get(name);
  }

  newBuilder(): CylRequestBuilder {
    return new CylRequestBuilder(this);
  }

  toString(): string {
    return 'CylRequest{method=' + this.method + ', url=' + this.url + '}';
  }
}

export class CylRequestBuilder {
  private urlValue: string | undefined = undefined;
  private methodValue: string = 'GET';
  private bodyValue: CylRequestBody | undefined = undefined;
  private headersValue: CylHeadersBuilder = new CylHeadersBuilder();

  constructor(request?: CylRequest) {
    if (request !== undefined) {
      this.urlValue = request.url;
      this.methodValue = request.method;
      this.bodyValue = request.body;
      this.headersValue = request.ownHeaders.newBuilder();
    }
  }

  /** An `http` or `https` URL; anything else throws. */
  url(url: string): CylRequestBuilder {
    const index = url.indexOf('://');
    const scheme = index < 0 ? '' : url.substring(0, index).toLowerCase();
    if (scheme !== 'http' && scheme !== 'https') {
      throw new Error('expected an http or https URL: ' + url);
    }
    this.urlValue = url;
    return this;
  }

  header(name: string, value: string): CylRequestBuilder {
    this.headersValue.set(name, value);
    return this;
  }

  addHeader(name: string, value: string): CylRequestBuilder {
    this.headersValue.add(name, value);
    return this;
  }

  removeHeader(name: string): CylRequestBuilder {
    this.headersValue.removeAll(name);
    return this;
  }

  headers(headers: CylHeaders): CylRequestBuilder {
    this.headersValue = headers.newBuilder();
    return this;
  }

  get(): CylRequestBuilder {
    return this.method('GET');
  }

  head(): CylRequestBuilder {
    return this.method('HEAD');
  }

  post(body: CylRequestBody): CylRequestBuilder {
    return this.method('POST', body);
  }

  put(body: CylRequestBody): CylRequestBuilder {
    return this.method('PUT', body);
  }

  patch(body: CylRequestBody): CylRequestBuilder {
    return this.method('PATCH', body);
  }

  // If ArkTS rejects the method name `delete`, rename it to `deleteMethod` and note it in the docs.
  delete(body?: CylRequestBody): CylRequestBuilder {
    return this.method('DELETE', body);
  }

  method(method: string, body?: CylRequestBody): CylRequestBuilder {
    if (!/^[A-Za-z]+$/.test(method)) {
      throw new Error('invalid method: ' + method);
    }
    if (body !== undefined && (method === 'GET' || method === 'HEAD')) {
      throw new Error('method ' + method + ' must not have a body');
    }
    if (body === undefined && (method === 'POST' || method === 'PUT' || method === 'PATCH')) {
      throw new Error('method ' + method + ' must have a body');
    }
    this.methodValue = method;
    this.bodyValue = body;
    return this;
  }

  build(): CylRequest {
    if (this.urlValue === undefined) {
      throw new Error('url == null');
    }
    return new CylRequest(this.urlValue, this.methodValue, this.headersValue.build(), this.bodyValue);
  }
}
