# Code rules (tag: `code`)

- **Swift first, as in CYLTabBarController (owner, 2026-12-15).** Every iOS source is Swift. Objective-C only where
  Swift cannot, with the reason listed here:
  - `packages/react-native/ios/ObjC/RNCylCronet.m`: React Native registers a Swift module only through Objective-C
    macros (without it the module is missing at run time).
  - `scripts/verify-ios/VerifyObjCTests.m`: only Objective-C can test that Objective-C callers can use the API.
  - `packages/flutter/cyl_cronet/example/ios/Runner/Runner-Bridging-Header.h`: written by Flutter's app template.
  - The legacy libcurl layer (`CYLCURLNetworking/`, its demo): not yet converted, waiting for the owner's decision.
- **Swift Package Manager only; no CocoaPods.** The one `.podspec` is a marker that React Native's CLI needs to find
  the iOS code; it raises an error under `pod install`.
- Where each code base lives: [`AGENTS.md`](../../AGENTS.md), "Before touching code". New work goes into Cronet.
- The rules below about prefixes and vendored files cover the legacy libcurl layer and `Binaries/`.
- Existing prefixes: `CYL` (public), `LC` (curl layer), `ALN` (constants, logger, extensions), `AV` (cache, AFNetworking).
  Keep the prefix of the file you edit; new public symbols use `CYL`.
- Fix bugs in the library, never only in the demo.
- No new hard-coded hosts, account IDs, keys or certificates.
- Do not modify the vendored binaries (`libcurl.a`, `*.framework`) or curl headers by hand.
