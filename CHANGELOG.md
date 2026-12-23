# Changelog

## Unreleased

- **[EN]** iOS `CYLCURLNetworking`: `SessionConfiguration.engine` (`.cronet`, the default, or `.libcurl`, opt-in per `Session`). Nothing changes for existing apps; `.libcurl` needs the `libcurl` trait, which is on by default and links the libcurl library into the product.
  **[CN]** iOS `CYLCURLNetworking`：新增 `SessionConfiguration.engine`（默认 `.cronet`，可按 `Session` 选择 `.libcurl`）。现有 App 不受影响；`.libcurl` 需要默认开启的 `libcurl` trait，并会把 libcurl 链接进该产品。
- **[EN]** Android libcurl: opt-in HTTP/3 (`CYLCurlEngine(http3 = true)`, with a fallback to HTTP/2): the bundled libcurl is built with ngtcp2 and nghttp3 on OpenSSL 3.5. The default stays HTTP/2. The libraries are about 25% larger.
  **[CN]** Android libcurl：可选的 HTTP/3（`CYLCurlEngine(http3 = true)`，失败回退 HTTP/2）：内置 libcurl 用 OpenSSL 3.5 的 QUIC 加 ngtcp2 与 nghttp3 构建。默认仍是 HTTP/2。库体积约增加 25%。
- **[EN]** Android libcurl: a 32-bit `x86` library (tested on an API 30 x86 emulator in CI). The HarmonyOS libcurl engine depends on `cyl-curl-networking` by version and is released as `cyl-curl-networking-engine-curl-<version>.har`.
  **[CN]** Android libcurl：新增 32 位 `x86` 库（CI 的 API 30 x86 模拟器已测试）。鸿蒙 libcurl 引擎按版本依赖 `cyl-curl-networking`，发布为 `cyl-curl-networking-engine-curl-<version>.har`。
- **[EN]** Android libcurl engine: connections are reused across requests (a pool of idle libcurl handles; one thread owns a handle at a time); a different CA, certificate check or host mapping never reuses a connection.
  **[CN]** Android libcurl 引擎：跨请求复用连接（空闲 libcurl handle 池；同一时刻一个线程拥有一个 handle）；CA、证书校验或域名映射不同则不复用。
- **[EN]** iOS `CYLCurl`: domain allow and block lists match a host and its subdomains, no longer any host with the same
  ending; a cookie set after a redirect is stored for the host that set it.
  **[CN]** iOS `CYLCurl`：域名白名单/黑名单只匹配该主机及子域名；重定向后设置的 Cookie 归属设置它的主机。
- **[EN]** iOS `CYLCurl`: with built-in redirection, a redirect to another host no longer carries the first host's cookies (libcurl's cookie engine now sends each cookie only to its own host). `.libcurl` sessions fail a request CYLCurl does not take (allow or deny list, intercept off) instead of sending it through the system loader without the engine's CA and pinning; the default connect timeout of a `.libcurl` session is 30 s, not CYLCurl's 2.5 s.
  **[CN]** iOS `CYLCurl`：启用内置重定向时，重定向到其他主机不再携带第一个主机的 Cookie（改用 libcurl 自带的 Cookie 引擎，按主机发送）。`.libcurl` 会话遇到 CYLCurl 不处理的请求（白/黑名单、关闭拦截）时直接失败，不再走系统加载器（那样没有引擎的 CA 与证书固定）；`.libcurl` 会话默认连接超时为 30 秒，而不是 CYLCurl 的 2.5 秒。
- **[EN]** iOS `CYLCurl`: a host mapping (HTTPDNS, `dnsResolver` or `dnsResolveHandler`) no longer goes into the DNS cache that all handles share, so one client's mapping no longer reaches other clients or the host app, and two clients that map one host to different addresses no longer share a connection. One address becomes a `CURLOPT_CONNECT_TO` target; several addresses become a connect-to target with a generated name that exists only for that address list, and only that name gets the `CURLOPT_RESOLVE` entry, so libcurl still tries the next address. The Host header, SNI and certificate check keep the original host name; IPv6 addresses are bracketed for you. Unchanged: with a proxy no mapping is applied, and a redirect target is resolved by the system DNS (the mapping is for the first request's host).
  **[CN]** iOS `CYLCurl`：域名映射（HTTPDNS、`dnsResolver`、`dnsResolveHandler`）不再进入所有 handle 共享的 DNS 缓存，因此一个客户端的映射不会影响其他客户端或宿主 App，两个客户端把同一域名映射到不同地址时也不再共用连接。单个地址改用 `CURLOPT_CONNECT_TO`；多个地址时连接目标是仅对该地址列表存在的生成名称，只有这个名称拥有 `CURLOPT_RESOLVE` 条目，libcurl 仍会尝试下一个地址。Host 头、SNI 与证书校验仍使用原域名；IPv6 地址自动加方括号。不变：使用代理时不应用映射；重定向目标由系统 DNS 解析（映射只针对第一次请求的域名）。
- **[EN]** iOS `CYLCurl`: a request with its own `Cookie` header no longer gets the stored cookies as a second `Cookie` header; with built-in redirection libcurl's cookie engine is always on and holds every stored cookie, so a cookie set by a redirect response and the stored cookies of the target host reach the next hop; DELETE, PATCH and other custom methods answered with 303 are repeated as GET (libcurl does not follow those itself now, nor when a host mapping is set: the redirect goes back to the URL loading system, which asks the resolver for every hop); with built-in redirection off the redirect request drops `Authorization` and `Cookie` for another host or https to http, and becomes a GET after 303 (and a POST after 301/302); a 3xx without `Location` is delivered with built-in redirection too; PATCH, DELETE and other custom methods send their body with a `Content-Length`; an IP-literal host is not mapped; the generated name of a several-address mapping hashes the sorted list; a client with a mapping, CA file or pinning key does not use the shared response cache. `CYLCurlConfiguration.connectTimeoutIsExplicit` tells an assigned timeout from the default.
  **[CN]** iOS `CYLCurl`：请求自带 `Cookie` 头时不再附加已存 Cookie；启用内置重定向时 libcurl 的 Cookie 引擎始终开启并载入所有已存 Cookie，重定向响应设置的 Cookie 和目标主机的已存 Cookie 都会发给下一跳；DELETE、PATCH 等自定义方法收到 303 后改用 GET（这类请求以及设置了域名映射的请求不再由 libcurl 自行跟随，而是交回 URL 加载系统，每一跳重新询问解析器）；关闭内置重定向时，重定向请求在主机变化或 https 降为 http 时丢弃 `Authorization` 与 `Cookie`，303（以及 301/302 后的 POST）改为 GET；内置重定向开启时，没有 `Location` 的 3xx 也会交付；PATCH、DELETE 等自定义方法带 `Content-Length` 发送 body；IP 字面量主机不做映射；多地址映射的生成名称按排序后的地址列表计算；设置了映射、CA 文件或公钥固定的客户端不使用共享响应缓存。新增 `CYLCurlConfiguration.connectTimeoutIsExplicit`，用于区分显式设置的超时与默认值。
- **[EN]** iOS `.libcurl` session: settings changed with the `CYLCurlProtocol` setters after the first request (pinning, CA, proxy, lists) now apply to the next request; the accept check and the task are made under one lock from the same configuration, and `CYLCurlEngine.data` makes its task under its lock, so `configure` while requests start cannot use an invalidated session. A request the engine does not take names its real reason, including a system proxy with `isDisabledWhenUsingSystemProxy`. An assigned connect timeout (also 2.5 s) is kept. Known limit: with both traits on, `CYLNetworkEngine.configure` reaches Cronet only; set CYLCurl through `CYLCurlProtocol.setDefaultConfiguration`.
  **[CN]** iOS `.libcurl` 会话：首次请求之后用 `CYLCurlProtocol` 的 setter 修改的设置（公钥固定、CA、代理、名单）对下一次请求生效；接受检查与创建任务在同一把锁内使用同一份配置，`CYLCurlEngine.data` 也在锁内创建任务，因此请求启动时调用 `configure` 不会用到已失效的 session。引擎不处理的请求会给出真实原因（包括 `isDisabledWhenUsingSystemProxy` 与系统代理）。显式设置的连接超时（包括 2.5 秒）会保留。已知限制：同时启用两个 trait 时 `CYLNetworkEngine.configure` 只作用于 Cronet，请用 `CYLCurlProtocol.setDefaultConfiguration` 配置 CYLCurl。
- **[EN]** iOS `CYLCurl`: a resolver thread whose lookup hangs no longer stops the network thread. `curl_easy_cleanup` joined that thread (14 s in a test with a stubbed `getaddrinfo`), so one cancelled or timed-out request could hold up every transfer; the easy handles now set `CURLOPT_QUICK_EXIT`, which detaches the thread, and it frees its own data when the lookup returns. `enqueue` and `wakeup` no longer wait while a transfer ends. Known limit: scripts/build-libcurl.sh pins curl 8.17.0 (CVE-2026-92392, HTTP/2 upload); the upgrade is a separate pull request.
  **[CN]** iOS `CYLCurl`：查询卡住的解析线程不再让网络线程停摆。以前 `curl_easy_cleanup` 会等待该线程（用替换 `getaddrinfo` 的测试为 14 秒），一个被取消或超时的请求就能拖住所有传输；现在 easy handle 设置了 `CURLOPT_QUICK_EXIT`，该线程被分离，查询返回后自行释放数据。传输结束时 `enqueue` 与 `wakeup` 不再等待。已知限制：scripts/build-libcurl.sh 固定 curl 8.17.0（CVE-2026-92392，HTTP/2 上传）；升级将另开 PR。
- **[EN]** Android: `CYLRequest.newBuilder().post(newBody)` takes the new body's `Content-Type`; the libcurl engine percent-encodes the URL like OkHttp and checks JNI allocation results.
  **[CN]** Android：`CYLRequest.newBuilder().post(新 body)` 使用新 body 的 `Content-Type`；libcurl 引擎像 OkHttp 一样对 URL 做百分号编码，并检查 JNI 分配结果。
- **[EN]** Android: a canceled call reports "Canceled" even when the engine fails outside `IOException`.
  **[CN]** Android：已取消的请求即使引擎抛出非 `IOException`，也报告 "Canceled"。
- **[EN]** HarmonyOS: two compile errors fixed (`CylRequestBody.create`; the libcurl bridge's CMake flags).
  **[CN]** 鸿蒙：修复两处编译错误（`CylRequestBody.create`、libcurl 桥接的 CMake 参数）。
- **[EN]** libcurl engines (Android, HarmonyOS): running out of memory while building the header or host-mapping list now
  fails the request instead of silently sending it without them.
  **[CN]** libcurl 引擎（Android、鸿蒙）：构造请求头或域名映射列表时内存不足，现在让请求失败，不再静默丢弃。
- The Claude plugin (`.claude-plugin/plugin.json`) and the skill carry the release version; a mirror tag must match it.
  插件与 skill 使用发布版本号，镜像标签必须一致。

- **[EN] BREAKING:** the Swift package needs Swift tools 6.1.
  **[CN]** 破坏性变更：Swift 包需要 Swift tools 6.1。
- **[EN]** iOS: `CYLNetworkEngine`, one protocol-based API over libcurl (default, product `CYLCurl`) or Cronet, chosen
  by a package trait ([docs](docs/Network-Engines.md)).
  **[CN]** iOS：`CYLNetworkEngine`，由 package trait 选择 libcurl（默认）或 Cronet。
- **[EN]** Android libcurl engine: a redirect from http to https is now verified with the CA (it failed with curl error 60).
  **[CN]** Android libcurl 引擎：http 跳转到 https 现在会用 CA 校验（此前报 curl 错误 60）。
- **[EN] BREAKING (iOS `CYLCurl`, never released):** `CYLCurlConfiguration.default()` is now
  `defaultConfiguration()` (the Objective-C name is unchanged), and `CYLCURL_SDK_VERSION` is now `kCYLCurlSDKVersion`.
  **[CN]** 破坏性变更（iOS `CYLCurl`，未发布过）：`default()` 改名为 `defaultConfiguration()`，`CYLCURL_SDK_VERSION` 改名为 `kCYLCurlSDKVersion`。
- **[EN]** Android libcurl engine: `hostMappings` (HTTPDNS), for every port and redirect.
  **[CN]** Android libcurl 引擎：支持 `hostMappings`（HTTPDNS）。
- **[EN]** Android: `enqueue` reports a `RuntimeException` or a `LinkageError` (a missing native library) from an engine to `onFailure` instead of losing the callback.
  **[CN]** Android：`enqueue` 中引擎抛出的 `RuntimeException` 或 `LinkageError`（缺少原生库）会回调 `onFailure`，不再丢失回调。
- **[EN]** Android libcurl engine: a redirect of a PUT, PATCH or DELETE (307, 308) keeps the method; `CURLOPT_FOLLOWLOCATION` was `3` (first request only) instead of `2` (`CURLFOLLOW_OBEYCODE`). A `hostMappings` address with a port (`1.2.3.4:8443`) is rejected at construction.
  **[CN]** Android libcurl 引擎：PUT、PATCH、DELETE 的 307、308 跳转现在保留请求方法（此前 `CURLOPT_FOLLOWLOCATION` 误用 `3`，仅首个请求保留，应为 `2`）；带端口的 `hostMappings` 地址在构造时即被拒绝。
- **[EN]** Android: `cyl-curl-networking`, an OkHttp-style client whose engine is OkHttp (default), libcurl
  (`cyl-curl-networking-engine-curl`) or Cronet (`cyl-curl-networking-engine-cronet`) ([docs](docs/Network-Engines-Android.md)).
  **[CN]** Android：OkHttp 风格客户端，引擎可选 OkHttp（默认）、libcurl、Cronet。

- **[EN]** HarmonyOS: `setHostMappings` and both engines' `hostMappings` now throw on an empty or `host:port` name, an address with a port, brackets or a zone id (`%`), as the Android libcurl engine does; the libcurl engine keeps the method of a PUT, PATCH or DELETE across a 307 or 308 redirect.
  **[CN]** 鸿蒙：`setHostMappings` 与两个引擎的 `hostMappings` 对空主机名、`host:port`、带端口/方括号/区域 ID（`%`）的地址会抛错，与 Android libcurl 引擎一致；libcurl 引擎在 307、308 跳转时保留 PUT、PATCH、DELETE 方法。
- **[EN]** HarmonyOS: `CylHttpClient`, an OkHttp-style client whose engine is RCP (default) or libcurl
  (`cyl-curl-networking-engine-curl`) ([docs](docs/Network-Engines-HarmonyOS.md)). Compiles with DevEco; its engine tests passed on an x86_64 emulator on 2026-12-23 (arm64-v8a and real devices not run).
  **[CN]** 鸿蒙：OkHttp 风格客户端，引擎可选 RCP（默认）、libcurl；可编译，尚未运行。

## 0.3.0 (2026-12-15)

- **[EN] BREAKING:** packages are renamed; the 2017 libcurl layer is removed (readable at tag 0.2.0).
  **[CN]** 破坏性变更：包改名；删除 2017 年的 libcurl 旧层（0.2.0 标签可查）。

| 0.2.0 | 0.3.0 |
|:---|:---|
| `com.chenyilong:cylcronet` | `io.github.chenyilong:cyl-curl-networking-cronet` |
| `com.chenyilong:cyllocalproxy` | `io.github.chenyilong:cyl-curl-networking-local-proxy` |
| Flutter `cyl_cronet`, `package:cyl_cronet/…` | `cyl_curl_networking`, `package:cyl_curl_networking/…` |
| `react-native-cyl-cronet` | `cyl-curl-networking-react-native` |
| `miniprogram-cyl-cronet` | `cyl-curl-networking-miniprogram` |
| `@chenyilong/cyl_cronet` | `cyl-curl-networking` |

## 0.2.0 (2026-12-15)

First tagged release / 第一个打标签的版本。

- **[EN]** Versioned installs: SwiftPM `from: "0.2.0"`, Gradle `0.2.0`, Flutter `ref: 0.2.0`, React Native, mini
  program and HarmonyOS packages attached to the release. The Android AAR declares its permissions.
  **[CN]** 按版本号接入；Android AAR 自带权限声明；React Native、小程序、鸿蒙的包随 Release 提供。

- **[EN] BREAKING:** the React Native iOS module needs React Native 0.87+ with Swift Package Manager; no CocoaPods.
  **[CN]** 破坏性变更：React Native iOS 模块需要 0.87+ 和 Swift Package Manager，不再支持 CocoaPods。
- **[EN]** The demo is a Swift app on the Swift package; the 2017 demo project and its bundled libraries are removed.
  **[CN]** Demo 改为使用 Swift 包的 Swift 应用；2017 年的 Demo 工程和自带的第三方库已删除。
- **[EN]** Flutter plugin installs on stable Flutter and builds on AGP 9.1; React Native entry points use the sources.
  **[CN]** Flutter 插件可在稳定版安装并用 AGP 9.1 构建；React Native 入口指向源码。
- **[EN]** Usage guides per platform, API map, lifecycle notes and CI rules.
  **[CN]** 各平台用法、接口对照、生命周期说明与 CI 规则。
- **[EN]** Project documentation and agent rules written for this repository.
  **[CN]** 为本仓库编写项目文档和代理规则。
- **[EN]** Cronet packages for iOS, Android, Flutter, React Native, mini program and HarmonyOS (PR #1).
  **[CN]** iOS、Android、Flutter、React Native、小程序、HarmonyOS 的 Cronet 包（PR #1）。
- **[EN]** Initial import of the libcurl networking layer and demo (2017 sources).
  **[CN]** 首次导入基于 libcurl 的网络层和 Demo（2017 年代码）。
