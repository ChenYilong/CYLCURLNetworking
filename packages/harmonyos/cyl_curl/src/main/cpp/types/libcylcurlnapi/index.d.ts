export interface CurlArgs {
  url: string;
  method: string;
  /** `Name: value` lines for CURLOPT_HTTPHEADER. */
  headers: string[];
  body?: ArrayBuffer;
  connectTimeoutMs: number;
  /** Once connected, a transfer that sends and receives nothing for this long fails; 0: no limit. */
  readTimeoutMs: number;
  followRedirects: boolean;
  /** CA certificates in PEM; absent: the system path. */
  caPem?: string;
  /** `host::address:` lines for CURLOPT_CONNECT_TO (the mapped host on every port, also after redirects). */
  connectTo: string[];
  /** HTTP/3 first, with curl's own fallback. */
  http3?: boolean;
}

export interface CurlResult {
  code: number;
  url: string;
  /** Raw header lines, latin1. */
  headers: string;
  body: ArrayBuffer;
  /** CURL_HTTP_VERSION_* */
  httpVersion: number;
}

/** A new task id. */
export const create: () => number;
/** Rejects with Error('curl error <code>: <message>'), or Error('Canceled') after cancel. */
export const perform: (id: number, args: CurlArgs) => Promise<CurlResult>;
/** An unknown id is a no-op. */
export const cancel: (id: number) => void;
export const version: () => string;
