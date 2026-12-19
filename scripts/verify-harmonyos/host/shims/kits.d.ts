// Unverified: written from memory of @kit.ArkTS and @kit.BasicServicesKit, only the members the code uses.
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
declare module '@kit.BasicServicesKit' {
  export interface BusinessError { code: number; message: string; name: string; }
}
declare function setTimeout(handler: () => void, millis?: number): number;
declare function clearTimeout(id: number): void;
