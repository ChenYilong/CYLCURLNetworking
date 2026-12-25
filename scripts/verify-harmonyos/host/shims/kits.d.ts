// Only the members the code and tests use. The same sources compile against the real kits in DevEco (2026-12-24).
declare module '@kit.ArkTS' {
  namespace util {
    class TextEncoder {
      constructor();
      encodeInto(input: string): Uint8Array;
    }
    class TextDecoder {
      static create(encoding?: string): TextDecoder;
      decodeToString(input: Uint8Array): string;
    }
  }
  export { util };
}
declare module '@kit.CoreFileKit' {
  namespace fileIo {
    function access(path: string): Promise<boolean>;
  }
  export { fileIo };
}
declare module '@kit.NetworkKit' {
  namespace connection {
    interface NetAddress { address: string; family?: number; }
    function getAddressesByName(host: string): Promise<NetAddress[]>;
  }
  export { connection };
}
declare module '@kit.BasicServicesKit' {
  export interface BusinessError { code: number; message: string; name: string; }
}
declare function setTimeout(handler: () => void, millis?: number): number;
declare function clearTimeout(id: number): void;
