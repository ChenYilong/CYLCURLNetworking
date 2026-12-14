/**
 * The CYLCronet API for HarmonyOS NEXT.
 *
 * Cronet has no HarmonyOS build, and HarmonyOS NEXT runs no Android code, so this wrapper uses the system's
 * Remote Communication Kit (RCP) instead. IP direct connection uses RCP's static DNS rules: the connection goes to the
 * mapped IP while TLS still checks the certificate against the host name in the URL.
 *
 * NOT COMPILED OR RUN: written without DevEco Studio or a HarmonyOS SDK. Check the RCP names below against the SDK
 * before use (rcp.createSession, requestConfiguration.dns.dnsRules, rcp.Request, Response.effectiveUrl).
 */
import { rcp } from '@kit.RemoteCommunicationKit';

export interface CylCronetOptions {
  enableQuic?: boolean;   // RCP decides the protocol itself; kept for API parity.
  enableHttp2?: boolean;  // as above
  enableBrotli?: boolean; // as above
  userAgent?: string;
  /** Host name to IP address, for example from HTTPDNS. */
  hostMappings?: Record<string, string>;
}

export interface CylCronetRequest {
  method?: string;
  headers?: Record<string, string>;
  body?: ArrayBuffer | string;
}

export interface CylCronetResponse {
  url: string;
  status: number;
  headers: Record<string, string>;
  body: ArrayBuffer;
}

export class CylCronet {
  private static session: rcp.Session | null = null;
  private static options: CylCronetOptions = {};

  /** Starts the session. Call once before request(). */
  static start(options: CylCronetOptions = {}): void {
    CylCronet.options = options;
    CylCronet.rebuild();
  }

  /**
   * Replaces the host-to-IP mapping. Like Android, this builds a new session. The old session is closed at once,
   * which may cancel requests still running on it.
   */
  static setHostMappings(hostMappings: Record<string, string>): void {
    CylCronet.options.hostMappings = hostMappings;
    CylCronet.rebuild();
  }

  static async request(url: string, init: CylCronetRequest = {}): Promise<CylCronetResponse> {
    const session = CylCronet.session;
    if (session === null) {
      throw new Error('CylCronet.start() has not been called');
    }
    const headers: rcp.RequestHeaders = {};
    const given = init.headers ?? {};
    Object.keys(given).forEach((k: string) => {
      headers[k] = given[k];
    });
    const req = new rcp.Request(url, init.method ?? 'GET', headers, init.body);
    const res = await session.fetch(req);
    const out: Record<string, string> = {};
    const rh = res.headers ?? {};
    Object.keys(rh).forEach((k: string) => {
      const v = rh[k];
      out[k] = Array.isArray(v) ? (v as string[]).join(', ') : String(v);
    });
    return {
      url: res.effectiveUrl?.toString() ?? url,
      status: res.statusCode,
      headers: out,
      body: res.body ?? new ArrayBuffer(0),
    };
  }

  /** RCP static DNS rules for a host map: one rule per host, IPv4 or IPv6. */
  static dnsRules(hostMappings: Record<string, string>): rcp.StaticDnsRules {
    return Object.keys(hostMappings).sort().map((host: string): rcp.StaticDnsRule => ({
      host: host,
      port: 443,
      ipAddresses: [hostMappings[host]],
    }));
  }

  private static rebuild(): void {
    const old = CylCronet.session;
    const config: rcp.SessionConfiguration = {
      headers: CylCronet.options.userAgent ? { 'user-agent': CylCronet.options.userAgent } : undefined,
      requestConfiguration: {
        dns: { dnsRules: CylCronet.dnsRules(CylCronet.options.hostMappings ?? {}) },
      },
    };
    CylCronet.session = rcp.createSession(config);
    old?.close();
  }
}
