# Cross-platform API / 跨平台接口

按源码整理；各平台验证状态见 [cross-platform-feasibility.md](cross-platform-feasibility.md)。
Taken from the sources; verification state per platform is in that document.

## Calls / 调用

| | `start` | `setHostMappings` | `request` |
|:---|:---|:---|:---|
| iOS | `+[CYLCronet startWithOptions:]` | 重建引擎 / new engine | `requestWithURL:method:headers:body:completion:`, returns `CYLCronetTask` |
| Android | `CYLCronet.start(context, options)` | 重建引擎 / new engine | callback, returns `UrlRequest` |
| Flutter | `CylCronet.start(options)` | 同原生 / as native | `Future<CylCronetResponse>` |
| React Native | `CylCronet.start(options)` | 同原生 / as native | `Promise` |
| HarmonyOS | `CylCronet.start(options)` (sync) | 重建会话 / new session | `Promise` |
| Mini program | `start(options)` | 忽略 / ignored | `Promise` |

## OkHttp-style client / OkHttp 风格客户端 

| | 入口 / entry | 引擎 / engines | 状态 / state |
|:---|:---|:---|:---|
| Android | `CYLHttpClient.Builder().engine(...)` | OkHttp, libcurl, Cronet | 已有 / exists |
| HarmonyOS | `CylHttpClient` | RCP, libcurl | x86_64 模拟器通过，真机未跑 / ran on an x86_64 emulator, not on a device: [Network-Engines-HarmonyOS.md](Network-Engines-HarmonyOS.md) |
| React Native | `createClient(options).newCall(req).execute()` | Android 三种；iOS 取决于 trait / Android all three; iOS by trait | Android 模拟器、iOS 模拟器通过，提交与数量见 [Test-Handoff.md](Test-Handoff.md) / ran on an Android emulator and an iOS simulator; commit and counts in [Test-Handoff.md](Test-Handoff.md) |
| Flutter | `CylHttpClient(options).newCall(req).execute()` | 同上 / same | Android 模拟器、iOS 模拟器通过，提交与数量见 [Test-Handoff.md](Test-Handoff.md) / ran on an Android emulator and an iOS simulator; commit and counts in [Test-Handoff.md](Test-Handoff.md) |
| Mini program | `new CylHttpClient(options).newCall(req).execute()` | `wx.request` | 微信开发者工具模拟器，未上手机 / DevTools simulator, not on a phone |

主机映射规则相同：主机名不含 `:`、空白；地址不含空白、括号、`%`、端口；含 `:` 的地址至少两个 `:`。 / Host-mapping rules are the same everywhere.

## Response / 响应

| | body | 重复响应头 / repeated headers | 错误 / errors |
|:---|:---|:---|:---|
| iOS | `NSData` | `, ` | `NSError` |
| Android | `ByteArray` | `List<String>` | `Throwable` |
| Flutter | `Uint8List` | `, ` | `network`, `invalid_argument`, `not_started` |
| React Native | base64 | `, ` | `network`, `not_started`；`invalid_argument` 仅 Android / Android only |
| HarmonyOS | `ArrayBuffer` | `, ` | `Error` |
| Mini program | `ArrayBuffer` | `, ` | `network`, `not_started` |

## Differences / 差异

| 情况 / Case | iOS | Android |
|:---|:---|:---|
| 重复 `start` / second `start` | 忽略 / ignored | 重建引擎 / new engine |
| 未 `start` 请求 / request first | 回调错误，域 `CYLCronet`，返回 nil / error, nil task | `IllegalStateException` |
| 非法映射 / invalid mapping | 静默忽略 / silently ignored | `IllegalArgumentException` |

| 改映射后已有连接 / open connections after a new mapping | 新引擎不带旧连接 / not carried over | 新引擎不带旧连接 / not carried over |
| Cookie | 自动保存 / kept (`HTTPCookieStorage.shared`) | 不保存 / not kept |
| 证书被拒 / rejected certificate | `NSURLErrorDomain` `-1202`… | `ERR_CERT_*` |

WebView 代理 / proxy: iOS `CYLLocalProxy` (17+)、Android `cyllocalproxy`，见 [cyllocalproxy.md](cyllocalproxy.md)。
