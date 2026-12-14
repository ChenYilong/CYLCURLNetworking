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
