---
name: cylcurlnetworking
description: Integrate CYLCURLNetworking (github.com/ChenYilong/CYLCURLNetworking) into an app - Cronet (Chromium's network stack) with IP direct connection / HTTPDNS that keeps SNI and certificate checks on the host name, on iOS (SPM), Android (Gradle), Flutter, React Native, WeChat mini programs and HarmonyOS, plus CYLLocalProxy for WKWebView / Android WebView HTTPDNS. Use when the user asks to add CYLCURLNetworking, CYLCronet, cylcronet, CYLLocalProxy, Cronet, HTTPDNS, "IP 直连", SNI-correct IP connection, or a WebView proxy for HTTPDNS to their project.
---

# Integrating CYLCURLNetworking

Repository: https://github.com/ChenYilong/CYLCURLNetworking (binaries are committed in `Binaries/`).
Ref to use until a release tag exists: branch `claude/focused-hypatia-nx219r`. If the user's team has published a tag, use the tag everywhere this skill says the branch.

## 1. Find out what the app needs

Inspect the project before asking. Decide from what you find:

| Project has | Read |
| --- | --- |
| `*.xcodeproj` / `Package.swift` / `Podfile`, native iOS | [references/ios.md](references/ios.md) |
| `build.gradle(.kts)`, native Android | [references/android.md](references/android.md) |
| `pubspec.yaml` with Flutter | [references/flutter.md](references/flutter.md) |
| `package.json` with `react-native` | [references/react-native.md](references/react-native.md) |
| `app.json` + `project.config.json` (WeChat mini program) | [references/miniprogram.md](references/miniprogram.md) |
| `oh-package.json5` / ArkTS (HarmonyOS NEXT) | [references/harmonyos.md](references/harmonyos.md) |
| WKWebView or Android WebView pages that need HTTPDNS | [references/webview-proxy.md](references/webview-proxy.md) (in addition to the platform file) |

Then ask the user only what the project cannot tell you:
- Which traffic needs HTTPDNS: native API requests (use Cronet: `CYLCronet` / `cylcronet`), WebView pages (use `CYLLocalProxy`), or both.
- Where host-to-IP answers come from (their HTTPDNS SDK or service). This package does not resolve HTTPDNS itself; the app passes the answers in.

## 2. What each piece does

| Piece | Platform | Use for |
| --- | --- | --- |
| `CYLCronet` (SPM product) / raw `Cronet` product | iOS 12+ | Native requests over Cronet **107.0.5304.114** |
| `com.chenyilong:cylcronet:0.1.0` | Android minSdk 24 | Native requests over Cronet **155** (`org.chromium.net:cronet-embedded:500.1.0`) |
| `CYLLocalProxy` (SPM product) / `com.chenyilong:cyllocalproxy:0.1.0` | iOS 17+ / Android WebView 72+ | WebView traffic: local CONNECT proxy, connects to the mapped IP, TLS stays end to end |
| `packages/flutter/cyl_cronet` | Flutter | Dart API over cylcronet + CYLCronet |
| `packages/react-native` | React Native ≥ 0.75 | JS API over cylcronet + CYLCronet |
| `packages/miniprogram` | WeChat mini program | Same API over `wx.request`; **no** Cronet, **no** IP direct connection |
| `packages/harmonyos/cyl_cronet` | HarmonyOS NEXT | Same API over system RCP DNS rules; **not compiled yet** |

All wrappers expose the same three calls: `start(options)`, `setHostMappings({host: ip})`, `request(url, {method, headers, body})` returning `{url, status, headers, body}`. Options: `enableQuic`, `enableHttp2`, `enableBrotli` (default true), `userAgent`, `hostMappings`.

## 3. Rules for every platform

- Never put an IP address into the URL. Keep `https://host/...` and give the mapping with `setHostMappings`; that is what keeps SNI, certificate checks and cookies right. iOS 17 ATS also blocks connections to IP URLs.
- Call `start` once, early (iOS: main thread). Call `setHostMappings` whenever HTTPDNS answers change. On Android and HarmonyOS this rebuilds the engine/session (no connection reuse across the change); on iOS it changes the running engine.
- Map host names to IP literals only (IPv4, or IPv6 without brackets). Validate before calling: on iOS one invalid entry makes `CYLCronet` ignore the whole map silently; on Android `cylcronet` throws `IllegalArgumentException`.
- iOS `CYLCronet.setHostMappings` before `start` does nothing: pass the first answers in `options.hostMappings`. Android keeps them for the engine `start` builds.
- Tell the user, before they ship: **iOS Cronet is frozen at 107 (November 2022)**. Google removed iOS Cronet in M108, so it cannot be rebuilt from current Chromium and has no security fixes since. For WebView HTTPDNS on iOS 17+ prefer `CYLLocalProxy`, which does not use Cronet.
- Mini programs cannot do IP direct connection at all. Say so instead of trying workarounds.
- Do not change the user's minimum OS versions silently. Android needs minSdk 24 for cylcronet (21 for cyllocalproxy); iOS needs 12 for Cronet and 17 for the proxy to take effect.
- Do not commit the user's HTTPDNS account IDs or keys into the app code you write; read them from their existing config.

## 4. Verify before reporting done

Run what the project supports and report each result as passed, failed (with output) or not possible here:
- iOS: `xcodebuild -resolvePackageDependencies`, then a build for a simulator destination.
- Android: `./gradlew :app:assembleDebug`; check the APK contains `lib/*/libcronet.155.0.8059.16.so` when cylcronet is used.
- Flutter: `flutter pub get`, `flutter analyze`, `flutter build apk --debug` (and `flutter build ios --no-codesign` on macOS).
- React Native: `npx tsc --noEmit`, `cd android && ./gradlew assembleDebug`, `cd ios && pod install`.
- A runtime check on a device or emulator when available: one request to an HTTPS host mapped to a known IP, and confirm the response (and, for WebView, that the page loads with the proxy applied).

If something fails, read [references/troubleshooting.md](references/troubleshooting.md) before changing the integration.
