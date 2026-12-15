# HarmonyOS usage / HarmonyOS 使用说明

安装方式见 [cross-platform-feasibility.md](cross-platform-feasibility.md) 的“使用方式”；接口对照见 [Cross-Platform-API.md](Cross-Platform-API.md)。
Installation: the "使用方式" section there. API map: [Cross-Platform-API.md](Cross-Platform-API.md).

包 / package: `packages/harmonyos/cyl_cronet`

**编译通过，未运行。底层是系统 RCP，不是 Cronet。 / Compiles (DevEco 6.0.1), never run; built on RCP, not Cronet.**

```ts
import { CylCronet } from '@chenyilong/cyl_cronet';

CylCronet.start({ hostMappings: { 'api.example.com': '203.0.113.10' } });
const r = await CylCronet.request('https://api.example.com/ping');
```

- `start`、`setHostMappings` 是同步的。 / Both are synchronous.
- 映射规则固定端口 443。 / Mapping rules are fixed to port 443.
- `setHostMappings` 立即关闭旧会话，进行中的请求可能被取消。 / The old session closes at once and may cancel requests.
- `enableQuic`、`enableHttp2`、`enableBrotli` 不生效。 / Those three options have no effect.
- 错误是普通 `Error`，没有 `network` 错误码。 / Errors are plain `Error` without a code.
