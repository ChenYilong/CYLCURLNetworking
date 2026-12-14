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
- 错误码 `network`、`not_started`（两端）；Android 另有 `invalid_argument`。 / Both report `network` and
  `not_started`; `invalid_argument` is Android only.
- **iOS 必须多做一步**：在 Xcode 里用 File → Add Package Dependencies 添加本仓库，并把 `Cronet` 产品加到 App target。否则 App 启动即崩溃（`Library not loaded: @rpath/Cronet.framework`），因为 `spm_dependency` 只链接不嵌入。 / iOS
  also needs the `Cronet` product on the app target, or the app stops at launch: `spm_dependency` links it into the
  pod only and does not embed it. `scripts/verify-react-native/add_cronet_to_app.rb` does the same from the command
  line.
- 需要 `USE_FRAMEWORKS=dynamic`（`spm_dependency` 的要求）。 / Install pods with `USE_FRAMEWORKS=dynamic`.
- 原生模块未链接时抛错，重新构建 App。 / An unlinked module throws; rebuild the app.
