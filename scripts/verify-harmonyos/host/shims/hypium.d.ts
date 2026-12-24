// Only the members the tests use. The same tests compile and run against @ohos/hypium in DevEco (2026-12-24).
declare module '@ohos/hypium' {
  interface Assertion {
    assertEqual(expected: string | number | boolean | object | undefined): void;
    assertTrue(): void;
    assertFalse(): void;
  }
  export function describe(name: string, body: () => void): void;
  export function it(name: string, filter: number, body: () => void | Promise<void>): void;
  export function expect(actual: string | number | boolean | object | undefined | null): Assertion;
}
