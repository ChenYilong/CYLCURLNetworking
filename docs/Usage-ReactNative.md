# React Native usage / React Native 使用说明

安装方式见 [cross-platform-feasibility.md](cross-platform-feasibility.md) 的“使用方式”；接口对照见 [Cross-Platform-API.md](Cross-Platform-API.md)。
Installation: the "使用方式" section there. API map: [Cross-Platform-API.md](Cross-Platform-API.md).

包 / package: `packages/react-native` (Android, iOS)

```ts
import CylCronet from 'cyl-curl-networking-react-native';

await CylCronet.start({ hostMappings: { 'api.example.com': '203.0.113.10' } });
const r = await CylCronet.request('https://api.example.com/ping', { method: 'GET' });
console.log(r.status, r.bodyBase64);
```

- 请求体和响应体都是 base64（`bodyBase64`）。 / Bodies cross the bridge as base64.
- 重复响应头用 `, ` 合并。 / Repeated headers are joined.
- 错误码 `network`、`not_started`（两端）；Android 另有 `invalid_argument`。 / Both report `network` and
  `not_started`; `invalid_argument` is Android only.
- **iOS 只支持 Swift Package Manager**（React Native 0.87+，只支持新架构）。仍用 CocoaPods 的应用先执行
  `npx react-native spm add --deintegrate`；`pod install` 会报错并给出这条命令。0.89 起新项目默认就是 SwiftPM。
  `Cronet.framework` 自动嵌入，不用改 App target。 / iOS is Swift Package Manager only (React Native 0.87 or later,
  New Architecture). A CocoaPods app runs `npx react-native spm add --deintegrate` first. `Cronet.framework` is
  embedded without extra steps.
- 包里的 `cyl-curl-networking-react-native.podspec` 只是占位：React Native CLI 找到它才认为这个包有 iOS 代码。 / The `.podspec`
  is only a marker: React Native's CLI needs the file to find the iOS code.
- 原生模块未链接时抛错，重新构建 App。 / An unlinked module throws; rebuild the app.
