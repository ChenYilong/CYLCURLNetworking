> Commit read: 5d34ac7. Date: 2026-12-16. Status: unverified (AI-generated; not reviewed by the maintainer).

# packages-flutter: reading notes

## 1. Area overview

`packages/flutter/cyl_cronet/` is the Flutter plugin published as pub.dev package `cyl_curl_networking` 0.3.0 (the folder keeps the old name `cyl_cronet`). It is a thin MethodChannel bridge (channel name `cyl_cronet`, three methods: `start`, `setHostMappings`, `request`) over the native wrappers of this repository:

- Android: `io.github.chenyilong:cyl-curl-networking-cronet:0.3.0` (Kotlin object `CYLCronet`, Cronet 500.1.0 / Chromium 155).
- iOS: product `CYLCronet` of this repository's root Swift package, pinned with `exact: "0.3.0"` from the GitHub URL (Cronet iOS 154).

No other platform is declared in `pubspec.yaml` (`flutter.plugin.platforms` has android and ios only).

## 2. File-by-file map

Read in full. Paths are relative to `packages/flutter/cyl_cronet/`.

| Path | Purpose / public symbols |
|---|---|
| `lib/cyl_curl_networking.dart` | Package entry point; only `export 'cyl_cronet.dart'`. |
| `lib/cyl_cronet.dart` | All Dart API. `CylCronetOptions` (`enableQuic`, `enableHttp2`, `enableBrotli` default true; `userAgent` nullable; `hostMappings` default empty; `toMap()`). `CylCronetResponse` (`url`, `status`, `headers` Map<String,String>, `body` Uint8List; `fromMap`). `CylCronet` with private constructor and static `channel`, `start([options])`, `setHostMappings(map)`, `request(url, {method='GET', headers, body})`. |
| `android/build.gradle.kts` | Library module: group `com.chenyilong.cyl_cronet`, version 0.3.0, compileSdk 36, minSdk 24, Java/JVM 17, AGP 9.3.1 and Kotlin 2.4.20 in its own buildscript. Chooses the Maven URL: `-PcylCronetMavenUrl`, else `../../../../Binaries/android/maven` when that folder exists, else raw.githubusercontent.com master. Adds google(), mavenCentral() and that Maven to `rootProject.allprojects`. Depends on `cyl-curl-networking-cronet:0.3.0` (version hard-coded in this file). |
| `android/settings.gradle.kts` | `rootProject.name = "cyl_curl_networking"`. |
| `android/src/main/AndroidManifest.xml` | Declares INTERNET and ACCESS_NETWORK_STATE (merged into the app, so the integrator adds none). Still has a `package` attribute. |
| `android/src/main/kotlin/com/chenyilong/cyl_cronet/CylCronetPlugin.kt` | `CylCronetPlugin` (FlutterPlugin, MethodCallHandler). Parses args, calls `CYLCronet`, maps `IllegalArgumentException` to `invalid_argument`, `IllegalStateException` to `not_started`; request callback is posted to the main looper, failure becomes `network` (details = exception class name). Response headers: `List` values joined with ", ". |
| `ios/cyl_curl_networking/Package.swift` | Swift tools 5.9, iOS 15.0, library product `cyl-curl-networking` (target `cyl_curl_networking`). Depends on local `FlutterFramework` (path `../FlutterFramework`, supplied by Flutter's tool) and the GitHub package `exact: "0.3.0"`. |
| `ios/cyl_curl_networking/Sources/cyl_curl_networking/CylCronetPlugin.swift` | `CylCronetPlugin: NSObject, FlutterPlugin`; same three methods. Missing url gives `invalid_argument`; error whose domain is `CYLCronet.errorDomain` gives `not_started`, any other error `network`. Result delivered on the main queue; body returned as `FlutterStandardTypedData`. |
| `ios/.../PrivacyInfo.xcprivacy` | Empty privacy manifest (no tracking, no accessed API types, no collected data). |
| `pubspec.yaml` | name `cyl_curl_networking`, version 0.3.0, Dart `^3.13.0`, Flutter `>=3.3.0`, dev: flutter_test, flutter_lints ^6.0.0. Plugin classes: android package `com.chenyilong.cyl_cronet`, `CylCronetPlugin`; ios `CylCronetPlugin`. |
| `pubspec.lock` | Lock file; ignored by the package's own `.gitignore` (`/pubspec.lock`) yet present in the tree (see Leads). |
| `test/cyl_cronet_test.dart` | 4 Dart unit tests with a mocked channel: start sends every option, setHostMappings wraps the map, request decodes the response, a `network` error is a `PlatformException`. |
| `CHANGELOG.md`, `README.md`, `LICENSE` | 0.3.0 (rename to `cyl_curl_networking`, stable Flutter and AGP 9.1) and 0.1.0; README states Cronet 155 (Android) and 154 (iOS). |
| `analysis_options.yaml`, `.metadata`, `.gitignore`, `android/.gitignore`, `ios/.gitignore` | Lints (flutter_lints; excludes android/ios), Flutter tool metadata (unmanaged files list names `lib/main.dart` and an Xcode project that do not belong to the plugin), ignore rules. |
| `example/lib/main.dart` | Demo: `CylCronet.start()`, GET https://www.google.com/, shows status and size. Uses the `material_ui` package. |
| `example/test/widget_test.dart` | Widget test with a mocked channel (expects text "HTTP 200, 3 bytes"). |
| `example/integration_test/plugin_integration_test.dart` | Device test, real request to google.com, needs network. |
| `example/pubspec.yaml`, `example/pubspec.lock`, `example/analysis_options.yaml`, `example/README.md` | Example app `cyl_cronet_example`, path dependency `../`, `publish_to: none`. (`example/analysis_options.yaml` could not be opened: a tool hook refused the read twice; its size is 1.5 KB and it is the template file. Treated as not read.) |
| `example/android/**` | Gradle app: AGP 9.3.1, Kotlin 2.4.20, Gradle 9.5.0, JVM 17, `android.newDsl=false`, `android.builtInKotlin=false`, release build with minify on and debug signing, `usesCleartextTraffic=false`, `MainActivity : FlutterActivity`, manifests, styles. |
| `example/ios/Runner/**`, `example/ios/RunnerTests/RunnerTests.swift`, `Runner.xcodeproj` | Runner app; iOS deployment target 15.0, SWIFT_VERSION 5.0, local package reference to `Flutter/ephemeral/Packages/FlutterGeneratedPluginSwiftPackage`; AppDelegate uses `FlutterImplicitEngineDelegate`; Info.plist uses scene manifest. |

Not read in full (generated, local, or binary): `example/ios/Flutter/ephemeral/**`, `Generated.xcconfig`, `flutter_export_environment.sh`, `GeneratedPluginRegistrant.*`, `.flutter-plugins-dependencies` (generated by the Flutter tool; the last one contains local absolute paths, not copied here), `example/android/local.properties` (machine-local SDK paths, not copied), app icon and launch PNG assets, storyboards, `project.pbxproj` (25 KB, only the deployment target, bundle id and package reference lines were checked).

## 3. Data and control flow

1. Dart `CylCronet.start(options)` calls `invokeMethod('start', options.toMap())` on channel `cyl_cronet`.
2. Android: `CylCronetPlugin.onMethodCall` builds `CYLCronetOptions` and calls `CYLCronet.start(applicationContext, options)`, which builds the Cronet engine. iOS: builds `CYLCronetOptions` (ObjC class) and calls `CYLCronet.start(options:)`.
3. `request` passes `url`, `method`, `headers`, `body` (Uint8List arrives as `ByteArray` on Android and `FlutterStandardTypedData` on iOS). The native completion runs on a Cronet or background thread and is re-posted to the main thread before answering the channel result.
4. Response map `{url, status, headers, body}` is decoded by `CylCronetResponse.fromMap`. Errors are `PlatformException` with codes `invalid_argument`, `not_started`, `network`.
5. `setHostMappings`: iOS changes the running engine; Android (`CYLCronet.setHostMappings`) builds a new engine, running requests finish on the old engine (from the native source comments, not exercised here).

## 4. Platform requirements (from manifests)

- Dart SDK `^3.13.0`, Flutter `>=3.3.0` (pubspec). Note the very high Dart floor against the low Flutter floor (see Leads).
- Android: minSdk 24, compileSdk 36, Java 17; plugin uses AGP 9.3.1, Kotlin 2.4.20 (own buildscript); permissions INTERNET and ACCESS_NETWORK_STATE come from the plugin manifest.
- iOS: 15.0 (plugin Package.swift and example Xcode project), Swift tools 5.9, Flutter's Swift Package Manager integration required (`flutter config --enable-swift-package-manager`). The root package it depends on has swift-tools-version 5.6.
- Native versions pinned: 0.3.0 on both platforms. Git tags `0.2.0` and `0.3.0` exist locally; `Binaries/android/maven/io/github/chenyilong/cyl-curl-networking-cronet/` contains `0.3.0/`.

## 5. How an integrator uses it

Add `cyl_curl_networking: ^0.3.0`, import `package:cyl_curl_networking/cyl_curl_networking.dart`, call `CylCronet.start(CylCronetOptions(hostMappings: {...}))` once, then `CylCronet.request(url, method:, headers:, body:)`, and update mappings with `setHostMappings`. It is a request API, not a `dio`/`http` adapter. Webview traffic is not covered (platform WebView; see the webview-proxy skill reference). Details are in the skill file `skills/cylcurlnetworking/references/flutter.md` and `docs/Usage-Flutter.md`.

## 6. Gotchas (checked in the source)

- Android resolves the Maven repository by walking four folders up from `android/` to `Binaries/android/maven`; inside a pub cache or a git checkout of only this folder it falls back to the raw GitHub URL (needs network, and the tag/branch `master`, not the 0.3.0 tag).
- The Maven repository is added through `rootProject.allprojects`; apps using `RepositoriesMode.FAIL_ON_PROJECT_REPOS` break (already in the skill).
- Malformed URL: Android throws `IllegalArgumentException` from Cronet's builder, so the code is `invalid_argument`; iOS returns an `NSURLErrorBadURL` (domain `NSURLErrorDomain`), so the code is `network`. Docs say only the three codes exist.
- A `null` result from a channel (not expected from the two native sides) would hit `result!` in Dart and throw a null-check error instead of `PlatformException`.
- The iOS plugin depends on a GitHub tag (`exact: "0.3.0"`): the plugin cannot build against an unreleased native change; each release must tag the repository before the pub.dev package is usable on iOS. The local-path override is not used because Flutter symlinks plugins.
- `request` has no timeout, cancel, streaming or cookie parameters in Dart; redirects are always followed.

## 7. Tests

- `test/cyl_cronet_test.dart` and `example/test/widget_test.dart` mock the channel only; they do not exercise native code.
- `example/integration_test/plugin_integration_test.dart` needs a device and the network.
- `example/ios/RunnerTests/RunnerTests.swift` is the unmodified plugin template: it does `@testable import cyl_cronet` and calls `plugin.getPlatformVersion()`, which the plugin does not have (module is now `cyl_curl_networking`).
- Not run in this session: no `flutter` or `dart` on this machine's PATH in the reader's sandbox. `docs/cross-platform-feasibility.md` records an earlier `flutter analyze`, 4 Dart tests and Android debug APK build as passing (read-only claim).

## 8. Leads

| # | Claim | Label |
|---|---|---|
| 1 | `example/ios/RunnerTests/RunnerTests.swift` is stale template code (`import cyl_cronet`, `getPlatformVersion`) and would fail to compile if the RunnerTests target is built. | checked-in-source (file read; not compiled) |
| 2 | Android manifest comment says "cylcronet 0.1.0 AAR declares none" while the plugin pins 0.3.0; the `package=` attribute in a library manifest next to `namespace` may warn on AGP 9. | read-only |
| 3 | Kotlin doc comment names the native library `com.chenyilong:cylcronet` and `lib/cyl_cronet.dart` the same, while the real coordinates are `io.github.chenyilong:cyl-curl-networking-cronet`; stale naming. | checked-in-source |
| 4 | `pubspec.lock` and `example/ios/Flutter/ephemeral/**`, `.flutter-plugins-dependencies`, `example/android/local.properties` are present in the working tree although ignore files list them; whether git tracks them was not checked (`git ls-files` not run). The last two hold machine-local paths and must not be committed. | read-only |
| 5 | The generated `FlutterGeneratedPluginSwiftPackage/Package.swift` points to `../.packages/cyl_cronet` while the package is called `cyl_curl_networking`: local generated state from before the rename. | checked-in-source |
| 6 | The skill snippet `body: utf8.encode('{}')` compiles only if `utf8.encode` is statically `Uint8List` in the Dart in use; not compiled here. | read-only |
| 7 | Dart floor `^3.13.0` with Flutter `>=3.3.0`: Flutter 3.3 ships Dart 2.18, so the Flutter lower bound is meaningless. | read-only |
| 8 | `example/pubspec.yaml` depends on `material_ui: ^1.1.0` and imports it in `main.dart`; not checked that this resolves on pub.dev. | read-only |
| 9 | `.metadata` lists `lib/main.dart` as an unmanaged file though the plugin has none. | checked-in-source |
| 10 | Android and iOS return different codes for a malformed URL (section 6); no test covers it. | checked-in-source (Kotlin and Swift read; behaviour not run) |

## 9. Skill edits made (file: `skills/cylcurlnetworking/references/flutter.md`)

- Added the Dart/Flutter SDK constraints and the 0.3.0 pinning of both native libraries (verified in `pubspec.yaml`, `android/build.gradle.kts`, `ios/cyl_curl_networking/Package.swift`).
- Added the option names and defaults, the default content type of a body, the `setHostMappings` difference between platforms, and the `PlatformException` details including the malformed URL difference (verified in `lib/cyl_cronet.dart`, `CylCronetPlugin.kt`, `CylCronetPlugin.swift`, and the native `CYLCronet.kt` / `CYLCronet.swift` doc comments).
- Existing skill claims (minSdk 24, Maven repo added to every project, no permissions to add, iOS 15, error codes, headers joined with ", ") were all confirmed.

## HAND-OFF

- HAND-OFF: skills/cylcurlnetworking/references/ios.md and docs/Usage-Flutter.md: a malformed URL makes `CYLCronet.request` complete with an `NSURLErrorBadURL` error in `NSURLErrorDomain`, so Flutter reports code `network`, while Android reports `invalid_argument` (verified by reading `ios/Sources/CYLCronet/CYLCronet.swift` and `CylCronetPlugin.swift`; not run).
- HAND-OFF: skills/cylcurlnetworking/references/android.md: `CYLCronet.request` before `start` throws `IllegalStateException` synchronously (it does not call the callback); the Flutter plugin maps it to `not_started` (verified in `CYLCronet.kt` and `CylCronetPlugin.kt`).
- HAND-OFF: docs/Usage-Flutter.md: the document lists only three error codes and does not mention the malformed-URL difference or the Dart/Flutter SDK floor (verified by reading the file).
