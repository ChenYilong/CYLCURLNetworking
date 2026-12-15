# WeChat mini program (`miniprogram-cyl-cronet`)

Tell the user first: a mini program cannot load native code, so there is **no Cronet and no IP direct connection**. Requests go through `wx.request`; DNS is resolved by WeChat; the domain must be on the mini program's request allow list; a request to an IP address fails the TLS check. HTTPDNS-like results need server-side work (multi-region access, Anycast), not client code.

The package only gives the same API so shared code runs:

1. Copy `packages/miniprogram` into the mini program (or `npm install` it as a local `file:` dependency), then "构建 npm" in WeChat DevTools.
2. Use it:

```js
const cyl = require('miniprogram-cyl-cronet');
await cyl.start({ enableHttp2: true });
const r = await cyl.request('https://api.example.com/ping', { method: 'GET' });
// r.status, r.headers, r.body (ArrayBuffer)
```

`setHostMappings` logs one warning and does nothing. `userAgent` is ignored. `enableHttp2` / `enableQuic` are passed to `wx.request`.
