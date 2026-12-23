# HarmonyOS network engines / 鸿蒙网络引擎

> **Status / 状态：compiles, not yet run / 可编译，未运行。** [EN] Written without DevEco Studio (2026-12-18). On 2026-12-21
> DevEco compiled and packaged both HARs, and `build-libcurl-harmonyos.sh` built libcurl for arm64-v8a and x86_64 (two
> compile errors fixed). No engine has sent a request on an emulator or a device; the binary is not committed.
> [CN] 代码在没有 DevEco Studio 的机器上编写（2026-12-18）。2026-12-21 用 DevEco 编译打包了两个 HAR，并编译出 arm64-v8a 与
> x86_64 的 libcurl（修复两处编译错误）；两个引擎尚未在模拟器或真机发送过请求，二进制未提交。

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
| HTTPDNS | `CylRcpEngineOptions.hostMappings`: ports 443, 80 and the URL's port (a redirect to another explicit port uses system DNS) | `CylCurlEngineOptions.hostMappings`: every port and every redirect (`CURLOPT_CONNECT_TO`, as on Android) | |
| Trusted CAs / 信任的 CA | system, or `caCertificatesPem` | `caCertificatesPem`, else the system CA file `/etc/ssl/certs/cacert.pem` (path unverified); user-installed CAs are never trusted, as on Android | |
| Sessions / 会话 | one `rcp.Session` per engine (an app can hold about 16): share the engine, `close()` it when done | one easy handle per request | |
| Prebuilt binary / 预编译库 | none | `Binaries/harmonyos/libcurl`: **not committed yet**, build it with `scripts/build-libcurl-harmonyos.sh` | |

[EN] The NetworkKit `http` engine (`@kit.NetworkKit`) is left out on purpose: it is a second system stack with nothing RCP
lacks, and it cannot map a host to an IP per request. A later change can add it.
[CN] 有意不做 NetworkKit（`@kit.NetworkKit`）的 http 引擎：它是第二套系统网络栈，没有 RCP 缺少的能力，也不能按请求把域名映射到 IP；以后可单独增加。

[EN] HTTPDNS: the libcurl engine maps a host on every port and after every redirect, the same rule as the Android libcurl
engine (PR #24). RCP rules carry a port, so `CylRcpEngine` adds rules for 443, 80 and the URL's port: an http to https
redirect stays mapped, a redirect to another explicit port resolves through system DNS (test case 16 checks both).
All timeouts are in milliseconds (ArkTS has no `TimeUnit`).
[CN] HTTPDNS：libcurl 引擎对所有端口与重定向生效（与 Android 相同）；RCP 规则带端口，因此为 443、80 与 URL 端口生成规则，跳到其他端口时走系统 DNS（用例 16 验证）。所有超时单位为毫秒。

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
- [EN] `response.message` and `response.protocol` are empty on RCP unless the RCP d.ts exposes them; libcurl gives `http/1.1`
  or `h2` (the HarmonyOS libcurl is built without HTTP/3).
  [CN] RCP 的 `message` 与 `protocol` 暂为空字符串。
- [EN] Cancel on libcurl takes effect within about a second (curl's progress callback).
  [CN] libcurl 取消在约 1 秒内生效。
- [EN] Limit: each libcurl request runs on the runtime's shared async-work thread pool for its whole duration, so many slow
  requests at once can delay other modules' async work. A later version can run one `curl_multi` loop on its own thread.
  [CN] 限制：每个 libcurl 请求在运行时共享的异步线程池上执行，大量慢请求会拖慢其他模块的异步任务；以后可改为独立线程上的 `curl_multi`。
- [EN] RCP sends its own default `User-Agent`; `CylCronet` sets `options.userAgent`. Set a `User-Agent` header on the
  request if the server needs one value for both.
  [CN] RCP 引擎使用 RCP 默认 `User-Agent`；需要统一时在请求上设置该请求头。
- [EN] Unverified assumption: RCP decodes gzip bodies itself (`CylRcpEngine` then removes `Content-Encoding`). Case 7
  checks it; if it fails, turn on decoding in the RCP configuration rather than keeping an encoded body.
  [CN] 未验证的假设：RCP 会自行解压 gzip；用例 7 检查。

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
  503, cancel, untrusted CA (curl 60), refused port (curl 7), and a redirect to a second server on another port that
  stays on the mapping (`CURLOPT_CONNECT_TO`), and a 307 of a PUT that keeps its method: 12/12 (2026-12-21, macOS, Node 22, host libcurl 8.7.1). / 在 Node.js 上真实加载并执行，12/12（含 307 跳转保留 PUT 方法）。
- [x] `.json5` files valid; `bash -n` and shellcheck for the new scripts. / JSON5 与 shell 检查通过。

To be done by the owner on a Mac, nothing below has run / 需在 Mac 上手动完成，以下均未运行：

- [ ] `OHOS_NDK_HOME=$DEVECO/sdk/default/openharmony/native scripts/build-libcurl-harmonyos.sh /tmp/cylcurl-ohos` prints
  `written: Binaries/harmonyos/libcurl` and the `SONAME` check passes; commit the binary if the tests pass.
- [ ] `scripts/verify-harmonyos/run.sh` exits 0: the ArkTS compile has 0 errors. Names to confirm: every `rcp.*` member in
  `CylRcpEngine.ets` (`Request`, `Configuration.transfer.autoRedirect` / `timeout.connectMs`, `dns.dnsRules`,
  `security.remoteValidation.content`, `Session.cancel`, `Response.effectiveUrl`), `util.TextEncoder.encodeInto`,
  `util.TextDecoder.create` / `decodeToString`, the `delete` method name, `import curl from 'libcylcurlnapi.so'`.
- [ ] `scripts/verify-harmonyos/run.sh "$(hdc list targets | head -1)"` (emulator booted, `@ohos/hypium` reachable by ohpm):
  both modules print `Tests run: N, Failure: 0, Error: 0` and `OHOS_REPORT_CODE: 0`; the server logs (ports 18443 and
  18444) have `A sni=api.cyl.test` and no `LEAK`; `hdc fport ls` after cleanup lists no 18443 or 18444 mapping. Report: whether per-request `configuration.dns` works (else session-level rules for ports 443, 80 and every
  explicit port are the fallback), whether the loopback mapping works through `rport` (`CYL_SERVER_IP=<LAN IP>` otherwise),
  whether the `.so` is packaged from the `IMPORTED` CMake target alone, which system CA path libcurl needs, whether the
  ohosTest import rewrite (a module's own package name to `../../../../Index`) was needed.
- [ ] A real device. / 真机。
