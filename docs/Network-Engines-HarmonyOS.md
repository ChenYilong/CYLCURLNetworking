# HarmonyOS network engines / 鸿蒙网络引擎

> **Status / 状态：unverified / 未验证。** [EN] Every file was written without DevEco Studio (2026-12-18): nothing here has
> been compiled by the ArkTS compiler, run on an emulator or a device. Static checks that ran on Linux are listed under
> "Verification". [CN] 全部代码在没有 DevEco Studio 的机器上静态编写（2026-12-18），未经 ArkTS 编译、未在模拟器或真机运行；
> Linux 上已运行的静态检查见“验证”一节。

[EN] `CylHttpClient` is an OkHttp-style client (`CylHttpClientBuilder`, `newCall`, `execute`, `enqueue`, `cancel`) whose
network engine can be switched: RCP (default) or libcurl. It matches the Android `CYLHttpClient`
([Network-Engines-Android.md](Network-Engines-Android.md)) and the iOS `CYLNetworkEngine` ([Network-Engines.md](Network-Engines.md)).
Like Android, the optional engine is a separate package: the core HAR `cyl-curl-networking` holds the API and the RCP engine,
the HAR `cyl-curl-networking-engine-curl` holds the libcurl engine.
[CN] `CylHttpClient` 是 OkHttp 风格的客户端，底层网络引擎可切换：RCP（默认）或 libcurl；与 Android 的 `CYLHttpClient`、iOS 的
`CYLNetworkEngine` 对应。可选引擎是单独的包：核心 HAR `cyl-curl-networking` 含 API 与 RCP 引擎，HAR `cyl-curl-networking-engine-curl` 含 libcurl 引擎。

| | RCP (default / 默认) | libcurl | Cronet |
|:---|:---|:---|:---|
| HAR / package | `cyl_cronet` / `cyl-curl-networking` | `cyl_curl` / `cyl-curl-networking-engine-curl` | not available / 不可用 |
| Engine class / 引擎类 | `CylRcpEngine` | `CylCurlEngine` | none: there is no Cronet build for HarmonyOS ([cross-platform-feasibility.md](cross-platform-feasibility.md)) |
| Stack / 网络栈 | system Remote Communication Kit (`@kit.RemoteCommunicationKit`) | curl 8.17.0, OpenSSL 3.5.9, nghttp2 through a Node-API module | |
| Protocols / 协议 | decided by RCP | HTTP/1.1, HTTP/2 | |
| HTTPDNS | `CylRcpEngineOptions.hostMappings`, any port | `CylCurlEngineOptions.hostMappings`, any port (`CURLOPT_RESOLVE`) | |
| Trusted CAs / 信任的 CA | system, or `caCertificatesPem` | `caCertificatesPem`, else the system CA file `/etc/ssl/certs/cacert.pem` (path unverified) | |
| Sessions / 会话 | one `rcp.Session` per engine (an app can hold about 16): share the engine, `close()` it when done | one easy handle per request | |
| Prebuilt binary / 预编译库 | none | `Binaries/harmonyos/libcurl`: **not committed yet**, build it with `scripts/build-libcurl-harmonyos.sh` | |

[EN] The NetworkKit `http` engine (`@kit.NetworkKit`) is left out on purpose: it is a second system stack with nothing RCP
lacks, and it cannot map a host to an IP per request. A later change can add it.
[CN] 有意不做 NetworkKit（`@kit.NetworkKit`）的 http 引擎：它是第二套系统网络栈，没有 RCP 缺少的能力，也不能按请求把域名映射到 IP；以后可单独增加。

[EN] Beyond Android: `hostMappings` works on any port (the rules are built per request from the URL's port); the Android
libcurl engine has no HTTPDNS yet. All timeouts are in milliseconds (ArkTS has no `TimeUnit`).
[CN] 比 Android 多的能力：`hostMappings` 支持任意端口（按请求从 URL 端口生成规则）；Android 的 libcurl 引擎暂无 HTTPDNS。所有超时单位为毫秒。

## Usage / 用法

```ts
import { CylHttpClient, CylHttpClientBuilder, CylRequestBody, CylRequestBuilder, CylRcpEngine } from 'cyl-curl-networking';
import { CylCurlEngine } from 'cyl-curl-networking-engine-curl';   // optional HAR

const client = new CylHttpClient();                                  // RCP
const curl = client.newBuilder().engine(new CylCurlEngine()).build(); // switch to libcurl, other settings kept
const mapped = new CylHttpClientBuilder()
  .engine(new CylRcpEngine({ hostMappings: { 'api.example.com': '203.0.113.10' } }))   // HTTPDNS result
  .connectTimeout(5000).callTimeout(20000).build();

const request = new CylRequestBuilder()
  .url('https://api.example.com/api')
  .header('Accept', 'application/json')
  .post(CylRequestBody.create('{"a":1}', 'application/json'))
  .build();

const response = await mapped.newCall(request).execute();   // rejects with CylIOException
console.info(`${response.engine} ${response.code} ${response.body.string()}`);
```

[EN] ArkTS has no nested classes, so the builders are top-level classes: `CylHttpClientBuilder`, `CylRequestBuilder`,
`CylHeadersBuilder`. `CylRequestBody.create(content, contentType?)` takes a string (UTF-8) or an `ArrayBuffer`.
`CylRequestBuilder.delete(body?)` is the OkHttp-style name; if the ArkTS compiler rejects it, rename it to `deleteMethod`.
[CN] ArkTS 不支持嵌套类，所以 Builder 是顶层类。`delete` 若被编译器拒绝，改名为 `deleteMethod`。

## Behaviour / 行为

- [EN] The body is read in full before `execute` resolves or `onResponse` runs; there is no streaming.
  [CN] 响应体读完才返回，不支持流式。
- [EN] gzip or deflate bodies arrive decoded and `Content-Encoding` / `Content-Length` are removed (as OkHttp does).
  [CN] gzip / deflate 已解压，并去掉 `Content-Encoding`、`Content-Length`。
- [EN] Errors are `CylIOException` (`code` is the engine's code, 0 if none): `Canceled` after `cancel()`, `timeout` after
  `callTimeout`, `rcp error <code>: <message>`, `curl error <code>: <message>` (60: untrusted certificate). A second `execute`
  rejects with `Error('Already Executed')`. HTTP error statuses resolve, they do not reject.
  [CN] 错误为 `CylIOException`；HTTP 404、503 等正常 resolve，不 reject。
- [EN] `response.message` and `response.protocol` are empty on RCP unless the RCP d.ts exposes them; libcurl gives `http/1.1`,
  `h2` or `h3`.
  [CN] RCP 的 `message` 与 `protocol` 暂为空字符串。
- [EN] Cancel on libcurl takes effect within about a second (curl's progress callback).
  [CN] libcurl 取消在约 1 秒内生效。

## libcurl binary / libcurl 二进制

[EN] `scripts/build-libcurl-harmonyos.sh` builds `Binaries/harmonyos/libcurl/<abi>/libcylcurl.so` (`arm64-v8a`, `x86_64`)
and the headers from the same curl, nghttp2 and OpenSSL as Android and iOS, with the OpenHarmony NDK (zlib from its sysroot).
The Node-API bridge `packages/harmonyos/cyl_curl/src/main/cpp/cyl_curl_napi.cpp` is compiled by DevEco's CMake step. The
binary and the release asset for the curl HAR come after the owner has built and tested it on a Mac.
[CN] 二进制由 OpenHarmony NDK 构建，Node-API 桥由 DevEco 的 CMake 步骤编译；二进制与 curl HAR 的发布资产在验证通过后再提交。

## Verification / 验证

Static checks that ran on Linux (`scripts/verify-harmonyos/host-check.sh`; proves internal consistency only, the shims for the
RCP, ArkTS and hypium types are written from memory) / 已在 Linux 运行的静态检查：

- [x] ArkTS sources type-checked as TypeScript against the shims (`tsc`, strict). / 以 TypeScript 严格模式对照 shim 类型检查通过。
- [x] ArkTS rule grep (no `any`, `unknown`, `var`, `for..in`, `@ts-`, object spread, destructuring, `function` expressions,
  `globalThis`). / ArkTS 规则 grep 通过。
- [x] `cyl_curl_napi.cpp` built with `-Wall -Wextra -Werror` against Node-API and the host libcurl, and run through
  `create` / `perform` / `cancel` against `scripts/verify-ios/server.py`: GET, POST digest, redirects on and off, gzip, 404 and
  503, cancel, untrusted CA (curl 60), refused port (curl 7). / 在 Node.js 上真实加载并执行。
- [x] `.json5` files valid; `bash -n` and shellcheck for the new scripts. / JSON5 与 shell 检查通过。

To be done by the owner on a Mac, nothing below has run / 需在 Mac 上手动完成，以下均未运行：

- [ ] `OHOS_NDK_HOME=$DEVECO/sdk/default/openharmony/native scripts/build-libcurl-harmonyos.sh /tmp/cylcurl-ohos` prints
  `written: Binaries/harmonyos/libcurl` and the `SONAME` check passes; commit the binary if the tests pass.
- [ ] `scripts/verify-harmonyos/run.sh` exits 0: the ArkTS compile has 0 errors. Names to confirm: every `rcp.*` member in
  `CylRcpEngine.ets` (`Request`, `Configuration.transfer.autoRedirect` / `timeout.connectMs`, `dns.dnsRules`,
  `security.remoteValidation.content`, `Session.cancel`, `Response.effectiveUrl`), `util.TextEncoder.encodeInto`,
  `util.TextDecoder.create` / `decodeToString`, the `delete` method name, `import curl from 'libcylcurlnapi.so'`.
- [ ] `scripts/verify-harmonyos/run.sh "$(hdc list targets | head -1)"` (emulator booted, `@ohos/hypium` reachable by ohpm):
  both modules print `Tests run: N, Failure: 0, Error: 0` and `OHOS_REPORT_CODE: 0`; `server.log` has `A sni=api.cyl.test`
  and no `LEAK`. Report: whether per-request `configuration.dns` works (else session-level rules for ports 443, 80 and every
  explicit port are the fallback), whether the loopback mapping works through `rport` (`CYL_SERVER_IP=<LAN IP>` otherwise),
  whether the `.so` is packaged from the `IMPORTED` CMake target alone, which system CA path libcurl needs.
- [ ] A real device. / 真机。
