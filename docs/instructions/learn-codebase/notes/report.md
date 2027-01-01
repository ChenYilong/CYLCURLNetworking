# learn-codebase report

> Commit read: ab4ca52 (master 4135ac9 plus test, script and document fixes on `chore/owner-tasks-4`). Date: 2026-12-17. Status: unverified (AI-generated; not reviewed by the maintainer). Mode: weekly, incremental from 5d34ac7.

Request: OUTPUT_DIR `docs/instructions/learn-codebase/notes/`, SKILLS_DIR `skills/`. Three readers re-read iOS, Android and scripts/CI/docs. Flutter, React Native, mini program and HarmonyOS were not re-read (only one HarmonyOS README changed); their notes still describe 5d34ac7.

| Area | Note | Skill files updated |
| --- | --- | --- |
| iOS, Package.swift, demo | notes-ios-1.md, notes-ios-2.md | references/ios.md, references/webview-proxy.md |
| Android | notes-android-1.md | references/android.md |
| Scripts, CI, docs | notes-scripts-1.md | references/troubleshooting.md |
| Flutter (from 5d34ac7) | notes-packages-flutter-1.md | references/flutter.md |
| React Native (from 5d34ac7) | notes-packages-react-native-1.md | references/react-native.md |
| Mini program, HarmonyOS (from 5d34ac7) | notes-packages-miniprogram-harmonyos-1.md | references/miniprogram.md, references/harmonyos.md |

Reproduced in this run: the Swift example in references/ios.md compiles for an iOS simulator under both traits (a separate consumer package). `verify-ios` passed on an iOS 27.2 simulator and `verify-android` on an API 35 emulator. `testProxyWithWKWebView` hung twice on an iOS 26.1 simulator.

## Open leads (from reading; not reproduced unless stated)

- Android libcurl: the CA list is passed only for URLs starting with `https`, so an http-to-https redirect likely fails (CYLCurlEngine.kt:38); no connection reuse; modified UTF-8 in the JNI bridge (cyl_curl_jni.c).
- Android: `enqueue` catches only `IOException`; Cronet before `CYLCronet.start` throws `IllegalStateException` (CYLHttpClient.kt:130).
- iOS libcurl: domain lists match by suffix (CYLCurlProtocol.swift:518); `Set-Cookie` from each redirect hop is stored under the original URL (:1406); stored configurations are never removed (CYLCurlConfigurationManager.swift:42).
- iOS Cronet engine: `data(for:)` drops `timeoutInterval`, `httpBodyStream`, `httpShouldHandleCookies`.
- Documents: Network-Engines.md says `branch: "master"` and lists QUIC although the wrapper default turns it off; Network-Engines-Android.md shows 0.3.0 coordinates for unpublished artifacts and says all engines decode deflate; Release.md package table lacks the new products.

## Leads carried over from 5d34ac7 (not re-read in this run)

- Flutter: stale `example/ios/RunnerTests/RunnerTests.swift`; manifest and Kotlin comments mention the old 0.1.0 AAR and coordinates; Flutter floor 3.3 against Dart floor 3.13; error code for a malformed URL differs (`invalid_argument` on Android, `network` on iOS).
- Android: every error delivered to the React Native request callback, a cancel included, rejects as `network`; `cylcronet` depends on the deprecated `cronet-embedded` artifact.
- Mini program: `request` always returns the input URL; `index.d.ts` does not type `code`. HarmonyOS: `start` keeps the caller's options by reference; DNS rules are fixed to port 443 with one IP per host.
- `docs/Release.md` lists npm as a publish target, while the skill and `docs/Usage-ReactNative.md` install React Native from the release tarball.
- `docs/cross-platform-feasibility.md` contradicts itself on whether a React Native iOS app must depend on `Cronet` directly.
- `packages/harmonyos/cyl_cronet/README.md` says "not compiled"; the source header and other docs say it ran on an emulator on 2026-12-15. `docs/Usage-HarmonyOS.md` does not say `userAgent` works there.
