# React Native usage / React Native 使用说明

安装方式见 [cross-platform-feasibility.md](cross-platform-feasibility.md) 的“使用方式”；接口对照见 [Cross-Platform-API.md](Cross-Platform-API.md)。
Installation: the "使用方式" section there. API map: [Cross-Platform-API.md](Cross-Platform-API.md).

包 / package: `packages/react-native` (Android, iOS)

```ts
import CylCronet from 'react-native-cyl-cronet';

await CylCronet.start({ hostMappings: { 'api.example.com': '203.0.113.10' } });
const r = await CylCronet.request('https://api.example.com/ping', { method: 'GET' });
console.log(r.status, r.bodyBase64);
```

- 请求体和响应体都是 base64（`bodyBase64`）。 / Bodies cross the bridge as base64.
- 重复响应头用 `, ` 合并。 / Repeated headers are joined.
- 错误码 `network`；Android 另有 `invalid_argument`、`not_started`。iOS 上未 `start` 就请求会触发 `NSAssert`。
  / `network` on both; the other codes are Android only, and iOS asserts when not started.
- 原生模块未链接时抛错，重新构建 App。 / An unlinked module throws; rebuild the app.
