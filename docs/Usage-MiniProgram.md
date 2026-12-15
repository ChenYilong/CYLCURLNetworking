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
