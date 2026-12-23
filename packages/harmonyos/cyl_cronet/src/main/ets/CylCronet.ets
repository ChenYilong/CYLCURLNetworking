/**
 * The CYLCronet API for HarmonyOS NEXT.
 *
 * Cronet has no HarmonyOS build, and HarmonyOS NEXT runs no Android code, so this wrapper uses the system's
 * Remote Communication Kit (RCP) instead. IP direct connection uses RCP's static DNS rules: the connection goes to the
 * mapped IP while TLS still checks the certificate against the host name in the URL.
 *
 * Requests and the DNS rules ran on a HarmonyOS emulator (2026-12-15), not on a real device.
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

  /** Starts the session. Call once before request(). Throws for a bad host mapping, as `setHostMappings` does. */
  static start(options: CylCronetOptions = {}): void {
    CylCronet.options = {
      enableQuic: options.enableQuic,
      enableHttp2: options.enableHttp2,
      enableBrotli: options.enableBrotli,
      userAgent: options.userAgent,
      hostMappings: CylCronet.checkHostMappings(options.hostMappings ?? {}),
    };
    CylCronet.rebuild();
  }

  /**
   * Replaces the host-to-IP mapping. Like Android, this builds a new session. The old session is closed at once,
   * which may cancel requests still running on it.
   */
  static setHostMappings(hostMappings: Record<string, string>): void {
    CylCronet.options.hostMappings = CylCronet.checkHostMappings(hostMappings);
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

  /**
   * The host map with lower-case host names; throws for a host that is empty or has a ':' or a space, and for an address
   * that is empty, has a space, a bracket or a '%' zone, or has a ':' without being an IPv6 address (`1.2.3.4:8443`).
   * Both engines use it, so they accept the same maps (the same rule as the Android engine).
   */
  static checkHostMappings(hostMappings: Record<string, string>): Record<string, string> {
    const checked: Record<string, string> = {};
    Object.keys(hostMappings).forEach((host: string) => {
      const address = hostMappings[host];
      if (host.length === 0 || /[:\s]/.test(host)) {
        throw new Error('invalid host: ' + host);
      }
      if (address.length === 0 || /[\s\[\]%]/.test(address)) {
        throw new Error('invalid address: ' + address);
      }
      if (address.indexOf(':') >= 0 && (address.split(':').length < 3 || !/^[0-9a-fA-F:.]+$/.test(address))) {
        throw new Error('invalid IPv6 address: ' + address);
      }
      checked[host.toLowerCase()] = address;
    });
    return checked;
  }

  /** RCP static DNS rules for a host map: one rule per host, IPv4 or IPv6, for `port` (default 443). */
  static dnsRules(hostMappings: Record<string, string>, port: number = 443): rcp.StaticDnsRules {
    return Object.keys(hostMappings).sort().map((host: string): rcp.StaticDnsRule => ({
      host: host,
      port: port,
      ipAddresses: [hostMappings[host]],
    }));
  }

  private static rebuild(): void {
    const old = CylCronet.session;
    // Without a mapping the session carries no DNS section at all, so the system DNS stays in charge.
    const rules = CylCronet.dnsRules(CylCronet.options.hostMappings ?? {});
    const config: rcp.SessionConfiguration = {
      headers: CylCronet.options.userAgent ? { 'user-agent': CylCronet.options.userAgent } : undefined,
      requestConfiguration: rules.length > 0 ? { dns: { dnsRules: rules } } : undefined,
    };
    CylCronet.session = rcp.createSession(config);
    old?.close();
  }
}
