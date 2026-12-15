# CYLCURLNetworking

Networking for CYLWeb on every platform, built on Cronet (Chromium's network stack), with IP direct connection (HTTPDNS) that keeps the host name for SNI and certificate checks.

CYLWeb 全平台网络库：基于 Cronet（Chromium 网络栈），支持 IP 直连（HTTPDNS），SNI 与证书校验仍使用域名。

| Platform | Package | Underlying stack | Status |
| --- | --- | --- | --- |
| iOS (SPM) | `Package.swift` → products `Cronet`, `CYLCronet` | Cronet 107.0.5304.114 (`Binaries/ios`) | packaged; wrapper not yet compiled on Xcode |
| Android (Gradle) | `com.chenyilong:cylcronet:0.1.0` from `Binaries/android/maven` | Cronet 155 (`org.chromium.net:cronet-embedded:500.1.0`) | built and unit-tested |
| Flutter | `packages/flutter/cyl_cronet` | wraps iOS + Android | Dart tests pass; Android APK builds |
| React Native | `packages/react-native` | wraps iOS + Android | TS tests pass; Android module compiles |
| WebView HTTPDNS proxy | iOS: SPM product `CYLLocalProxy` (iOS 17+); Android: `com.chenyilong:cyllocalproxy:0.1.0` | local CONNECT proxy, no Cronet | Android tested end to end incl. TLS SNI; iOS parser tested, Network code not compiled |
| WeChat mini program | `packages/miniprogram` | `wx.request` (no Cronet, no IP direct connection) | tests pass |
| HarmonyOS NEXT | `packages/harmonyos/cyl_cronet` | system RCP DNS rules (no Cronet) | not compiled |

Android (Gradle):

```kotlin
// settings.gradle.kts → dependencyResolutionManagement.repositories
maven("https://raw.githubusercontent.com/ChenYilong/CYLCURLNetworking/claude/focused-hypatia-nx219r/Binaries/android/maven")
// app/build.gradle.kts
implementation("com.chenyilong:cylcronet:0.1.0")
```

iOS (SPM):

```swift
.package(url: "https://github.com/ChenYilong/CYLCURLNetworking.git", branch: "claude/focused-hypatia-nx219r")
// .product(name: "CYLCronet", package: "CYLCURLNetworking")
```

Integrating with a coding agent: copy [`skills/cylcurlnetworking`](skills/cylcurlnetworking/SKILL.md) into your app's `.claude/skills/` (see [skills/README.md](skills/README.md)), then ask the agent to integrate CYLCURLNetworking.

用编码 Agent 集成：把 `skills/cylcurlnetworking` 复制到 App 的 `.claude/skills/`，然后让 Agent 集成 CYLCURLNetworking。

Docs:

- [docs/cross-platform-feasibility.md](docs/cross-platform-feasibility.md): feasibility on every platform, what was verified, risks
- [docs/cronet-ios.md](docs/cronet-ios.md): iOS Cronet usage and repackaging
- [docs/cyllocalproxy.md](docs/cyllocalproxy.md): CYLLocalProxy usage (WebView HTTPDNS through a local CONNECT proxy)
- [docs/webview-local-server-research.md](docs/webview-local-server-research.md): local server vs. local CONNECT proxy for WKWebView / Android WebView (Vapor, GCDWebServer, NanoHTTPD, WebViewAssetLoader…)
- [docs/chromium-cronet-research.md](docs/chromium-cronet-research.md): research on building and distributing Chromium/Cronet
- [docs/cronet-ios-cylwebviewcontroller-validation.md](docs/cronet-ios-cylwebviewcontroller-validation.md): Cronet in CYLWebViewController

> iOS Cronet is frozen at 107 (Google dropped iOS Cronet in M108). Read the iOS risk notes before shipping it.
