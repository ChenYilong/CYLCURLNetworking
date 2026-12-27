---
name: cylcurlnetworking
description: Integrate CYLCURLNetworking (github.com/ChenYilong/CYLCURLNetworking) into an app. It provides Cronet (Chromium's network stack) with IP direct connection / HTTPDNS that keeps SNI and certificate checks on the host name, for iOS (SPM, including an Alamofire-style Swift API), Android (Gradle), Flutter, React Native, WeChat mini programs and HarmonyOS, plus CYLLocalProxy for WKWebView and Android WebView HTTPDNS. Also covers the switchable engines of release 1.101.2 and later: CYLNetworkEngine / CYLCurl (libcurl or Cronet) on iOS and CYLHttpClient (OkHttp, libcurl or Cronet) on Android. Use when the user asks to add CYLCURLNetworking, CYLCronet, cylcronet, cyl-curl-networking, cyl_curl_networking, CYLLocalProxy, Cronet, HTTPDNS, IP direct connection, SNI-correct connection to an IP, or a WebView proxy for HTTPDNS.
---

# Integrating CYLCURLNetworking

Repository: https://github.com/ChenYilong/CYLCURLNetworking. Prebuilt binaries are committed in `Binaries/`.
This skill describes version 1.101.2. Integrate by version number, never by the `master` branch.

## Switchable engines (release 1.101.2 and later)

Release 1.101.2 is the first that has a second networking layer (0.3.0 and older do not; for those versions, upgrade first):

- iOS product `CYLNetworkEngine`: one API over libcurl (default) or Cronet, chosen by a SwiftPM trait. It needs Swift tools 6.1. See [references/ios.md](references/ios.md).
- Android client `io.github.chenyilong:cyl-curl-networking:1.101.2` (OkHttp-style, OkHttp engine by default), with the optional engines `io.github.chenyilong:cyl-curl-networking-engine-curl:1.101.2` and `io.github.chenyilong:cyl-curl-networking-engine-cronet:1.101.2`, from the same Maven repository as the Cronet AAR. See [references/android.md](references/android.md).

Use them when the user asks for switchable engines or libcurl. Use the release number, never a commit or the `master` branch.

## 0. Find the newest version

The copy of this skill in an app can be old. Before writing a version into a project, check the newest one and use it everywhere this skill shows a version (1.101.2 in this copy):

- Releases page: https://github.com/ChenYilong/CYLCURLNetworking/releases/latest
- Or `git ls-remote --tags https://github.com/ChenYilong/CYLCURLNetworking.git`
- Android only: https://raw.githubusercontent.com/ChenYilong/CYLCURLNetworking/master/Binaries/android/maven/io/github/chenyilong/cyl-curl-networking-cronet/maven-metadata.xml (`<release>`)

Take the highest version number among the tags (ignore the `^{}` lines); if the Releases page differs, use the tag. If the newest version differs, read its release notes for changed steps. The Android Maven repository URL stays on `master`: it serves every released version.

`CYLCURLNetworkingDemo/` is the iOS sample app.

## 1. Find out what the app needs

Inspect the project first, then read the matching file:

| The project has | Read |
| --- | --- |
| `*.xcodeproj`, `Package.swift` or `Podfile` (native iOS) | [references/ios.md](references/ios.md) |
| `build.gradle` / `build.gradle.kts` (native Android) | [references/android.md](references/android.md) |
| `pubspec.yaml` with Flutter | [references/flutter.md](references/flutter.md) |
| `package.json` with `react-native` | [references/react-native.md](references/react-native.md) |
| `app.json` and `project.config.json` (WeChat mini program) | [references/miniprogram.md](references/miniprogram.md) |
| `oh-package.json5` / ArkTS (HarmonyOS NEXT) | [references/harmonyos.md](references/harmonyos.md) |
| WKWebView or Android WebView pages that need HTTPDNS | [references/webview-proxy.md](references/webview-proxy.md), in addition to the platform file |

Ask the user only what the project cannot tell you:
- Which traffic needs HTTPDNS: native API requests (Cronet), WebView pages (`CYLLocalProxy`), or both.
- Where the host-to-IP answers come from (their HTTPDNS SDK or service). This library does not query HTTPDNS; the app passes the answers in.

## 2. Products

| Product | Platform | Use for |
| --- | --- | --- |
| `CYLCURLNetworking` (SPM) | iOS 15+ | Swift API with Alamofire's names (`AF.request`, `responseDecodable`, `upload`, `download`) on Cronet, with per-request `resolve` / `connectTo` headers |
| `CYLCronet` (SPM) | iOS 15+ | Small request API (`start`, `setHostMappings`, `request`) on Cronet 154 |
| `Cronet` (SPM) | iOS 15+ | The raw Cronet C API (`Cronet_*`); only if the user needs it |
| `io.github.chenyilong:cyl-curl-networking-cronet:1.101.2` (Gradle) | Android, minSdk 24 | Same small API on Cronet 155 (`org.chromium.net:cronet-embedded:500.1.0`) |
| `CYLLocalProxy` (SPM) / `io.github.chenyilong:cyl-curl-networking-local-proxy:1.101.2` (Gradle) | iOS 17+ / Android WebView with proxy override | WebView traffic through a local CONNECT proxy; no Cronet |
| `CYLNetworkEngine`, `CYLCurl` (SPM), since 1.101.2 | iOS 15+, Swift tools 6.1 | One API over libcurl (default) or Cronet, chosen by package trait |
| `io.github.chenyilong:cyl-curl-networking`, `-engine-curl`, `-engine-cronet`, `:1.101.2` (Gradle) | Android, minSdk 24 | `CYLHttpClient` with OkHttp, libcurl or Cronet engines |
| `packages/flutter/cyl_cronet` | Flutter (Android, iOS) | Dart API over `cylcronet` and `CYLCronet` |
| `packages/react-native` | React Native 0.75+; iOS 0.87+ on Swift Package Manager | JS API over `cylcronet` and `CYLCronet` |
| `packages/miniprogram` | WeChat mini program | Same API over `wx.request`; no Cronet, no IP direct connection |
| `packages/harmonyos/cyl_cronet` | HarmonyOS NEXT | Same API over system RCP DNS rules; ran on an emulator, no real device |

The small API is the same everywhere: `start(options)`, `setHostMappings({host: ip})`, `request(url, {method, headers, body})` returning `{url, status, headers, body}`. Options: `enableQuic`, `enableHttp2`, `enableBrotli` (default true), `userAgent`, `hostMappings`.

## 3. Rules for every platform

- Never put an IP address in the URL. Keep `https://host/...` and pass the mapping; that keeps SNI, the certificate check and cookies on the host name. The server at the IP must hold a certificate for that host.
- Call `start` once, early. Pass the first HTTPDNS answers in `options.hostMappings`: on iOS, `setHostMappings` before `start` does nothing.
- `setHostMappings` builds a new engine on iOS and Android (and a new session on HarmonyOS): requests in flight finish on the old one, new requests open new connections. Do not call it on every request; call it when the HTTPDNS answers change.
- Map host names to IP literals only (IPv4, or IPv6). On Android an invalid entry throws `IllegalArgumentException`; validate answers before passing them.
- WebView traffic never goes through Cronet. Use `CYLLocalProxy` for it.
- There is no certificate pinning and no HTTP cache in the Cronet APIs. If the app relies on either, tell the user before replacing its current client.
- The iOS Cronet binary is built by this project from naiveproxy source (Google stopped iOS Cronet at M108); security updates depend on the project rebuilding it. Tell the user before they ship.
- Mini programs cannot do IP direct connection at all. Say so instead of looking for workarounds.
- Do not change the app's minimum OS versions, Gradle repository mode or release splits without asking. Do not write HTTPDNS account IDs or keys into code; read them from the app's existing configuration.

## 4. Verify before reporting done

Run what the project supports and report each step as passed, failed (with the output) or not possible here:
- iOS: resolve packages (`xcodebuild -resolvePackageDependencies`) and build for a simulator.
- Android: `./gradlew :app:assembleDebug`; when `cylcronet` is used, the APK contains `lib/<abi>/libcronet.155.0.8059.16.so`.
- Flutter: `flutter pub get`, `flutter analyze`, `flutter build apk --debug`, and `flutter build ios --simulator` on macOS.
- React Native: type check, `cd android && ./gradlew assembleDebug`, a simulator build of the `.xcodeproj` (iOS uses Swift Package Manager, not CocoaPods).
- At runtime, when a device or simulator is available: map an HTTPS host to an IP that serves it, make one request (or load one WebView page through the proxy) and check the status. Then map it to an IP that does not serve it and check that the request fails, which proves the mapping is used. Restore the mapping.

If something fails, read [references/troubleshooting.md](references/troubleshooting.md) before changing the integration.
