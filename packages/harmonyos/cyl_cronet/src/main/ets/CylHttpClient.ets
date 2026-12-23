// Unverified: written without DevEco Studio (2026-12-18).
import { CylEngineOptions, CylExchange, CylIOException, CylNetworkEngine } from './CylNetworkEngine';
import { CylRcpEngine } from './CylRcpEngine';
import { CylRequest } from './CylRequest';
import { CylResponse } from './CylResponse';

/**
 * [EN] An OkHttp-style client. The network engine is `CylRcpEngine` unless `CylHttpClientBuilder.engine` picks
 * another one; `newBuilder` switches engines and keeps the other settings. Every timeout is in milliseconds.
 * [CN] OkHttp 风格的客户端。默认引擎是 RCP，用 `engine()` 切换到 libcurl；超时单位都是毫秒。
 *
 * ```
 * const client = new CylHttpClientBuilder().engine(new CylCurlEngine()).build();
 * const response = await client.newCall(new CylRequestBuilder().url('https://example.com').build()).execute();
 * ```
 */
export class CylHttpClient {
  readonly engine: CylNetworkEngine;
  /** Default 10000; 0 means the engine's own default. */
  readonly connectTimeoutMillis: number;
  /**
   * The whole call, from start to the last body byte. Default 0: no limit (an engine's own read timeout still applies;
   * the libcurl engine's is 60 s unless `readTimeoutMillis` changes it).
   */
  readonly callTimeoutMillis: number;
  /** Default true. When false, a 3xx response is returned as it is. */
  readonly followRedirects: boolean;

  constructor(engine?: CylNetworkEngine, connectTimeoutMillis: number = 10000,
    callTimeoutMillis: number = 0, followRedirects: boolean = true) {
    this.engine = engine ?? CylRcpEngine.shared();
    this.connectTimeoutMillis = connectTimeoutMillis;
    this.callTimeoutMillis = callTimeoutMillis;
    this.followRedirects = followRedirects;
  }

  newCall(request: CylRequest): CylCall {
    return new RealCall(this, request);
  }

  newBuilder(): CylHttpClientBuilder {
    return new CylHttpClientBuilder(this);
  }
}

export class CylHttpClientBuilder {
  private engineValue: CylNetworkEngine | undefined = undefined;
  private connectTimeoutValue: number = 10000;
  private callTimeoutValue: number = 0;
  private followRedirectsValue: boolean = true;

  constructor(client?: CylHttpClient) {
    if (client !== undefined) {
      this.engineValue = client.engine;
      this.connectTimeoutValue = client.connectTimeoutMillis;
      this.callTimeoutValue = client.callTimeoutMillis;
      this.followRedirectsValue = client.followRedirects;
    }
  }

  /** RCP (default) or libcurl. */
  engine(engine: CylNetworkEngine): CylHttpClientBuilder {
    this.engineValue = engine;
    return this;
  }

  /** Milliseconds; a negative value throws. */
  connectTimeout(millis: number): CylHttpClientBuilder {
    if (millis < 0) {
      throw new Error('timeout < 0');
    }
    this.connectTimeoutValue = millis;
    return this;
  }

  /** Milliseconds; a negative value throws. */
  callTimeout(millis: number): CylHttpClientBuilder {
    if (millis < 0) {
      throw new Error('timeout < 0');
    }
    this.callTimeoutValue = millis;
    return this;
  }

  followRedirects(follow: boolean): CylHttpClientBuilder {
    this.followRedirectsValue = follow;
    return this;
  }

  build(): CylHttpClient {
    return new CylHttpClient(this.engineValue, this.connectTimeoutValue, this.callTimeoutValue,
      this.followRedirectsValue);
  }
}

/** One request, ready to run once. Like OkHttp's `Call`. */
export interface CylCall {
  request(): CylRequest;

  /** Rejects with `CylIOException` on failure, cancel or call timeout; a second call rejects with `Error('Already Executed')`. */
  execute(): Promise<CylResponse>;

  enqueue(callback: CylCallback): void;

  cancel(): void;

  isCanceled(): boolean;

  isExecuted(): boolean;
}

export interface CylCallback {
  onFailure(call: CylCall, e: CylIOException): void;

  onResponse(call: CylCall, response: CylResponse): void;
}

// Ported from RealCall in CYLHttpClient.kt.
class RealCall implements CylCall {
  private readonly client: CylHttpClient;
  private readonly requestValue: CylRequest;
  private executed: boolean = false;
  private canceled: boolean = false;
  private timedOut: boolean = false;
  private exchange: CylExchange | undefined = undefined;

  constructor(client: CylHttpClient, request: CylRequest) {
    this.client = client;
    this.requestValue = request;
  }

  request(): CylRequest {
    return this.requestValue;
  }

  execute(): Promise<CylResponse> {
    if (this.executed) {
      return Promise.reject(new Error('Already Executed'));
    }
    this.executed = true;
    return this.run();
  }

  enqueue(callback: CylCallback): void {
    if (this.executed) {
      throw new Error('Already Executed');
    }
    this.executed = true;
    this.run().then((response: CylResponse): void => {
      callback.onResponse(this, response);
    }, (e: Error): void => {
      callback.onFailure(this, e instanceof CylIOException ? e : new CylIOException(e.message));
    });
  }

  cancel(): void {
    this.canceled = true;
    if (this.exchange !== undefined) {
      this.exchange.cancel();
    }
  }

  isCanceled(): boolean {
    return this.canceled;
  }

  isExecuted(): boolean {
    return this.executed;
  }

  private async run(): Promise<CylResponse> {
    const exchange = this.client.engine.newExchange(this.requestValue,
      new CylEngineOptions(this.client.connectTimeoutMillis, this.client.followRedirects));
    this.exchange = exchange;
    // cancel() may have run before the exchange existed.
    if (this.canceled) {
      throw new CylIOException('Canceled');
    }
    let timer: number | undefined = undefined;
    if (this.client.callTimeoutMillis > 0) {
      timer = setTimeout((): void => {
        this.timedOut = true;
        exchange.cancel();
      }, this.client.callTimeoutMillis);
    }
    try {
      return await exchange.execute();
    } catch (e) {
      const error = e as Error;
      const code = error instanceof CylIOException ? error.code : 0;
      if (this.timedOut) {
        throw new CylIOException('timeout', code);
      }
      if (this.canceled && error.message !== 'Canceled') {
        throw new CylIOException('Canceled', code);
      }
      throw error instanceof CylIOException ? error : new CylIOException(error.message, code);
    } finally {
      if (timer !== undefined) {
        clearTimeout(timer);
      }
    }
  }
}
