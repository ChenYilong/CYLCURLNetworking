export interface CylCronetOptions {
  enableQuic?: boolean;
  enableHttp2?: boolean;
  enableBrotli?: boolean;
  /** Ignored: WeChat does not let a mini program set the User-Agent header. */
  userAgent?: string;
  /** Not supported in mini programs: logs a warning and is ignored. */
  hostMappings?: Record<string, string>;
}
export interface CylCronetResponse {
  url: string;
  status: number;
  headers: Record<string, string>;
  body: ArrayBuffer;
}
export function start(options?: CylCronetOptions): Promise<void>;
export function setHostMappings(hostMappings: Record<string, string>): Promise<void>;
export function request(
  url: string,
  init?: { method?: string; headers?: Record<string, string>; body?: string | ArrayBuffer | object },
): Promise<CylCronetResponse>;

/** The OkHttp-style client (tested against a mocked `wx`, and run in the WeChat DevTools simulator; not run on a phone). Only the `wx.request` engine exists here. */
export interface CylClientOptions {
  /** 'default' or 'wx'. 'okhttp', 'libcurl' and 'cronet' throw `unsupported`. */
  engine?: 'default' | 'wx' | 'okhttp' | 'libcurl' | 'cronet';
  /** Checked like on the other platforms, then ignored with one warning. */
  hostMappings?: Record<string, string>;
  /** Ignored. */
  connectTimeoutMs?: number;
  /** 0 = none. */
  callTimeoutMs?: number;
  /** `false` throws `unsupported`: WeChat always follows redirects. */
  followRedirects?: boolean;
  enableHttp2?: boolean;
  enableQuic?: boolean;
}
export interface CylRequest {
  url: string;
  method?: string;
  headers?: Record<string, string> | Array<[string, string]>;
  body?: string | ArrayBuffer;
}
export interface CylResponse {
  code: number;
  message: string;
  url: string;
  protocol: string;
  engine: string;
  isSuccessful: boolean;
  headers: Array<[string, string]>;
  header(name: string): string | undefined;
  bytes(): Uint8Array;
  text(): string;
}
export type CylErrorCode = 'invalid_argument' | 'network' | 'canceled' | 'timeout' | 'already_executed' | 'unsupported';
export class CylIOException extends Error {
  code: CylErrorCode;
}
export class CylCall {
  readonly request: CylRequest;
  execute(): Promise<CylResponse>;
  cancel(): void;
  isExecuted(): boolean;
  isCanceled(): boolean;
}
export class CylHttpClient {
  constructor(options?: CylClientOptions);
  readonly engine: string;
  newCall(request: CylRequest): CylCall;
}
export function checkHostMappings(hostMappings?: Record<string, string>): Record<string, string>;
