# Changelog

## Unreleased

- **[EN]** React Native, Flutter and mini program: an OkHttp-style client (`createClient` / `CylHttpClient`, `newCall`, `execute`, `cancel`) with the same host-mapping rules and request checks as Android. Additive; `CylCronet` is unchanged. Android ran on an emulator for Flutter and React Native, iOS on a simulator with the library of PR #29 laid over it; **not run on a real iPhone, and the mini program ran only in the WeChat DevTools simulator, not on a phone** ([Test-Handoff.md](docs/Test-Handoff.md)). Android needs `cylEnginesVersion` (and Kotlin 2.1 or later in a React Native app). iOS needs the environment variable `CYL_NETWORKING_ENGINES=libcurl|cronet`; each client has its own settings, and on Cronet the app calls `CylCronet.start()` first, `followRedirects=false` is `unsupported`, `protocol` is empty and there is no connect timeout; on libcurl, keeping host mappings apart between clients needs PR #29. The mini program has only `wx.request`.
  **[CN]** React Native、Flutter、小程序：OkHttp 风格客户端，主机映射规则与请求检查同 Android；新增、不改 `CylCronet`。Flutter 与 React Native 的 Android 在模拟器上跑通，iOS 在模拟器上叠加 PR #29 的库跑通；**未在真机 iPhone 上运行，小程序只在微信开发者工具模拟器中运行过**，见 Test-Handoff.md。iOS 用环境变量 `CYL_NETWORKING_ENGINES` 开启；Cronet 需应用先 `CylCronet.start()`，不支持 `followRedirects=false`，`protocol` 为空，无连接超时；libcurl 上客户端之间的主机映射隔离需要 PR #29。

- The Claude plugin (`.claude-plugin/plugin.json`) and the skill carry the release version; a mirror tag must match it.
  插件与 skill 使用发布版本号，镜像标签必须一致。

- **[EN] BREAKING:** the Swift package, and the iOS manifests of the Flutter plugin and the React Native module, need Swift tools 6.1.
  **[CN]** 破坏性变更：Swift 包，以及 Flutter 插件和 React Native 模块的 iOS 清单，需要 Swift tools 6.1。
- **[EN]** iOS: `CYLNetworkEngine`, one protocol-based API over libcurl (default, product `CYLCurl`) or Cronet, chosen
  by a package trait ([docs](docs/Network-Engines.md)).
  **[CN]** iOS：`CYLNetworkEngine`，由 package trait 选择 libcurl（默认）或 Cronet。
- **[EN]** Android libcurl engine: a redirect from http to https is now verified with the CA (it failed with curl error 60).
  **[CN]** Android libcurl 引擎：http 跳转到 https 现在会用 CA 校验（此前报 curl 错误 60）。
- **[EN] BREAKING (iOS `CYLCurl`, never released):** `CYLCurlConfiguration.default()` is now
  `defaultConfiguration()` (the Objective-C name is unchanged), and `CYLCURL_SDK_VERSION` is now `kCYLCurlSDKVersion`.
  **[CN]** 破坏性变更（iOS `CYLCurl`，未发布过）：`default()` 改名为 `defaultConfiguration()`，`CYLCURL_SDK_VERSION` 改名为 `kCYLCurlSDKVersion`。
- **[EN]** Android libcurl engine: `hostMappings` (HTTPDNS), for every port and redirect.
  **[CN]** Android libcurl 引擎：支持 `hostMappings`（HTTPDNS）。
- **[EN]** Android: `enqueue` reports a `RuntimeException` or a `LinkageError` (a missing native library) from an engine to `onFailure` instead of losing the callback.
  **[CN]** Android：`enqueue` 中引擎抛出的 `RuntimeException` 或 `LinkageError`（缺少原生库）会回调 `onFailure`，不再丢失回调。
- **[EN]** Android libcurl engine: a redirect of a PUT, PATCH or DELETE (307, 308) keeps the method; `CURLOPT_FOLLOWLOCATION` was `3` (first request only) instead of `2` (`CURLFOLLOW_OBEYCODE`). A `hostMappings` address with a port (`1.2.3.4:8443`) is rejected at construction.
  **[CN]** Android libcurl 引擎：PUT、PATCH、DELETE 的 307、308 跳转现在保留请求方法（此前 `CURLOPT_FOLLOWLOCATION` 误用 `3`，仅首个请求保留，应为 `2`）；带端口的 `hostMappings` 地址在构造时即被拒绝。
- **[EN]** Android: `cyl-curl-networking`, an OkHttp-style client whose engine is OkHttp (default), libcurl
  (`cyl-curl-networking-engine-curl`) or Cronet (`cyl-curl-networking-engine-cronet`) ([docs](docs/Network-Engines-Android.md)).
  **[CN]** Android：OkHttp 风格客户端，引擎可选 OkHttp（默认）、libcurl、Cronet。

- **[EN]** HarmonyOS: `setHostMappings` and both engines' `hostMappings` now throw on an empty or `host:port` name, an address with a port, brackets or a zone id (`%`), as the Android libcurl engine does; the libcurl engine keeps the method of a PUT, PATCH or DELETE across a 307 or 308 redirect.
  **[CN]** 鸿蒙：`setHostMappings` 与两个引擎的 `hostMappings` 对空主机名、`host:port`、带端口/方括号/区域 ID（`%`）的地址会抛错，与 Android libcurl 引擎一致；libcurl 引擎在 307、308 跳转时保留 PUT、PATCH、DELETE 方法。
- **[EN]** HarmonyOS: `CylHttpClient`, an OkHttp-style client whose engine is RCP (default) or libcurl
  (`cyl-curl-networking-engine-curl`) ([docs](docs/Network-Engines-HarmonyOS.md)). Unverified: written without DevEco Studio.
  **[CN]** 鸿蒙：OkHttp 风格客户端，引擎可选 RCP（默认）、libcurl；未验证。

## 0.3.0 (2026-12-15)

- **[EN] BREAKING:** packages are renamed; the 2017 libcurl layer is removed (readable at tag 0.2.0).
  **[CN]** 破坏性变更：包改名；删除 2017 年的 libcurl 旧层（0.2.0 标签可查）。

| 0.2.0 | 0.3.0 |
|:---|:---|
| `com.chenyilong:cylcronet` | `io.github.chenyilong:cyl-curl-networking-cronet` |
| `com.chenyilong:cyllocalproxy` | `io.github.chenyilong:cyl-curl-networking-local-proxy` |
| Flutter `cyl_cronet`, `package:cyl_cronet/…` | `cyl_curl_networking`, `package:cyl_curl_networking/…` |
| `react-native-cyl-cronet` | `cyl-curl-networking-react-native` |
| `miniprogram-cyl-cronet` | `cyl-curl-networking-miniprogram` |
| `@chenyilong/cyl_cronet` | `cyl-curl-networking` |

## 0.2.0 (2026-12-15)

First tagged release / 第一个打标签的版本。

- **[EN]** Versioned installs: SwiftPM `from: "0.2.0"`, Gradle `0.2.0`, Flutter `ref: 0.2.0`, React Native, mini
  program and HarmonyOS packages attached to the release. The Android AAR declares its permissions.
  **[CN]** 按版本号接入；Android AAR 自带权限声明；React Native、小程序、鸿蒙的包随 Release 提供。

- **[EN] BREAKING:** the React Native iOS module needs React Native 0.87+ with Swift Package Manager; no CocoaPods.
  **[CN]** 破坏性变更：React Native iOS 模块需要 0.87+ 和 Swift Package Manager，不再支持 CocoaPods。
- **[EN]** The demo is a Swift app on the Swift package; the 2017 demo project and its bundled libraries are removed.
  **[CN]** Demo 改为使用 Swift 包的 Swift 应用；2017 年的 Demo 工程和自带的第三方库已删除。
- **[EN]** Flutter plugin installs on stable Flutter and builds on AGP 9.1; React Native entry points use the sources.
  **[CN]** Flutter 插件可在稳定版安装并用 AGP 9.1 构建；React Native 入口指向源码。
- **[EN]** Usage guides per platform, API map, lifecycle notes and CI rules.
  **[CN]** 各平台用法、接口对照、生命周期说明与 CI 规则。
- **[EN]** Project documentation and agent rules written for this repository.
  **[CN]** 为本仓库编写项目文档和代理规则。
- **[EN]** Cronet packages for iOS, Android, Flutter, React Native, mini program and HarmonyOS (PR #1).
  **[CN]** iOS、Android、Flutter、React Native、小程序、HarmonyOS 的 Cronet 包（PR #1）。
- **[EN]** Initial import of the libcurl networking layer and demo (2017 sources).
  **[CN]** 首次导入基于 libcurl 的网络层和 Demo（2017 年代码）。
