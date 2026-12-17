> Commit read: 5d34ac7. Date: 2026-12-16. Status: unverified (AI-generated; not reviewed by the maintainer).

# Notes: packages/react-native (cyl-curl-networking-react-native 0.3.0)

## 1. Overview

A thin React Native bridge module (npm name `cyl-curl-networking-react-native`, version 0.3.0, MIT) that exposes the Cronet wrapper of this repository to JavaScript as `NativeModules.CylCronet`. It holds no networking logic: Android forwards to the Kotlin object `CYLCronet` (Maven artifact `io.github.chenyilong:cyl-curl-networking-cronet:0.3.0`), iOS forwards to the Swift `CYLCronet` class (SwiftPM product `CYLCronet` of this repository, pinned `exact: "0.3.0"`). It is the old bridge (`NativeModules`, not a TurboModule/codegen spec); the iOS Package.swift links the New Architecture headers.

Read in full: all 13 tracked files of the area (listed below). Also read: docs/Usage-ReactNative.md, docs/Cross-Platform-API.md (RN rows), the native wrappers' relevant parts (android/cylcronet CYLCronet.kt, ios/Sources/CYLCronet/CYLCronet.swift) and scripts/verify-react-native/{run.sh,App.tsx} for context. Skipped: none vendored in this area; `node_modules/`, `lib/`, `android/build/` are git-ignored build output and absent.

## 2. File-by-file map

| Path | Purpose / public symbols |
|---|---|
| packages/react-native/package.json | Name, version 0.3.0; `main`/`types`/`react-native`/`source` all point at `src/index.ts` (Metro compiles TS; no build step for consumers). Scripts: `build` (tsc), `typecheck`, `test` (`tsc -p . && node --test test/index.test.js`). Peer dep `react-native >=0.75`; dev deps react-native 0.79.2, typescript 5.8.3. `files`: src, lib, android/build.gradle, android/src, ios, the podspec. |
| packages/react-native/src/index.ts | The whole JS API. Exports interfaces `CylCronetOptions` (enableQuic, enableHttp2, enableBrotli, userAgent, hostMappings), `CylCronetRequest` (method, headers, bodyBase64), `CylCronetResponse` (url, status, headers, bodyBase64); function `normalizeOptions` (fills defaults true/true/true/null/{}); default export object `CylCronet` with `start`, `setHostMappings`, `request`. |
| packages/react-native/test/index.test.js | node:test suite, 3 tests, against a mocked `react-native` (hooks `Module._load`) and the compiled `../lib/index.js`: start fills defaults, request passes defaults (GET, {}, null), setHostMappings forwards. |
| packages/react-native/tsconfig.json | strict, ES2020, commonjs, declaration, outDir lib, rootDir src, `types: []`. |
| packages/react-native/.gitignore | node_modules, lib, android/build, android/.gradle, package-lock.json. |
| packages/react-native/cyl-curl-networking-react-native.podspec | Not a pod: raises on `pod install` with the message "supports Swift Package Manager only (React Native 0.87 or later): run `npx react-native spm add --deintegrate`". Exists only because the RN CLI detects iOS code through a podspec. |
| packages/react-native/ios/Package.swift | swift-tools-version 6.0, iOS 15, product `CylCurlNetworkingReactNative` = two targets. Deps: local `ReactNative` (../../../../xcframeworks) and `React-GeneratedCode` (../../../ios) resolved relative to the app's build/generated/autolinking/libs/..., plus this repo at exact 0.3.0. Swift target (path Swift, Swift language mode 5) and ObjC target "Registration" (path ObjC, public headers "."). |
| packages/react-native/ios/Swift/RNCylCronet.swift | `@objc(RNCylCronet) public final class RNCylCronet: NSObject`; `requiresMainQueueSetup` false; methods `start`, `setHostMappings`, `request`. |
| packages/react-native/ios/ObjC/RNCylCronet.m | `RCT_EXTERN_REMAP_MODULE(CylCronet, RNCylCronet, NSObject)` plus three `RCT_EXTERN_METHOD`s; the only ObjC file (RN registers Swift modules only through these macros; SwiftPM cannot mix languages in one target). |
| packages/react-native/android/build.gradle | Android library plugin, AGP 8.13.2, Kotlin 2.1.21, namespace `com.chenyilong.rncylcronet`, compileSdk = root ext or 35, minSdk = max(24, root ext), Java/Kotlin 17. Adds a Maven repo to `rootProject.allprojects`: `../../../Binaries/android/maven` if present, else raw.githubusercontent.com .../master/Binaries/android/maven; override `-PcylCronetMavenUrl=`. Dependencies: `com.facebook.react:react-android` (version from `-PreactAndroidVersion` or the app's plugin) and the Cronet artifact 0.3.0. |
| packages/react-native/android/src/main/AndroidManifest.xml | INTERNET and ACCESS_NETWORK_STATE permissions. |
| .../rncylcronet/CylCronetModule.kt | `CylCronetModule : ReactContextBaseJavaModule`, name "CylCronet"; `@ReactMethod` start, setHostMappings, request; private `settle` and `toStringMap`. |
| .../rncylcronet/CylCronetPackage.kt | `CylCronetPackage : ReactPackage` returning the module, no view managers. |

## 3. Data and control flow

JS `CylCronet.start(opts)` -> `normalizeOptions` -> `NativeModules.CylCronet.start(fullOptions)` -> native `CYLCronet.start`. `request(url, init)` -> native `request(url, method||GET, headers||{}, bodyBase64||null)`. Bodies and responses are base64 strings across the bridge. Response is `{url, status, headers, bodyBase64}`; Android joins repeated header values with ", " (iOS gets a single-valued dictionary from the wrapper). Error mapping (promise reject code):

- Android: any error delivered to the request callback (including a canceled request, an `IllegalStateException("canceled")`) -> `network`; a synchronous `IllegalArgumentException` (bad host/IP in mappings) -> `invalid_argument`; a synchronous `IllegalStateException` (engine not started) -> `not_started`.
- iOS: error domain `CYLCronet` -> `not_started`, anything else -> `network`. `start` and `setHostMappings` never reject.

iOS `start` runs `CYLCronet.start` on the main queue and resolves afterwards; `setHostMappings` and `request` run on the calling (bridge) queue.

## 4. Platform requirements (from manifests)

- JS: react-native >=0.75 (peer); TS 5.8.3 dev.
- Android: minSdk 24 or the app's higher value, compileSdk 35 default, Java 17, AGP 8.13.2, Kotlin 2.1.21 in the module's buildscript, Cronet artifact 0.3.0.
- iOS: iOS 15, Swift tools 6.0 (target built in Swift 5 mode), Swift Package Manager only, React Native 0.87+ autolinking (per podspec message and docs). CocoaPods intentionally unsupported.

## 5. How an integrator uses it

Install the release tarball URL (docs/Usage-ReactNative.md and the skill; not on the npm registry per the skill, although docs/Release.md lists npm as a target: see Leads). Android: autolinking. iOS: `npx react-native spm add` (`--deintegrate` for a CocoaPods app). Then `await CylCronet.start({hostMappings})`, `await CylCronet.request(url, {method, headers, bodyBase64})`, `await CylCronet.setHostMappings(map)`.

## 6. Gotchas (checked in source unless marked)

1. `request` is not `async`: if the native module is unlinked, `native()` throws synchronously, whereas `start` and `setHostMappings` (async functions) reject. The usage docs just say "throws".
2. `start` semantics differ: iOS ignores later calls (and "start by default" engine can be replaced once); Android rebuilds the engine on every call.
3. `setHostMappings` before `start`: no effect on iOS (ignored); on Android it only updates stored options (no engine), so the next `start` overwrites them with its own options.
4. iOS: an invalid mapping or a failed engine build is silently ignored while the promise resolves; Android rejects with `invalid_argument`.
5. iOS reject code `not_started` also covers error code 2 of domain `CYLCronet` ("Cronet did not start with these mapping rules", only reachable via per-request resolve headers).
6. Android `toStringMap` uses `toString()` of each value: a null value would become the string "null"; TS types forbid it, a JS caller could still pass it. A missing key in `start` options (a caller bypassing `normalizeOptions`) throws an uncaught `NoSuchKeyException` (not mapped by `settle`).
7. `lib/` is built only for the tests; consumers use `src/index.ts` directly.
8. Versions are hard-coded in three places (package.json, build.gradle dependency, Package.swift exact pin) and must move together on release.
9. build.gradle adds a Maven repository to every project in the app; with `FAIL_ON_PROJECT_REPOS` this fails (the skill already says to add it in settings).
10. Unknown or unmapped methods of the JS API: no cancel, no streaming, no timeouts exposed even though the native wrappers offer `UrlRequest` handles; the bridge returns only the finished response.

## 7. Verification done in this run

- `test/index.test.js`: 3 of 3 pass when `src/index.ts` was converted with Node's `module.stripTypeScriptTypes` (Node 22) into a scratch `lib/index.js` outside the repository. `tsc` is not installed here and was not run, so the real `npm test` and `npm run typecheck` were not run (reproduced, partial).
- Kotlin, Swift, ObjC, Gradle and SwiftPM were not built here (read-only). docs/Test-Handoff.md claims verification on 2026-12-15 (iOS 27.2 simulator with RN 0.89.0 via scripts/verify-react-native/run.sh; Android 15 emulator 0.3.0): not re-checked.

## 8. Leads

| Claim | Label |
|---|---|
| Android request errors (including cancel) all reject as `network`; only synchronous exceptions map to `not_started` / `invalid_argument` | checked-in-source |
| iOS `start` ignores later calls, Android rebuilds | checked-in-source (CYLCronet.swift line "Later calls do nothing", CYLCronet.kt `replaceEngine`) |
| `request` throws synchronously when module unlinked | checked-in-source |
| Android `NoSuchKeyException` when a start option is missing, and "null" string for null header values | read-only (reasoning from RN API, not run) |
| docs/Release.md lists npm as a publish target for this package while the skill and docs say it is not on the npm registry and is installed from the release tarball | read-only (docs not reconciled with release workflow; workflow file not read by me) |
| The Android `react-android` download host (repo.reactnative.dev) and `Cronet.framework` embedding without Xcode steps | read-only (taken from skill/docs, not verifiable in this area) |
| 3 JS tests pass (via type stripping, not tsc) | reproduced |
| iOS module works on RN 0.89 simulator, Android 15 emulator | read-only (docs/Test-Handoff.md) |
| The module is a legacy-bridge `NativeModules` module; whether it works with the New Architecture interop layer is stated in docs, not tested here | read-only |

## 9. Hand-offs

None for other skill files. (Skill file edited by this reader: skills/cylcurlnetworking/references/react-native.md.)
