# Flutter usage / Flutter 使用说明

安装方式见 [cross-platform-feasibility.md](cross-platform-feasibility.md) 的“使用方式”；接口对照见 [Cross-Platform-API.md](Cross-Platform-API.md)。
Installation: the "使用方式" section there. API map: [Cross-Platform-API.md](Cross-Platform-API.md).

包 / package: `packages/flutter/cyl_cronet` (Android, iOS)

```dart
await CylCronet.start(const CylCronetOptions(hostMappings: {'api.example.com': '203.0.113.10'}));
final r = await CylCronet.request('https://api.example.com/ping', method: 'GET');
print('${r.status} ${r.body.length}');
await CylCronet.setHostMappings({'api.example.com': '203.0.113.11'});
```

- `body` 是 `Uint8List`；重复响应头用 `, ` 合并。 / Bytes in and out; repeated headers are joined.
- 失败抛 `PlatformException`，`code`: `network`、`invalid_argument`、`not_started`。 / Failures carry those codes.
- iOS 和 Android 上未 `start` 就请求都返回 `not_started`。 / Both return that code for a request before `start`.
- iOS 依赖 Flutter 的 SPM 集成：`flutter config --enable-swift-package-manager`。 / iOS needs Flutter's SPM support.

## OkHttp 风格客户端 / OkHttp-style client

与 Android、HarmonyOS 同形；新增、不改 `CylCronet`。14 个 Dart 测试通过，Android 和 iOS 均已在模拟器上跑通（iOS 的提交与数量见 [Test-Handoff.md](Test-Handoff.md)）；**未在真机 iPhone 上运行**。
Same shape as Android and HarmonyOS; additive, `CylCronet` is unchanged. 14 Dart tests pass; Android ran on an emulator and iOS on a simulator (commit and counts of the iOS runs in [Test-Handoff.md](Test-Handoff.md)); **not run on a real iPhone.**

```dart
final client = CylHttpClient(const CylClientOptions(
  engine: CylEngine.libcurl,
  hostMappings: {'api.example.com': '203.0.113.10'},
  callTimeout: Duration(seconds: 15),
));
final call = client.newCall(CylRequest('https://api.example.com/x', method: 'PUT', body: utf8.encode('hi')));
final r = await call.execute();   // call.cancel(); a call runs once
print('${r.code} ${r.engine} ${r.protocol} ${r.text()}');
await client.close();
```

- 引擎 / engines: Android `okhttp`, `libcurl`, `cronet`; iOS only the package trait's engine.
- 错误 / errors: `CylIOException.code` = `invalid_argument`, `not_started`, `network`, `canceled`, `timeout`, `already_executed`, `unsupported`.
- Android 开启 / enable: Gradle property `cylEnginesVersion=<version>`（步骤见 / steps in [Test-Handoff.md](Test-Handoff.md)）。没开启时 `execute` 失败为 `unsupported`。 / Otherwise calls fail with `unsupported`.
- Android `hostMappings`：`okhttp`、`libcurl` 按客户端生效；`cronet` 用 `CylCronet.start` 的映射。请求检查与 Android 一致（http(s)；POST、PUT、PATCH 要有 body）。 / On Android, per-client mappings for `okhttp` and `libcurl`; `cronet` takes those of `CylCronet.start`. Requests are checked as on Android.
- iOS 开启 / enable on iOS: 在运行 `flutter build` 或 `flutter run` 的 shell 里设环境变量 `CYL_NETWORKING_ENGINES=libcurl`（或 `cronet`）；改了变量后运行 `flutter clean`。清单需要 Swift tools 6.1（不开引擎也一样）。 / Set the environment variable `CYL_NETWORKING_ENGINES` to `libcurl` or `cronet` in the shell that runs `flutter build` or `flutter run`; run `flutter clean` after changing it. 不设变量时调用失败为 `unsupported`。 / Without the variable calls fail with `unsupported`. The manifest needs Swift tools 6.1, with or without the engines.
- iOS 客户端 / iOS clients: 每个客户端有自己的设置。响应带响应头、最终 URL 和原因短语；`protocol` 只有 libcurl 填写（`followRedirects=false` 返回的 3xx 也为空，且无 body）。`cancel()` 和 `callTimeout` 会停止请求。 / Each client has its own settings. Responses carry the headers, the final URL and the reason phrase; `protocol` is filled on libcurl only (empty, like the body, on a 3xx returned with `followRedirects=false`). `cancel()` and `callTimeout` stop the request.
- iOS Cronet: 应用先调用 `CylCronet.start()`，否则 `not_started`；`followRedirects=false` 报 `unsupported`；`protocol` 为空；没有连接超时；`hostMappings` 按客户端生效。 / The app calls `CylCronet.start()` first (`not_started` otherwise); `followRedirects=false` fails with `unsupported`; `protocol` is empty; there is no connect timeout; `hostMappings` apply per client.
- iOS libcurl: 客户端之间的主机映射互不影响，靠 [PR #29](https://github.com/ChenYilong/CYLCURLNetworking/pull/29) 的修复（`CURLOPT_CONNECT_TO`），1.101.2 已包含。 / Host mappings of one client do not reach another: the fix of PR #29 (`CURLOPT_CONNECT_TO`) does it, and 1.101.2 includes it.
- iOS Cookie: 两个引擎都把 Cookie 存在 `HTTPCookieStorage.shared`，所以客户端之间、客户端与应用共用 Cookie（同 `CylCronet`）；Android 不保存。要隔离就自己在 `headers` 里发 `Cookie`。 / Both engines keep cookies in `HTTPCookieStorage.shared`, so clients and the app share them (as `CylCronet` does); Android keeps none. To keep them apart, send your own `Cookie` header. The verify scripts check the sharing (`cookies-shared`).
- iOS hot restart: 完全重启（hot restart）后用新 client 即可，进行中的请求在服务器端被中断；插件没有收到重启通知，所以别指望旧 client 的结果。 / After a full hot restart, new clients work and a request in flight was seen to lose its connection at the server; the plugin is not told about the restart, so do not wait for the result of an old client (checked on iOS with `MODE=restart scripts/verify-flutter/run.sh`).
- Android hot restart: 插件在重启前（`onPreEngineRestart`）取消进行中的请求并丢弃 client。 / On Android the plugin cancels the calls in flight and drops the clients before the restart (`onPreEngineRestart`).
