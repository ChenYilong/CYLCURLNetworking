# HarmonyOS usage / HarmonyOS 使用说明

安装方式见 [cross-platform-feasibility.md](cross-platform-feasibility.md) 的“使用方式”；接口对照见 [Cross-Platform-API.md](Cross-Platform-API.md)。
Installation: the "使用方式" section there. API map: [Cross-Platform-API.md](Cross-Platform-API.md).

包 / package: `packages/harmonyos/cyl_cronet`

**底层是系统 RCP，不是 Cronet。2026-12-15 在鸿蒙模拟器上用发布的 0.3.0 `.har` 验证过请求和域名映射；真机未验证。 / Built on RCP, not
Cronet. Requests and host mapping ran on a HarmonyOS emulator with the released 0.3.0 `.har`; no real device.**

```ts
import { CylCronet } from 'cyl-curl-networking';

CylCronet.start({ hostMappings: { 'api.example.com': '203.0.113.10' } });
const r = await CylCronet.request('https://api.example.com/ping');
```

- `start`、`setHostMappings` 是同步的。 / Both are synchronous.
- 映射的主机名不能为空或含 `:`，地址不能带端口、方括号或 `%`，否则抛错（IPv6 写 `2001:db8::1`）。 / A host name may not be empty or contain `:`; an address may not carry a port, brackets or `%`; otherwise it throws (IPv6 as `2001:db8::1`).
- `CylCronet` 的映射规则固定端口 443（`dnsRules(map, port = 443)` 可指定端口）；OkHttp 风格的 `CylHttpClient`：libcurl 引擎的 `hostMappings` 对所有端口与重定向生效，RCP 引擎为 443、80 与 URL 端口生成规则，见 [Network-Engines-HarmonyOS.md](Network-Engines-HarmonyOS.md)（2026-12-23 在 x86_64 模拟器上测试通过）。 / `CylCronet` mapping rules are fixed to port 443 (`dnsRules(map, port = 443)` takes a port); with the OkHttp-style `CylHttpClient`, the libcurl engine maps every port and redirect and the RCP engine maps ports 443, 80 and the URL's port, see [Network-Engines-HarmonyOS.md](Network-Engines-HarmonyOS.md) (tests passed on an x86_64 emulator, 2026-12-23).
- `setHostMappings` 立即关闭旧会话，进行中的请求可能被取消。 / The old session closes at once and may cancel requests.
- `enableQuic`、`enableHttp2`、`enableBrotli` 不生效。 / Those three options have no effect.
- 错误是普通 `Error`，没有 `network` 错误码。 / Errors are plain `Error` without a code.
