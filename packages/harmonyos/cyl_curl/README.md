# cyl-curl-networking-engine-curl (HarmonyOS)

[EN] The libcurl engine (`CylCurlEngine`) for the `cyl-curl-networking` client on HarmonyOS NEXT: curl with OpenSSL and nghttp2 behind a Node-API module (`src/main/cpp/cyl_curl_napi.cpp`). **Status: compiled and packaged with DevEco Studio 6.0.1 (2026-12-22, `cyl_curl.har`); never run on a HarmonyOS device or emulator.** The prebuilt `libcylcurl.so` (`Binaries/harmonyos/libcurl`) is not committed yet: build it with `scripts/build-libcurl-harmonyos.sh` ([Network-Engines-HarmonyOS.md](../../../docs/Network-Engines-HarmonyOS.md)).

```ts
import { CylHttpClientBuilder, CylRequestBuilder } from 'cyl-curl-networking';
import { CylCurlEngine } from 'cyl-curl-networking-engine-curl';

const client = new CylHttpClientBuilder().engine(new CylCurlEngine()).build();
const response = await client.newCall(new CylRequestBuilder().url('https://example.com').build()).execute();
```

[CN] 鸿蒙 NEXT 上 `cyl-curl-networking` 客户端的 libcurl 引擎：curl + OpenSSL + nghttp2，经 Node-API 模块调用。**未验证：没有 DevEco Studio 时静态编写（2026-12-18），未编译，未在鸿蒙设备上运行。** 预编译的 `libcylcurl.so`（`Binaries/harmonyos/libcurl`）尚未提交，用 `scripts/build-libcurl-harmonyos.sh` 构建。
