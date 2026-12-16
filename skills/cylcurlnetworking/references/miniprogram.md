# WeChat mini program (`cyl-curl-networking-miniprogram`)

Full document: [Usage-MiniProgram.md](https://github.com/ChenYilong/CYLCURLNetworking/blob/master/docs/Usage-MiniProgram.md).

Tell the user first: a mini program cannot load native code, so there is **no Cronet and no IP direct connection**. Requests go through `wx.request`, DNS is resolved by WeChat, the domain must be on the mini program's request allow list, and a request to an IP address fails the TLS check. HTTPDNS-like routing needs server-side work (for example multi-region access or Anycast), not client code.

The package gives the same API so shared code runs:

1. `npm install https://github.com/ChenYilong/CYLCURLNetworking/releases/download/0.3.0/cyl-curl-networking-miniprogram-0.3.0.tgz`, then use Tools → Build npm in WeChat DevTools.
2. Use it:

```js
const cronet = require('cyl-curl-networking-miniprogram');
await cronet.start();
const r = await cronet.request('https://api.example.com/ping'); // r.status, r.headers, r.body (ArrayBuffer)
```

`setHostMappings` warns once and does nothing. `enableBrotli` and `userAgent` are ignored. Error codes: `not_started`, `network`. `enableQuic` and `enableHttp2` (default on) are passed to `wx.request`; WeChat decides. `start()` and `setHostMappings()` return a Promise; `body` may be a string, an ArrayBuffer or an object (passed to `wx.request` as `data`). Repeated response headers are joined with `, `. Package tests: `cd packages/miniprogram && npm test` (4 node tests against a mocked `wx`).
