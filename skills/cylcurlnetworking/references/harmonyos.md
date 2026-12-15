# HarmonyOS NEXT (`@chenyilong/cyl_cronet`)

Cronet has no HarmonyOS build. This package gives the same API over the system Remote Communication Kit (RCP): IP direct connection uses RCP static DNS rules, which keep the URL's host name for SNI and certificate checks.

**Status: never compiled.** The maintainers had no HarmonyOS SDK. Before integrating, open it in DevEco Studio and check the RCP names in `src/main/ets/CylCronet.ets` (`rcp.createSession`, `requestConfiguration.dns.dnsRules`, `rcp.StaticDnsRule`, `rcp.Request`, `Response.effectiveUrl`) against the SDK; fix what does not compile. Tell the user this.

1. Copy `packages/harmonyos/cyl_cronet` into the project as a module and reference it: `"@chenyilong/cyl_cronet": "file:../cyl_cronet"` in the entry module's `oh-package.json5`.
2. The module declares `ohos.permission.INTERNET`.
3. Use it:

```ts
import { CylCronet } from '@chenyilong/cyl_cronet';

CylCronet.start({ hostMappings: { 'api.example.com': '203.0.113.10' } });
const r = await CylCronet.request('https://api.example.com/ping');
CylCronet.setHostMappings({ 'api.example.com': '203.0.113.11' }); // new session; closes the old one
```

DNS rules use port 443; for other ports adjust `dnsRules`.
