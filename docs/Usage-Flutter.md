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
- iOS 上未 `start` 就请求不会返回 `not_started`，而是触发 `NSAssert`。 / On iOS a request before `start` hits an
  assertion instead.
- iOS 依赖 Flutter 的 SPM 集成：`flutter config --enable-swift-package-manager`。 / iOS needs Flutter's SPM support.
