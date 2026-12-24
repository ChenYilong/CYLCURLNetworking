// Only the members CylRcpEngine and CylCronet use. The same sources compile against the real kit in DevEco (2026-12-24).
// Checks the code's internal consistency, not the real SDK names (the owner's DevEco compile does that).
declare module '@kit.RemoteCommunicationKit' {
  namespace rcp {
    type RequestHeaders = Record<string, string | string[] | undefined>;
    type ResponseHeaders = Record<string, string | string[] | undefined>;
    interface StaticDnsRule { host: string; port?: number; ipAddresses: string[]; }
    type StaticDnsRules = Array<StaticDnsRule>;
    interface DnsConfiguration { dnsRules?: StaticDnsRules; }
    interface TimeoutConfiguration { connectMs?: number; transferMs?: number; inactivityMs?: number; }
    interface TransferConfiguration { autoRedirect?: boolean; timeout?: TimeoutConfiguration; }
    interface CertificateAuthority { content?: string; filePath?: string; }
    interface SecurityConfiguration { remoteValidation?: 'system' | 'skip' | CertificateAuthority; }
    interface Configuration { transfer?: TransferConfiguration; dns?: DnsConfiguration; security?: SecurityConfiguration; }
    interface SessionConfiguration { headers?: RequestHeaders; requestConfiguration?: Configuration; }
    class Request {
      constructor(url: string, method?: string, headers?: RequestHeaders, content?: ArrayBuffer | string);
      configuration?: Configuration;
    }
    type HttpVersion = '1.0' | '1.1' | '2' | '3' | 'unknown';
    interface Response {
      statusCode: number;
      httpVersion?: HttpVersion;
      reasonPhrase?: string;
      headers?: ResponseHeaders;
      body?: ArrayBuffer;
      effectiveUrl?: { toString(): string };
    }
    interface Session {
      fetch(request: Request): Promise<Response>;
      cancel(request: Request): void;
      close(): void;
    }
    function createSession(configuration?: SessionConfiguration): Session;
  }
  export { rcp };
}
