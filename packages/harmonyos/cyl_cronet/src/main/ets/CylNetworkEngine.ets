// Unverified: written without DevEco Studio (2026-12-18).
import { CylRequest } from './CylRequest';
import { CylResponse } from './CylResponse';

/**
 * [EN] The network stack under `CylHttpClient`: `CylRcpEngine` (default, Remote Communication Kit) or `CylCurlEngine`
 * (HAR `cyl-curl-networking-engine-curl`). The same idea as `CYLNetworkEngine` on iOS and Android.
 * [CN] `CylHttpClient` 下层的网络引擎：RCP（默认）或 libcurl。
 */
export interface CylNetworkEngine {
  /** `RCP` or `libcurl`. */
  readonly name: string;

  /** Prepares one request; nothing is sent before `CylExchange.execute`. */
  newExchange(request: CylRequest, options: CylEngineOptions): CylExchange;
}

/** One request on one engine. `execute` is called once; `cancel` may come at any time. */
export interface CylExchange {
  /** Sends the request and reads the whole body. Rejects with `CylIOException` on a network error or after `cancel`. */
  execute(): Promise<CylResponse>;

  cancel(): void;
}

/** The client settings an engine applies to each request. */
export class CylEngineOptions {
  /** 0 means the engine's default. */
  readonly connectTimeoutMillis: number;
  readonly followRedirects: boolean;

  constructor(connectTimeoutMillis: number, followRedirects: boolean) {
    this.connectTimeoutMillis = connectTimeoutMillis;
    this.followRedirects = followRedirects;
  }
}

/** A network failure, cancel or call timeout. Messages: `Canceled`, `timeout`, `rcp error <c>: <m>`, `curl error <c>: <m>`. */
export class CylIOException extends Error {
  /** The engine's error code, 0 if none. */
  readonly code: number;

  constructor(message: string, code: number = 0) {
    super(message);
    this.name = 'CylIOException';
    this.code = code;
  }
}
