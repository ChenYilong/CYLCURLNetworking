# WeChat Mini Program usage / 微信小程序使用说明

安装方式见 [cross-platform-feasibility.md](cross-platform-feasibility.md) 的“使用方式”；接口对照见 [Cross-Platform-API.md](Cross-Platform-API.md)。
Installation: the "使用方式" section there. API map: [Cross-Platform-API.md](Cross-Platform-API.md).

包 / package: `packages/miniprogram`

**没有 Cronet，也没有 IP 直连：请求走 `wx.request`。 / No Cronet and no IP direct connection.**

```js
const cronet = require('cyl-curl-networking-miniprogram');
await cronet.start();
const r = await cronet.request('https://api.example.com/ping'); // r.body: ArrayBuffer
```

- 域名必须在小程序的合法域名列表中。 / The domain must be on the allow list.
- `setHostMappings` 只告警一次，不生效。 / It warns once and does nothing.
- `enableBrotli`、`userAgent` 被忽略。 / Both are ignored.
- 错误码：`not_started`（未 `start`）、`network`。 / Those are the error codes.

测试 / tests: `cd packages/miniprogram && npm test`

## OkHttp 风格客户端（未在微信中验证） / OkHttp-style client (not verified in WeChat)

与其他平台同形；只有 `wx.request` 一个引擎。只用模拟的 `wx` 测过（12 个测试含旧接口），**没在微信开发者工具里跑过**。
Same shape as the other platforms; the only engine is `wx.request`. Tested against a mocked `wx` only (12 tests with the old API), **never run in WeChat DevTools**.

```js
const { CylHttpClient } = require('cyl-curl-networking-miniprogram');

const client = new CylHttpClient({ callTimeoutMs: 15000 });
const call = client.newCall({ url: 'https://api.example.com/x', method: 'POST', headers: { 'content-type': 'application/json' }, body: '{}' });
const r = await call.execute();   // call.cancel() aborts the wx request; a call runs once
console.log(r.code, r.header('content-type'), r.text());
```

- `engine` 只能是 `default` 或 `wx`；`okhttp`、`libcurl`、`cronet` 抛 `unsupported`，`followRedirects: false` 同样（微信总是跟随）。 / Other engines and `followRedirects: false` throw `unsupported`.
- `hostMappings` 先按其他平台的规则检查，再告警一次并忽略。 / Checked by the same rules, then ignored with one warning.
- `callTimeoutMs` 到时 `abort()` 并以 `timeout` 失败；`connectTimeoutMs` 忽略。 / `callTimeoutMs` aborts; `connectTimeoutMs` is ignored.
- 请求检查与 Android 一致：只接受 http(s)；POST、PUT、PATCH 要有 body，GET、HEAD 不能有。同名请求头合并。 / Requests are checked as on Android; repeated request header names are joined.
- `protocol` 为空，`engine` 为 `wx.request`。 / `protocol` is empty.
- 错误码 / error codes: `invalid_argument`, `network`, `canceled`, `timeout`, `already_executed`, `unsupported`.
