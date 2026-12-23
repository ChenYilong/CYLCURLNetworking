# cyl-curl-networking-engine-curl (HarmonyOS)

[EN] The libcurl engine (`CylCurlEngine`) for the `cyl-curl-networking` client on HarmonyOS NEXT: curl with OpenSSL and nghttp2 behind a Node-API module (`src/main/cpp/cyl_curl_napi.cpp`). **Status: compiled and packaged with DevEco Studio 6.0.1 (2026-12-22, `cyl_curl.har`); the engine tests passed 16/16 on an x86_64 emulator (2026-12-23); arm64-v8a and real devices have not run.** The prebuilt `libcylcurl.so` (`Binaries/harmonyos/libcurl`) is not committed yet: build it with `scripts/build-libcurl-harmonyos.sh` ([Network-Engines-HarmonyOS.md](../../../docs/Network-Engines-HarmonyOS.md)).

```ts
import { CylHttpClientBuilder, CylRequestBuilder } from 'cyl-curl-networking';
import { CylCurlEngine } from 'cyl-curl-networking-engine-curl';

const client = new CylHttpClientBuilder().engine(new CylCurlEngine()).build();
const response = await client.newCall(new CylRequestBuilder().url('https://example.com').build()).execute();
```

[CN] 鸿蒙 NEXT 上 `cyl-curl-networking` 客户端的 libcurl 引擎：curl + OpenSSL + nghttp2，经 Node-API 模块调用。**2026-12-23：x86_64 模拟器上引擎测试 16/16 通过；arm64-v8a 与真机未运行。** 预编译的 `libcylcurl.so`（`Binaries/harmonyos/libcurl`）尚未提交，用 `scripts/build-libcurl-harmonyos.sh` 构建。
