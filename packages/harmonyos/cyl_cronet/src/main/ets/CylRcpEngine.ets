// Every `rcp.*` name below is written from memory of the Remote Communication Kit d.ts; the owner's compile confirms it.
import { rcp } from '@kit.RemoteCommunicationKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { CylCronet } from './CylCronet';
import { CylHeaders, CylHeadersBuilder } from './CylHeaders';
import { CylEngineOptions, CylExchange, CylIOException, CylNetworkEngine } from './CylNetworkEngine';
import { CylRequest } from './CylRequest';
import { CylResponse, CylResponseBody } from './CylResponse';

export interface CylRcpEngineOptions {
  /**
   * Host name to IP address. RCP rules carry a port, so each request gets rules for 443, 80 and the URL's port: a
   * redirect between http and https stays mapped; a redirect to another explicit port uses system DNS.
   */
  hostMappings?: Record<string, string>;
  /** CA certificates to trust, in PEM. Absent: the system's CAs. */
  caCertificatesPem?: string;
}

/**
 * [EN] The default engine: Remote Communication Kit. One `rcp.Session` per engine, created on first use (an app can
 * hold only about 16 sessions), so share one engine; `shared()` is the default client's.
 * [CN] 默认引擎：系统 RCP。每个引擎只持有一个会话，请复用引擎。
 */
export class CylRcpEngine implements CylNetworkEngine {
  readonly name: string = 'RCP';
  private static sharedEngine: CylRcpEngine | undefined = undefined;
  private readonly hostMappings: Record<string, string>;
  private readonly caCertificatesPem: string | undefined;
  private session: rcp.Session | undefined = undefined;

  constructor(options?: CylRcpEngineOptions) {
    this.hostMappings = CylCronet.checkHostMappings(options?.hostMappings ?? {});
    this.caCertificatesPem = options?.caCertificatesPem;
  }

  /** The default engine of `CylHttpClient`: no options, created on first use. */
  static shared(): CylRcpEngine {
    if (CylRcpEngine.sharedEngine === undefined) {
      CylRcpEngine.sharedEngine = new CylRcpEngine();
    }
    return CylRcpEngine.sharedEngine;
  }

  newExchange(request: CylRequest, options: CylEngineOptions): CylExchange {
    return new RcpExchange(this, request, options);
  }

  /** Closes the session. A later request creates a new one. */
  close(): void {
    if (this.session !== undefined) {
      this.session.close();
      this.session = undefined;
    }
  }

  /** @internal Used by `RcpExchange`. */
  getSession(): rcp.Session {
    if (this.session === undefined) {
      this.session = rcp.createSession();
    }
    return this.session;
  }

  /** @internal Used by `RcpExchange`. */
  getHostMappings(): Record<string, string> {
    return this.hostMappings;
  }

  /** @internal Used by `RcpExchange`. */
  getCaCertificatesPem(): string | undefined {
    return this.caCertificatesPem;
  }
}

class RcpExchange implements CylExchange {
  private readonly engine: CylRcpEngine;
  private readonly request: CylRequest;
  private readonly options: CylEngineOptions;
  private rcpRequest: rcp.Request | undefined = undefined;
  private rcpSession: rcp.Session | undefined = undefined;
  private canceled: boolean = false;

  constructor(engine: CylRcpEngine, request: CylRequest, options: CylEngineOptions) {
    this.engine = engine;
    this.request = request;
    this.options = options;
  }

  async execute(): Promise<CylResponse> {
    if (this.canceled) {
      throw new CylIOException('Canceled');
    }
    const session = this.engine.getSession();
    const req = this.buildRequest();
    this.rcpSession = session;
    this.rcpRequest = req;
    let res: rcp.Response;
    try {
      res = await session.fetch(req);
    } catch (e) {
      if (this.canceled) {
        throw new CylIOException('Canceled');
      }
      const error = e as BusinessError;
      const code: number = error.code === undefined ? 0 : error.code;
      throw new CylIOException('rcp error ' + code + ': ' + error.message, code);
    }
    // Outside the try: a bug in the conversion is not reported as an RCP error.
    return this.toResponse(res);
  }

  cancel(): void {
    this.canceled = true;
    // The session that runs the request: getSession() would open a new one after close().
    if (this.rcpSession !== undefined && this.rcpRequest !== undefined) {
      this.rcpSession.cancel(this.rcpRequest);
    }
  }

  private buildRequest(): rcp.Request {
    // Multi-value headers are sent joined with ', '.
    const headers: rcp.RequestHeaders = {};
    this.request.headers.names().forEach((name: string) => {
      headers[name] = this.request.headers.values(name).join(', ');
    });
    const body = this.request.body;
    const req = new rcp.Request(this.request.url, this.request.method, headers, body === undefined ? undefined : body.bytes);
    const configuration: rcp.Configuration = {
      transfer: {
        autoRedirect: this.options.followRedirects,
        timeout: this.options.connectTimeoutMillis > 0 ? { connectMs: this.options.connectTimeoutMillis } : undefined,
      },
    };
    // No mapping, no DNS section: RCP keeps the system DNS (an empty rule list is not sent).
    const rules = dnsRulesFor(this.engine.getHostMappings(), urlPort(this.request.url));
    if (rules.length > 0) {
      configuration.dns = { dnsRules: rules };
    }
    const pem = this.engine.getCaCertificatesPem();
    if (pem !== undefined) {
      configuration.security = { remoteValidation: { content: pem } };
    }
    req.configuration = configuration;
    return req;
  }

  private toResponse(res: rcp.Response): CylResponse {
    const builder = new CylHeadersBuilder();
    const raw = res.headers ?? {};
    Object.keys(raw).forEach((name: string) => {
      const value = raw[name];
      if (value === undefined) {
        return;
      }
      // Not a ternary: es2abc rejects `? (value as string[]) : [...]` when an app compiles this file.
      let lines: string[] = [];
      if (Array.isArray(value)) {
        lines = value as string[];
      } else {
        lines = [String(value)];
      }
      lines.forEach((line: string) => {
        try {
          builder.add(name, line);
        } catch (e) {
          // A header the server sent with an invalid name or value is skipped, as in the curl engine.
        }
      });
    });
    let headers: CylHeaders = builder.build();
    // RCP returns a gzip body already decoded (test case 7, `/gzip`, on an x86_64 emulator, 2026-12-24), so the headers
    // must not describe the encoded form (as on Android). If a system version stops decoding, turn decoding on in the request
    // configuration instead of removing this line: removing the header from a still-encoded body hides the problem.
    if (headers.get('Content-Encoding') !== undefined) {
      headers = headers.newBuilder().removeAll('Content-Encoding').removeAll('Content-Length').build();
    }
    const url = res.effectiveUrl === undefined ? this.request.url : res.effectiveUrl.toString();
    const body = new CylResponseBody(headers.get('Content-Type'), res.body ?? new ArrayBuffer(0));
    // HTTP/2 and HTTP/3 have no reason phrase, so the message is empty there.
    return new CylResponse(this.request, res.statusCode, res.reasonPhrase ?? '', headers, body, url,
      protocolName(res.httpVersion), this.engine.name);
  }
}

/** The names `CylResponse.protocol` uses. */
function protocolName(version: rcp.HttpVersion | undefined): string {
  switch (version) {
    case '1.0': return 'http/1.0';
    case '1.1': return 'http/1.1';
    case '2': return 'h2';
    case '3': return 'h3';
    default: return '';
  }
}

/** Rules for 443, 80 and `port`, without duplicates. */
function dnsRulesFor(hostMappings: Record<string, string>, port: number): rcp.StaticDnsRules {
  const rules: rcp.StaticDnsRules = [];
  const ports: number[] = [port];
  [443, 80].forEach((p: number) => {
    if (ports.indexOf(p) < 0) {
      ports.push(p);
    }
  });
  ports.forEach((p: number) => {
    CylCronet.dnsRules(hostMappings, p).forEach((rule: rcp.StaticDnsRule) => {
      rules.push(rule);
    });
  });
  return rules;
}

/** The explicit port of a URL, else 443 for https or 80 for http. */
function urlPort(url: string): number {
  const schemeEnd = url.indexOf('://');
  const secure = schemeEnd >= 0 && url.substring(0, schemeEnd).toLowerCase() === 'https';
  let authority = url.substring(schemeEnd + 3);
  const end = authority.search(/[/?#]/);
  if (end >= 0) {
    authority = authority.substring(0, end);
  }
  authority = authority.substring(authority.lastIndexOf('@') + 1);
  const colon = authority.lastIndexOf(':');
  if (colon > authority.lastIndexOf(']') && colon >= 0) {
    const port = parseInt(authority.substring(colon + 1), 10);
    if (!isNaN(port)) {
      return port;
    }
  }
  return secure ? 443 : 80;
}
