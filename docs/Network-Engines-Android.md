# Android network engines / Android 网络引擎

[EN] `CYLHttpClient` is an OkHttp-style client (`Builder`, `newCall`, `execute`, `enqueue`, `cancel`) whose network
engine can be switched: OkHttp (default), libcurl or Cronet. It follows the iOS `CYLNetworkEngine`
([Network-Engines.md](Network-Engines.md)), where a SwiftPM trait picks libcurl or Cronet. On Android, each optional
engine is a separate artifact (like a trait: the app only ships the engines it adds), and the engine is chosen at run
time with `Builder.engine(...)`.
[CN] `CYLHttpClient` 是 OkHttp 风格的客户端（`Builder`、`newCall`、`execute`、`enqueue`、`cancel`），底层网络引擎可切换：
OkHttp（默认）、libcurl、Cronet。思路与 iOS 的 `CYLNetworkEngine` 相同（iOS 用 SwiftPM trait 选择）。Android 上每个可选引擎是单独的
artifact（相当于 trait：只打包加入的引擎），运行时用 `Builder.engine(...)` 切换。

| | OkHttp (default / 默认) | libcurl | Cronet |
|:---|:---|:---|:---|
| Gradle module / artifact | `:cylnetworking` / `cyl-curl-networking` | `:cylnetworking-curl` / `cyl-curl-networking-engine-curl` | `:cylnetworking-cronet` / `cyl-curl-networking-engine-cronet` |
| Engine class / 引擎类 | `CYLOkHttpEngine` | `CYLCurlEngine` | `CYLCronetEngine` |
| Stack / 网络栈 | OkHttp 5.3.2 | curl 8.24.0, OpenSSL 3.5.10, nghttp2 1.71.0, nghttp3, ngtcp2 | Cronet 155 (`CYLCronet`) |
| Protocols / 协议 | HTTP/1.1, HTTP/2 | HTTP/1.1, HTTP/2 | HTTP/1.1, HTTP/2, QUIC |
| Before the first request / 首次请求前 | nothing | nothing | `CYLCronet.start(context, options)` |
| HTTPDNS | your `OkHttpClient`'s `Dns` | `CYLCurlEngine(hostMappings = …)` (`CURLOPT_CONNECT_TO`) | `CYLCronetOptions.hostMappings` |
| Trusted CAs / 信任的 CA | the app's (network security config) | Android system CAs from `AndroidCAStore`, or the PEM you pass | the app's |
| Connect timeout / 连接超时 | yes | yes | no (use `callTimeout`) |
| Read timeout / 读超时 | your `OkHttpClient`'s | `CYLCurlEngine(readTimeoutMillis = …)`, default 60 s, 0 off | no (use `callTimeout`) |
| ABIs | all | `arm64-v8a`, `armeabi-v7a`, `x86_64`, `x86` | all of Cronet's |

HarmonyOS has the same API shape: [Network-Engines-HarmonyOS.md](Network-Engines-HarmonyOS.md). / 鸿蒙的同形 API 见该文档。

minSdk: 24 for all three. / 三者 minSdk 均为 24。

## Usage / 用法

```kotlin
// settings.gradle.kts: maven("https://raw.githubusercontent.com/ChenYilong/CYLCURLNetworking/master/Binaries/android/maven")
implementation("io.github.chenyilong:cyl-curl-networking:1.101.2")                 // OkHttp, the default
implementation("io.github.chenyilong:cyl-curl-networking-engine-curl:1.101.2")     // optional: libcurl
implementation("io.github.chenyilong:cyl-curl-networking-engine-cronet:1.101.2")   // optional: Cronet
```

> [EN] The artifacts are in `Binaries/android/maven` of release 1.101.2 (the same repository as `cyl-curl-networking-cronet`). To build
> from newer source, include the modules from `android/` as Gradle projects.
> [CN] 这些制品在 1.101.2 发布版的 `Binaries/android/maven` 里（与 `cyl-curl-networking-cronet` 同一个仓库）；要用更新的源码，请把 `android/` 下的模块作为 Gradle 子工程引入。

```kotlin
import com.chenyilong.cylnetworking.CYLRequestBody.Companion.toRequestBody

val client = CYLHttpClient()                                                   // OkHttp
val curl = client.newBuilder().engine(CYLCurlEngine()).build()                 // switch to libcurl, other settings kept
val mapped = CYLCurlEngine(hostMappings = mapOf("api.example.com" to "203.0.113.7"))   // libcurl with HTTPDNS
CYLCronet.start(context)                                                       // once, before the Cronet engine
val cronet = client.newBuilder().engine(CYLCronetEngine()).build()             // switch to Cronet

val request = CYLRequest.Builder()
    .url("https://example.com/api")
    .header("Accept", "application/json")
    .post("{\"a\":1}".toRequestBody("application/json"))
    .build()

val response = curl.newCall(request).execute()      // blocking: not on the main thread / 阻塞，勿在主线程
println("${response.engine} ${response.protocol} ${response.code} ${response.body.string()}")

cronet.newCall(request).enqueue(object : CYLCallback {
    override fun onFailure(call: CYLCall, e: IOException) {}
    override fun onResponse(call: CYLCall, response: CYLResponse) {}   // on the client's executor / 在 executor 线程
})
```

`CYLHttpClient.Builder`: `engine`, `connectTimeout` (default 10 s), `callTimeout` (default none; every engine),
`followRedirects` (default true; when false a 3xx comes back as it is), `executorService` (runs `enqueue` and its callbacks).

## Behaviour / 行为

- [EN] The body is read in full before `execute` returns or `onResponse` runs; there is no streaming.
  [CN] 响应体在返回前已全部读入内存，不支持流式读取。
- [EN] Bodies in gzip or deflate are decoded by every engine, and `Content-Encoding` / `Content-Length` are then removed
  (as OkHttp does).
  [CN] 三个引擎都会解压 gzip / deflate，并去掉 `Content-Encoding`、`Content-Length`（与 OkHttp 一致）。
- [EN] Errors are `IOException`: `"Canceled"` after `cancel()`, `InterruptedIOException("timeout")` after `callTimeout`,
  `"curl error <code>: <message>"` from libcurl (for example 60 for an untrusted certificate), `CronetException` from Cronet.
  [CN] 错误均为 `IOException`：取消为 `"Canceled"`，超时为 `InterruptedIOException("timeout")`，libcurl 为 `curl error <code>`。
- [EN] `response.protocol` is `http/1.1`, `h2` or `h3` (Cronet may give its own name, or an empty string).
  [CN] `response.protocol` 为协商出的协议。
- [EN] libcurl: a body without `Content-Type` is sent without one (curl would add a form type); `Expect: 100-continue` is
  off. Cronet: a body without `Content-Type` is sent as `application/octet-stream` (Cronet requires one).
  [CN] libcurl 不会自动添加表单类型；Cronet 必须有 `Content-Type`，缺省为 `application/octet-stream`。
- [EN] libcurl does not use the app's network security config or user-added CAs: it trusts the system CAs (read once per
  engine) or the PEM given to `CYLCurlEngine(caCertificatesPem)`. Cancel and `callTimeout` take effect within about a second at any stage, DNS, connect and TLS handshake
  included: each transfer is driven by its own `curl_multi` loop, which `cancel` wakes.
  [CN] libcurl 不读取 network security config 与用户安装的 CA，只信任系统 CA 或传入的 PEM；取消与 `callTimeout` 在任何阶段（含 DNS、TCP 连接与 TLS 握手）约 1 秒内生效：每个请求由自己的 `curl_multi` 循环驱动，`cancel` 会唤醒它。
- [EN] libcurl `hostMappings` (HTTPDNS): a mapped host connects to the given IPv4 or IPv6 address on every port and after
  redirects; the host name is still the `Host` header, the SNI and the certificate name. Other hosts use system DNS.
  [CN] libcurl 的 `hostMappings`：映射的域名在所有端口和重定向后都连接到给定 IP；Host、SNI、证书校验仍用原域名，其余域名走系统 DNS。
- [EN] `enqueue`: an `IOException` goes to `onFailure`; a `RuntimeException` or a `LinkageError` (for example
  `UnsatisfiedLinkError` on an ABI the curl AAR does not ship) goes to `onFailure` as the cause of an
  `IOException("engine failed: …")` (OkHttp would end the thread without a callback). Other `Error`s are not caught.
  [CN] `enqueue`：引擎抛出的 `RuntimeException` 或 `LinkageError`（如缺少当前 ABI 的 .so）包装为 `IOException` 交给 `onFailure`；其他 `Error` 不捕获。
- [EN] libcurl keeps connections in a pool of at most 8 idle handles: a request takes one (or makes one), so one thread owns a handle and its connections at a time. A handle idle for more than 118 s is closed by the next request. libcurl never reuses a connection whose CA, certificate checks or host mapping differ. Each handle keeps at most 5 open connections. A failed or cancelled request (also a failed DNS lookup) leaves its handle in the pool with its connections and DNS cache cleared, so the next request connects anew; a handle whose DNS lookup had not finished, also after a redirect, is closed. Up to 64 resolver threads per handle. [CN] libcurl 在最多 8 个空闲 handle 的池中保留连接：请求取出一个（没有则新建），同一时刻只有一个线程拥有它；空闲超过 118 秒的 handle 由下一个请求关闭；CA、证书校验或域名映射不同的连接不会被复用。每个 handle 最多保留 5 条连接。请求失败或取消（含 DNS 查询失败）后 handle 仍留在池中，但清空其连接与 DNS 缓存，下一个请求重新建连；DNS 查询尚未完成（重定向后同样）的 handle 会被关闭。每个 handle 最多 64 个解析线程。
- [EN] `http3 = true` races QUIC against TCP. Where the host has an IPv6 address that the network cannot reach, the request can end up on HTTP/2: on an x86_64 emulator libcurl 8.24.0 did so for a dual-stack host and used HTTP/3 once the host was mapped to its IPv4 address (8.17.0 used HTTP/3 without the mapping). [CN] `http3 = true` 时 QUIC 与 TCP 竞速：若主机的 IPv6 地址在当前网络不可达，请求可能落到 HTTP/2；在 x86_64 模拟器上 libcurl 8.24.0 对双栈主机即如此，映射到 IPv4 地址后使用 HTTP/3（8.17.0 无需映射）。
- [EN] libcurl: a login in the request URL is sent, and is kept over redirects to the same origin (not to another one).
  An `Authorization` header of the request wins, and so does a login that a `Location` names itself.
  [CN] libcurl：请求 URL 里的账号密码会发送，并在同源重定向后保留（跨源不带）。请求自带的 `Authorization` 头优先，`Location`
  里自带的账号密码也优先。
- [EN] libcurl: an upload whose reused connection is reset while the body is being sent is sent once more on a new one, when
  no byte of an answer came, no redirect was followed and more than 64 KiB of the body had still to be sent. libcurl itself sends a request
  again, a POST too, when a reused connection closes before any byte of an answer, also after the whole body arrived.
  [CN] libcurl：复用连接在发送请求体时被重置的上传，会在新连接上再发一次；条件是没有收到任何响应字节、没有跟随过重定向、请求体
  还有 64 KiB 以上没有发出。libcurl 本身在复用连接于收到任何响应字节前关闭时会重发请求（POST 也会），即使请求体已完整到达。
- [EN] libcurl: a gzip answer that ends early and an HTTP/2 GOAWAY with an error code fail the request. The engine has no
  proxy setting and does not read the system proxy; libcurl itself still reads the process's `http_proxy`,
  `https_proxy` and `all_proxy` variables if something sets them, and a refused `CONNECT` is untested.
  [CN] libcurl：不完整的 gzip 响应、带错误码的 HTTP/2 GOAWAY 都会使请求失败。引擎没有代理设置，也不读取系统代理；但如果进程里设置了
  `http_proxy`、`https_proxy`、`all_proxy` 环境变量，libcurl 仍会读取；`CONNECT` 被拒绝的情况未测试。
- [EN] libcurl with a CA (the system CAs or your PEM, about 200 KB) copies it twice for each HTTPS request (into the request's
  handle, then into libcurl). Accepted: two such copies took 120 to 160 µs on an x86_64 API 34 emulator (2000 rounds,
  three runs, 2026-12-24), far less than a TLS handshake or a network round trip; one shared copy would need its own
  lifetime rules for pooled connections.
  [CN] 带 CA（系统 CA 或传入的 PEM，约 200 KB）时，libcurl 引擎每个 HTTPS 请求复制两次（先到请求的 handle，再由 libcurl 复制）。
  决定接受：2026-12-24 在 API 34 x86_64 模拟器上两次复制耗时 120～160 µs（2000 轮，跑三次），远小于一次 TLS 握手或网络往返；
  改为共享一份还需要为连接池另定生命周期。
- [EN] libcurl read timeout: once connected (also after a redirect), a transfer that sends and receives nothing for
  `readTimeoutMillis` (default 60000, 0 off) fails with `curl error 28`. Before that the connect timeout applies.
  [CN] libcurl 读超时：连接就绪后（重定向后同样），这么久内没有发送或接收任何数据即以 `curl error 28` 失败；默认 60000 毫秒，0 为不限。建立连接阶段由连接超时约束。
- [EN] A non-ASCII host is encoded as OkHttp does (UTS #46 nontransitional: `ß` stays, so `faß.de` is `xn--fa-hia.de`), in URLs and in `hostMappings`.
  [CN] 非 ASCII 域名按 OkHttp 的规则（UTS #46 nontransitional，保留 `ß`）转为 punycode，URL 与 `hostMappings` 相同。
- [EN] Refused with `IllegalArgumentException`: a backslash in a URL's authority (OkHttp ends the host there, curl does
  not), an empty host (`http:///name`), a space or control character in the authority, and a host that the mapping (non-ASCII) or percent-decoding turns into something
  with a URL delimiter, such as `U+FF0F` or `%2F` into `/`.
  [CN] 以下情况抛出 `IllegalArgumentException`：URL 权限部分含反斜杠（OkHttp 在此结束主机名，curl 不会）；主机名为空（`http:///name`）；权限部分含空格或控制字符；主机名经映射（非 ASCII）或百分号解码后含 URL 分隔符，例如 `U+FF0F` 或 `%2F` 变为 `/`。
- [EN] A response body or header block of 2 GiB or more fails the request.
  [CN] 响应体或响应头达到 2 GiB 时请求失败。

## libcurl binary / libcurl 二进制

[EN] `Binaries/android/libcurl/<ABI>/libcylcurl.so` and its headers are built from source by
`scripts/build-libcurl-android.sh` (NDK r27, API 24, 16 KB pages, OpenSSL and nghttp2 linked in and hidden, only the `http` and `https`
protocols, no local paths). The JNI bridge `android/cylnetworking-curl/src/main/cpp/cyl_curl_jni.c` is compiled by Gradle (CMake),
so building `:cylnetworking-curl` needs NDK 27.2.12479018. Licenses: `third-party-licenses/` (curl, its ISC-licensed `inet_pton` / `inet_ntop`, nghttp2, nghttp3, the `sfparse` both of them build, ngtcp2, OpenSSL), also packaged in the libcurl AAR under `META-INF/licenses/cylcurl/`. nghttp3 and ngtcp2 (both MIT) are linked in for HTTP/3.
Versions: curl 8.24.0, OpenSSL 3.5.10, nghttp2 1.71.0, nghttp3 1.20.0, ngtcp2 1.27.0. OpenSSL 3.5.10 leaves CVE-2026-120664 and CVE-2026-95690 open: they are fixed in 3.5.11, which had no tag on 2026-12-24.
[CN] `libcylcurl.so` 由 `scripts/build-libcurl-android.sh` 从源码编译（不含本地路径）；JNI 桥由 Gradle（CMake）编译，需要 NDK 27.2.12479018。协议只有 `http` 与 `https`。OpenSSL 3.5.10 尚未修复 CVE-2026-120664 与 CVE-2026-95690：修复在 3.5.11，2026-12-24 时还没有该标签。

### Building libcurl on Windows / 在 Windows 上构建 libcurl

[EN] `scripts/build-libcurl-android.sh` runs in Git Bash with the NDK's `windows-x86_64` toolchain once these exist on the
build machine (none is committed). The macOS and Linux paths are unchanged.
[CN] 脚本可在 Git Bash 中使用 NDK 的 `windows-x86_64` 工具链，需先备好下列工具（不提交）。Mac 与 Linux 路径不变。

- `cmake` and `ninja` from the Android SDK's `cmake/3.22.1/bin` on `PATH`, and `CMAKE_GENERATOR=Ninja`.
- A folder first on `PATH` with a `make` script: `#!/bin/sh` and
  `exec "<NDK>/prebuilt/windows-x86_64/bin/make.exe" SHELL=sh "$@"`. / `PATH` 最前面放一个 `make` 脚本。
- A native Python as `python3`. / `python3` 需为本机 Python。
- The three perl stand-ins of [Network-Engines-HarmonyOS.md](Network-Engines-HarmonyOS.md#building-on-windows--在-windows-上构建),
  with `PERL5LIB` and `MSYS2_ENV_CONV_EXCL=PERL5LIB`. / 同鸿蒙文档中的三个 perl 替身模块。
- A short work dir without spaces, for example `/c/t/oa`. / 工作目录要短且不含空格。

## Verification / 验证

- [x] [EN] The libcurl engine passes the CA also on an http to https redirect; `configure` frees an earlier CA copy; the host test `httpRedirectToHttpsUsesTheGivenCa` covers the redirect.
  [CN] libcurl 引擎在 http 跳转 https 时也传入 CA；重复调用 `configure` 会释放旧的 CA 副本。
- [x] [EN] `:cylnetworking` unit tests on OkHttp against a local MockWebServer: 10 pass (GET, POST, redirects on and off,
  gzip, enqueue, cancel, call timeout, run once, engine switch, request checks).
  [CN] OkHttp 引擎 10 个本地单元测试通过。
- [x] [EN] `:cylnetworking-curl` unit tests with the JNI bridge built against this computer's libcurl 8.5.0
  (`scripts/verify-android/curl-host.sh`): 11 pass, 14 since 2026-12-18 (the same cases, HTTPS over HTTP/2 with a given CA, an untrusted
  certificate, connection refused, cancel within the call timeout), 15 since 2026-12-21 (a 307 keeps the method and body of a PUT).
  [CN] libcurl 引擎在本机 libcurl 上 11 个测试通过，2026-12-18 起 14 个，2026-12-21 起 15 个（新增：307 跳转保留 PUT 的方法与请求体）；验证 JNI 桥与 Kotlin 引擎，不是 Android 二进制。
- [x] [EN] All modules and the release AARs build; the curl AAR holds `libcylcurl.so` and `libcylcurljni.so` for its four ABIs (`arm64-v8a`, `armeabi-v7a`, `x86_64`, `x86`).
  [CN] 所有模块与 release AAR 编译通过。
- [x] [EN] `scripts/verify-android/run.sh` passed on an API 35 arm64 emulator (2026-12-17): the build used NDK 28.2 in a scratch copy (the pinned 27.2 was not installed). The Android `libcylcurl.so` and the
  Cronet engine each got a response from a local TLS server, and libcurl refused a certificate no system CA signed.
  [CN] API 35 arm64 模拟器上通过：Android 版 libcurl 与 Cronet 引擎均收到本地 TLS 服务器响应，libcurl 拒绝了非系统 CA 证书。
- [ ] [EN] Not run: a real device. (A successful request with the system CAs did run, on an API 34 emulator on 2026-12-24:
  the live HTTP/3 test passes no CA of its own.)
  [CN] 未验证：真机。（依赖系统 CA 的成功请求已于 2026-12-24 在 API 34 模拟器上跑过：联网的 HTTP/3 用例不传自定义 CA。）
- [x] [EN] libcurl `hostMappings` and the `enqueue` failure path (2026-12-18, Linux): `curl-host.sh` 14 pass (adds a
  mapped HTTPS host and the mapping checks); `:cylnetworking` 12 pass (2026-12-21, with the `LinkageError` case).
  [CN] libcurl HTTPDNS 与 `enqueue` 异常回调：本机 14 个、OkHttp 引擎 12 个（含 `LinkageError` 用例）测试通过。
- [x] [EN] `run.sh` passed on an API 35 arm64 emulator with NDK 27.2.12479018 (2026-12-21): the same cases for all three
  engines (GET, a 307 that keeps PUT, redirects on and off, gzip, 404, cancel, call timeout), libcurl HTTPDNS, and the
  system CAs read from `AndroidCAStore` (more than 100).
  [CN] 2026-12-21 在 API 35 arm64 模拟器（NDK 27.2.12479018）通过：三个引擎的共同用例（含 307 保留 PUT）、libcurl HTTPDNS、系统 CA 读取。
- [x] [EN] Connection reuse for libcurl: a pool of idle easy handles keeps their connections, and one thread owns a handle (and its connection cache) at a time, because libcurl does not support sharing a connection cache between threads that run together; no `close()` API, idle connections expire. / libcurl 连接复用：空闲 easy handle 池保留连接，同一时刻只有一个线程拥有某个 handle 及其连接缓存（libcurl 不支持多线程同时共享连接缓存）；无 `close()`，空闲连接会过期。
- [x] [EN] 2026-12-24, libcurl 8.24.0 libraries built on Windows: `run.sh` on an x86_64 API 34 emulator with `CYL_TEST_LIVE=1`,
  21 device tests, none failed or skipped (redirects after 303 and 307, connection reuse, a second CA, a second mapping,
  concurrent calls, fallback from HTTP/3 to HTTP/2, two live HTTP/3 requests over IPv4, read timeout, a body larger than the
  heap); the release AAR built for all four ABIs. arm64-v8a and armeabi-v7a were compiled, not run.
  [CN] 2026-12-24 用 Windows 构建的 8.24.0 库在 API 34 x86_64 模拟器上 21 个用例全部通过；四个 ABI 的 release AAR 编译通过，arm64-v8a 与 armeabi-v7a 未运行。
- [x] [EN] 2026-12-24, libraries rebuilt (HTTP and HTTPS only, nghttp2 1.71.0, OpenSSL 3.5.10): `run.sh` on x86_64 API 34
  (`CYL_TEST_LIVE=1`) and x86 API 30 emulators, 26 device tests each, none failed; the x86 run skips the live HTTP/3 one.
  New cases: cancel and `callTimeout` during a stalled TLS handshake, the read timeout, a non-ASCII host. A DNS lookup
  that hangs was not tested.
  [CN] 2026-12-24 重建库后（仅 HTTP/HTTPS）在 API 34 x86_64 与 API 30 x86 模拟器上各 26 个用例，无失败（x86 跳过公网 HTTP/3 用例）；卡住的 DNS 查询未测试。
- [x] [EN] 2026-12-24, API 34 emulator started with a resolver that never answers (`-dns-server 10.255.255.1`,
  `CYL_TEST_DNS_HANG=1`): a `callTimeout` of 500 ms and `cancel()` each ended a request in its DNS lookup within 1.5 s.
  [CN] 2026-12-24 在解析器永不应答的 API 34 模拟器上：500 ms 的 `callTimeout` 与 `cancel()` 都在 1.5 秒内结束了处于 DNS 查询中的请求。
- [ ] [EN] Untested bridge rules: a response of 2 GiB, a failed Java allocation.
  [CN] 未测试的桥接规则：2 GiB 响应、Java 内存分配失败。
- [x] `x86` (32-bit) ABI for libcurl, tested on an API 30 x86 emulator in CI. / libcurl 的 32 位 x86 ABI，已在 CI 的 API 30 x86 模拟器上测试。
- [x] [EN] 2026-12-30, 16 KB pages: `run.sh` on an API 35 `google_apis_ps16k` x86_64 emulator (`getconf PAGE_SIZE` 16384), 44
  device tests, none failed, 3 opt-in cases skipped. arm64 with 16 KB pages did not run.
  [CN] 2026-12-30，16 KB 页面：API 35 x86_64 16 KB 模拟器上 44 个设备用例无失败（跳过 3 个可选用例）；arm64 的 16 KB 页面未运行。
- [x] [EN] 2026-12-30, `armeabi-v7a`: `CYL_TEST_ABI=armeabi-v7a run.sh` on an API 30 x86 emulator, which runs ARM code by
  translation (`libndk_translation`): 44 device tests, none failed, 3 opt-in cases skipped. No ARM hardware ran it.
  [CN] 2026-12-30，`armeabi-v7a`：API 30 x86 模拟器经指令翻译运行，44 个设备用例无失败（跳过 3 个）；未在 ARM 硬件上运行。
