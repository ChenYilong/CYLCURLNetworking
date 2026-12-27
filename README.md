# CYLCURLNetworking

Networking for CYLWeb on every platform, built on Cronet (Chromium's network stack), with IP direct connection (HTTPDNS) that keeps the host name for SNI and certificate checks.

CYLWeb 全平台网络库：基于 Cronet（Chromium 网络栈），支持 IP 直连（HTTPDNS），SNI 与证书校验仍使用域名。

| Platform | Package | Underlying stack | Status |
| --- | --- | --- | --- |
| iOS (SPM), Alamofire-style Swift API | product `CYLCURLNetworking` ([docs](docs/CYLCURLNetworking.md)) | calls Cronet directly; `resolve` / `connectTo` SNI headers; iOS 15+ | verified on an iOS 27.2 simulator |
| iOS (SPM), one entry over two engines | product `CYLNetworkEngine` ([docs](docs/Network-Engines.md), [protocols](docs/Network-Engine-Protocols.md)) | libcurl (default) or Cronet, by package trait; `CYLNetworkEngineProtocol` covers the CYLCurl interfaces | in 1.101.2 and later (SwiftPM `from: "1.101.2"`; Swift tools 6.1); tested on an iOS 26.1 simulator |
| iOS (SPM) | `Package.swift` → products `Cronet`, `CYLCronet` | Cronet 154.0.8037.49 built from source (`Binaries/ios`), iOS 15+ | IP direct connection verified on an iOS 27.2 simulator |
| Android (Gradle), OkHttp-style API | `io.github.chenyilong:cyl-curl-networking:1.101.2` + optional `cyl-curl-networking-engine-curl:1.101.2`, `cyl-curl-networking-engine-cronet:1.101.2` (modules `:cylnetworking`, `:cylnetworking-curl`, `:cylnetworking-cronet`; [docs](docs/Network-Engines-Android.md)); in 1.101.2 and later | engine switchable: OkHttp (default), libcurl 8.24.0 (OpenSSL, nghttp2), Cronet | JVM tests pass; libcurl and Cronet engines sent requests on an API 35 emulator; no real device |
| Android (Gradle) | `io.github.chenyilong:cyl-curl-networking-cronet:1.101.2` from `Binaries/android/maven` | Cronet 155 (`org.chromium.net:cronet-embedded:500.1.0`) | verified on an Android 15 emulator from source; the AAR declares its permissions since 0.2.0 |
| Flutter | `packages/flutter/cyl_cronet` | wraps iOS + Android | Dart tests pass; iOS verified on a simulator; Android APK builds |
| React Native | `packages/react-native` | wraps iOS + Android | TS tests pass; iOS verified on a simulator through Swift Package Manager (React Native 0.87+; no CocoaPods) |
| WebView HTTPDNS proxy | iOS: SPM product `CYLLocalProxy` (iOS 17+); Android: `io.github.chenyilong:cyl-curl-networking-local-proxy:1.101.2` | local CONNECT proxy, no Cronet | verified with WebView on iOS 27.2 and Android 15 simulators |
| WeChat mini program | `packages/miniprogram` | `wx.request` (no Cronet, no IP direct connection) | tests pass |
| HarmonyOS NEXT | `packages/harmonyos/cyl_cronet` | system RCP DNS rules (no Cronet) | `CylCronet` ran on a HarmonyOS emulator (2026-12-15); the OkHttp-style client with RCP and libcurl engines ([docs](docs/Network-Engines-HarmonyOS.md)) compiles; tested on an x86_64 emulator; arm64-v8a and real devices never ran. |

iOS 示例 / iOS demo: open `CYLCURLNetworkingDemo/CYLCURLNetworkingDemo.xcodeproj` (Swift; the released package through Swift Package Manager, integrated by following the skill).

Versions / 版本：newest at [Releases](https://github.com/ChenYilong/CYLCURLNetworking/releases/latest)；最新版本号见该页。

Android (Gradle):

```kotlin
// settings.gradle.kts → dependencyResolutionManagement.repositories
maven("https://raw.githubusercontent.com/ChenYilong/CYLCURLNetworking/master/Binaries/android/maven")
// app/build.gradle.kts
implementation("io.github.chenyilong:cyl-curl-networking-cronet:1.101.2")
```

iOS (SPM):

```swift
.package(url: "https://github.com/ChenYilong/CYLCURLNetworking.git", from: "1.101.2")
// .product(name: "CYLCronet", package: "CYLCURLNetworking")
```

Integrating with a coding agent: install the skill as a Claude Code plugin (`claude plugin marketplace add ChenYilong/CYLCURLNetworking`, then `claude plugin install cylcurlnetworking-skills@cylcurlnetworking`) or copy [`docs/instructions/skills/cylcurlnetworking`](docs/instructions/skills/cylcurlnetworking/SKILL.md) into the app's `.claude/skills/`, then ask the agent to integrate CYLCURLNetworking. The step-by-step guide for integrators (what to prepare, example requests per platform, what the agent does, a checklist, updating) is [docs/instructions/skills/README.md](docs/instructions/skills/README.md). The Swift Package Manager source mirror, with the same guide on its front page, is [CYLCURLNetworking-Swift](https://github.com/ChenYilong/CYLCURLNetworking-Swift) .
集成方使用 skill 的详细步骤见 [docs/instructions/skills/README.md](docs/instructions/skills/README.md)（英文）。

Switchable engines (libcurl or Cronet; OkHttp on Android) are in release 1.101.2 and later: see "Switchable engines" in [docs/instructions/skills/README.md](docs/instructions/skills/README.md). The Swift package of 1.101.2 needs Swift tools 6.1.
可切换引擎（libcurl / Cronet，Android 另有 OkHttp）随 1.101.2 及之后的发布版提供，见上述文档；1.101.2 的 Swift 包需要 Swift tools 6.1。

OkHttp-style client (`createClient` in React Native, `CylHttpClient` in Flutter, the mini program and Android/HarmonyOS; [React Native](docs/Usage-ReactNative.md), [Flutter](docs/Usage-Flutter.md), [mini program](docs/Usage-MiniProgram.md)) is in release 1.101.2 and later (not in 0.3.0). It needs the engines switched on: on Android the Gradle property `cylEnginesVersion` (the engine artifacts are in `Binaries/android/maven` since 1.101.2), on iOS the environment variable `CYL_NETWORKING_ENGINES=libcurl` (or `cronet`) in the shell that builds the app. Without them its calls fail with `unsupported`.
OkHttp 风格客户端（React Native 的 `createClient`，Flutter、小程序、Android、鸿蒙的 `CylHttpClient`）随 1.101.2 及之后的发布版提供（0.3.0 没有）；需要开启引擎：Android 用 Gradle 属性 `cylEnginesVersion`，iOS 在构建 App 的 shell 里设环境变量 `CYL_NETWORKING_ENGINES=libcurl`（或 `cronet`）。没开启时调用失败为 `unsupported`。

Docs:

- [docs/cross-platform-feasibility.md](docs/cross-platform-feasibility.md): feasibility on every platform, what was verified, risks
- [docs/cronet-ios.md](docs/cronet-ios.md): iOS Cronet usage and repackaging
- [docs/cyllocalproxy.md](docs/cyllocalproxy.md): CYLLocalProxy usage (WebView HTTPDNS through a local CONNECT proxy)
- [docs/webview-local-server-research.md](docs/webview-local-server-research.md): local server vs. local CONNECT proxy for WKWebView / Android WebView (Vapor, GCDWebServer, NanoHTTPD, WebViewAssetLoader…)
- [docs/chromium-cronet-research.md](docs/chromium-cronet-research.md): research on building and distributing Chromium/Cronet
- [docs/cronet-ios-cylwebviewcontroller-validation.md](docs/cronet-ios-cylwebviewcontroller-validation.md): Cronet in CYLWebViewController

> iOS Cronet is built here from the naiveproxy source (Google stopped at M108). Read [docs/cronet-ios.md](docs/cronet-ios.md) before shipping it.

![iOS demo, iOS 27.2 iPhone 17 Pro simulator, Xcode 27.2, commit 5b048ed, 2026-12-15 13:47](docs/assets/ios-27.2-iphone17pro-sim-demo-resolve-5b048ed-20261215.png)
