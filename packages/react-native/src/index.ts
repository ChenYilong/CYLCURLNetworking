/**
 * Cronet (Chromium's network stack) for React Native, with IP direct connection.
 *
 * A thin wrapper: on Android it calls `io.github.chenyilong:cyl-curl-networking-cronet`, on iOS the `CYLCronet` product of the
 * CYLCURLNetworking Swift package. Both are built from the binaries in https://github.com/ChenYilong/CYLCURLNetworking.
 */
import { NativeModules } from 'react-native';
import { CylHttpClient, CylIOException, type CylClientOptions, type CylTransport } from './client';

/** Engine options. The same fields exist in every platform wrapper. */
export interface CylCronetOptions {
  enableQuic?: boolean;
  enableHttp2?: boolean;
  enableBrotli?: boolean;
  userAgent?: string;
  /** Host name to IP address, for example from HTTPDNS. TLS still uses the host name for SNI and certificate checks. */
  hostMappings?: Record<string, string>;
}

export interface CylCronetRequest {
  method?: string;
  headers?: Record<string, string>;
  /** Request body, base64-encoded (the bridge carries strings, not bytes). */
  bodyBase64?: string;
}

/** A finished response. A repeated header's values are joined with ", ". */
export interface CylCronetResponse {
  url: string;
  status: number;
  headers: Record<string, string>;
  /** Response body, base64-encoded. */
  bodyBase64: string;
}

interface NativeCylCronet {
  start(options: Required<Omit<CylCronetOptions, 'userAgent'>> & { userAgent: string | null }): Promise<null>;
  setHostMappings(hostMappings: Record<string, string>): Promise<null>;
  request(url: string, method: string, headers: Record<string, string>, bodyBase64: string | null): Promise<CylCronetResponse>;
}

function native(): NativeCylCronet {
  const module = (NativeModules as Record<string, unknown>).CylCronet as NativeCylCronet | undefined;
  if (!module) {
    throw new Error('cyl-curl-networking-react-native: the native module is not linked. Rebuild the app after installing.');
  }
  return module;
}

/** Fills in the defaults, so both native sides receive every field. */
export function normalizeOptions(options: CylCronetOptions = {}) {
  return {
    enableQuic: options.enableQuic ?? true,
    enableHttp2: options.enableHttp2 ?? true,
    enableBrotli: options.enableBrotli ?? true,
    userAgent: options.userAgent ?? null,
    hostMappings: options.hostMappings ?? {},
  };
}

const CylCronet = {
  /** Starts Cronet. Call once before `request`. */
  async start(options?: CylCronetOptions): Promise<void> {
    await native().start(normalizeOptions(options));
  },

  /**
   * Replaces the host-to-IP mapping, for example when HTTPDNS answers. iOS changes the running engine; Android builds
   * a new engine (new requests start without the old engine's open connections).
   */
  async setHostMappings(hostMappings: Record<string, string>): Promise<void> {
    await native().setHostMappings(hostMappings);
  },

  /** Sends one request through Cronet. Redirects are followed. A network error rejects with code `network`. */
  request(url: string, init: CylCronetRequest = {}): Promise<CylCronetResponse> {
    return native().request(url, init.method ?? 'GET', init.headers ?? {}, init.bodyBase64 ?? null);
  },
};

export default CylCronet;

// The OkHttp-style client with a switchable engine (additive: nothing above changed).
export * from './client';

/** A client over the native module `CylHttpClient` (Android: Gradle property `cylEnginesVersion`; iOS: the package trait). */
export function createClient(options?: CylClientOptions): CylHttpClient {
  const module = (NativeModules as Record<string, unknown>).CylHttpClient as CylTransport | undefined;
  if (!module) {
    throw new CylIOException(
      'unsupported',
      'cyl-curl-networking-react-native: the CylHttpClient native module is not linked. On Android set the Gradle property cylEnginesVersion, on iOS the environment variable CYL_NETWORKING_ENGINES, see docs/Usage-ReactNative.md.',
    );
  }
  return new CylHttpClient(module, options);
}
