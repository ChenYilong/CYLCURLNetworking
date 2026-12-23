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

与 Android、HarmonyOS 同形；新增、不改 `CylCronet`。14 个 Dart 测试通过，Android 已在模拟器上跑通；iOS 部分在模拟器 SDK 上编译通过，**新客户端没有在 iOS 上发过请求**。
Same shape as Android and HarmonyOS; additive, `CylCronet` is unchanged. 14 Dart tests pass and Android ran on an emulator; the iOS part builds for the simulator, **but the new client has sent no request on iOS.**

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
- Android 开启 / enable: Gradle property `cylEnginesVersion=<version>`（步骤见 / steps in [Test-Handoff.md](Test-Handoff.md)）。iOS: copy `ios/cyl_curl_networking/Package.engines.swift` over `Package.swift` (the plugin registers the handler when that target exists). 没开启时 `execute` 失败为 `unsupported`。 / Otherwise calls fail with `unsupported`.
- Android `hostMappings`：`okhttp`、`libcurl` 按客户端生效；`cronet` 用 `CylCronet.start` 的映射。请求检查与 Android 一致（http(s)；POST、PUT、PATCH 要有 body）。 / Per-client mappings for `okhttp` and `libcurl`; `cronet` takes those of `CylCronet.start`. Requests are checked as on Android.
- iOS 限制 / limits: no response headers, final URL or protocol; cancel takes effect when the engine returns.
