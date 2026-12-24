# HarmonyOS NEXT (`cyl-curl-networking`)

Full document: [Usage-HarmonyOS.md](https://github.com/ChenYilong/CYLCURLNetworking/blob/master/docs/Usage-HarmonyOS.md).

Cronet has no HarmonyOS build. This package gives the same API over the system Remote Communication Kit (RCP); IP direct connection uses RCP static DNS rules, which keep the URL's host name for SNI and the certificate check.

**Status: ran on a HarmonyOS emulator, never on a real device.** Tell the user, and test on a device before relying on it.

1. Download https://github.com/ChenYilong/CYLCURLNetworking/releases/download/1.101.2/cyl-curl-networking-1.101.2.har into the project (for example `libs/`) and add `"cyl-curl-networking": "file:../libs/cyl-curl-networking-1.101.2.har"` to the entry module's `oh-package.json5`, then `ohpm install`. The package declares `ohos.permission.INTERNET`.
2. Use it:

```ts
import { CylCronet } from 'cyl-curl-networking';

CylCronet.start({ hostMappings: { 'api.example.com': '203.0.113.10' } });
const r = await CylCronet.request('https://api.example.com/ping');
CylCronet.setHostMappings({ 'api.example.com': '203.0.113.11' });
```

- `start` and `setHostMappings` are synchronous; both throw for a bad host mapping (since 1.101.2; 0.3.0 does not).
- Mapping rules are fixed to port 443.
- `setHostMappings` closes the old session at once, which may cancel requests in flight.
- `enableQuic`, `enableHttp2` and `enableBrotli` have no effect.
- Errors are plain `Error` objects without a code; `request` before `start` throws `Error('CylCronet.start() has not been called')`.
- `userAgent` is applied as the session's default `user-agent` header; repeated response headers are joined with `, `; `body` is an `ArrayBuffer`.
