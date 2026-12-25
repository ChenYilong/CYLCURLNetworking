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

## OkHttp 风格客户端 / OkHttp-style client

与 Android `CYLHttpClient`、HarmonyOS `CylHttpClient` 同形，新增、不改 `CylCronet`。17 个 JS 测试通过，Android 和 iOS 均已在模拟器上跑通（iOS 的提交与数量见 [Test-Handoff.md](Test-Handoff.md)）；**未在真机 iPhone 上运行**。
Same shape as Android `CYLHttpClient` and HarmonyOS `CylHttpClient`; additive, `CylCronet` is unchanged. 17 JS tests pass; Android ran on an emulator and iOS on a simulator (commit and counts of the iOS runs in [Test-Handoff.md](Test-Handoff.md)); **not run on a real iPhone.**

```ts
import { createClient } from 'cyl-curl-networking-react-native';

const client = createClient({ engine: 'libcurl', hostMappings: { 'api.example.com': '203.0.113.10' }, callTimeoutMs: 15000 });
const call = client.newCall({ url: 'https://api.example.com/x', method: 'PUT', headers: [['Content-Type', 'text/plain']], body: 'hi' });
const r = await call.execute();   // call.cancel() ; a call runs once
console.log(r.code, r.engine, r.protocol, r.text());
await client.close();
```

- 引擎 / engines: `default`, `okhttp`, `libcurl`, `cronet` (Android: all three; iOS: only the package trait's engine, others reject with `unsupported`).
- 错误码 / error codes: `invalid_argument`, `not_started`, `network`, `canceled`, `timeout`, `already_executed`, `unsupported`.
- Android 开启 / enable on Android: Gradle property `cylEnginesVersion=<version>`；引擎制品随 1.101.2 及之后的发布版提供（0.3.0 没有），要测比发布版更新的源码时的步骤见 [Test-Handoff.md](Test-Handoff.md)。 / The engine artifacts are in release 1.101.2 and later (not in 0.3.0); steps for source newer than a release are in Test-Handoff.md. 没设置时 `createClient` 抛 `unsupported`。 / Without it `createClient` throws `unsupported`.
- Android 开启引擎时应用要用 Kotlin 2.1 或更高：引擎带来的 OkHttp 5.3.2 用 Kotlin 2.2 编译，React Native 0.79 默认的 2.0.21 编译失败。在应用的 `android/build.gradle` 里把 `kotlinVersion` 和 `kotlin-gradle-plugin` 设为 `2.1.21`。 / With the engines the app needs Kotlin 2.1 or later: React Native 0.79 defaults to 2.0.21, which cannot read OkHttp 5.3.2. Set `kotlinVersion` and the `kotlin-gradle-plugin` version to `2.1.21` in the app's `android/build.gradle`. 开启引擎还会把 `okhttp-urlconnection` 升到 5.1.0，否则带 Cookie 的 `fetch` 会崩溃。 / The module also raises `okhttp-urlconnection` to 5.1.0, without which a `fetch` with cookies crashes.
- Android `hostMappings`：`okhttp`、`libcurl` 按客户端生效；`cronet` 用 `CylCronet.start` 的映射，传了会报 `invalid_argument`。 / On Android, per client for `okhttp` and `libcurl`; `cronet` takes them from `CylCronet.start` and rejects per-client ones.
- 请求检查与 Android 一致：只接受 http(s)；POST、PUT、PATCH 要有 body，GET、HEAD 不能有。 / Requests are checked as on Android.
- iOS 开启 / enable on iOS: 在运行 `react-native spm add` 和 `xcodebuild` 的 shell 里设环境变量 `CYL_NETWORKING_ENGINES=libcurl`（或 `cronet`）；改了变量后删除 App 的 DerivedData 和 `Package.resolved`。清单需要 Swift tools 6.1（不开引擎也一样）。 / Set the environment variable `CYL_NETWORKING_ENGINES` to `libcurl` or `cronet` in the shell that runs `react-native spm add` and `xcodebuild`; after changing it, delete the app's DerivedData and `Package.resolved`. 不设变量时 `createClient` 抛 `unsupported`。 / Without the variable `createClient` throws `unsupported`. The manifest needs Swift tools 6.1, with or without the engines.
- iOS 客户端 / iOS clients: 每个客户端有自己的设置。响应带响应头、最终 URL 和原因短语；`protocol` 只有 libcurl 填写（`followRedirects=false` 返回的 3xx 也为空，且无 body）。`cancel()` 和 `callTimeoutMs` 会停止请求。 / Each client has its own settings. Responses carry the headers, the final URL and the reason phrase; `protocol` is filled on libcurl only (empty, like the body, on a 3xx returned with `followRedirects=false`). `cancel()` and `callTimeoutMs` stop the request.
- iOS Cronet: 应用先调用 `CylCronet.start()`，否则 `not_started`；`followRedirects=false` 报 `unsupported`；`protocol` 为空；没有连接超时；`hostMappings` 按客户端生效。 / The app calls `CylCronet.start()` first (`not_started` otherwise); `followRedirects=false` fails with `unsupported`; `protocol` is empty; there is no connect timeout; `hostMappings` apply per client.
- iOS libcurl: 客户端之间的主机映射互不影响，靠 [PR #29](https://github.com/ChenYilong/CYLCURLNetworking/pull/29) 的修复（`CURLOPT_CONNECT_TO`），1.101.2 已包含。 / Host mappings of one client do not reach another: the fix of PR #29 (`CURLOPT_CONNECT_TO`) does it, and 1.101.2 includes it.
- iOS Cookie: 两个引擎都把 Cookie 存在 `HTTPCookieStorage.shared`，所以客户端之间、客户端与应用共用 Cookie（同 `CylCronet`）；Android 不保存。要隔离就自己在 `headers` 里发 `Cookie`。 / Both engines keep cookies in `HTTPCookieStorage.shared`, so clients and the app share them (as `CylCronet` does); Android keeps none. To keep them apart, send your own `Cookie` header. The verify scripts check the sharing (`cookies-shared`).
- iOS reload: 重新加载 JavaScript（reload）时模块 `invalidate()` 会取消所有 client，进行中的请求被取消，之后用新 client 即可。 / On a reload the module's `invalidate()` cancels every client: a request in flight is cancelled, and new clients work (checked on iOS with `MODE=reload scripts/verify-react-native/run.sh`).
- Android reload: 同样由模块的 `invalidate()` 取消进行中的请求并丢弃 client。 / The same on Android: the module's `invalidate()` cancels the calls in flight and drops the clients.
- 主机映射规则与 Android、鸿蒙一致 / host-mapping rules equal Android and HarmonyOS (`checkHostMappings`).
