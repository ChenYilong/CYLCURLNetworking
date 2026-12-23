# Changelog

## Unreleased

- **[EN]** iOS `CYLCURLNetworking`: `SessionConfiguration.engine` (`.cronet`, the default, or `.libcurl`, opt-in per `Session`). Nothing changes for existing apps; `.libcurl` needs the `libcurl` trait, which is on by default and links the libcurl library into the product.
  **[CN]** iOS `CYLCURLNetworking`：新增 `SessionConfiguration.engine`（默认 `.cronet`，可按 `Session` 选择 `.libcurl`）。现有 App 不受影响；`.libcurl` 需要默认开启的 `libcurl` trait，并会把 libcurl 链接进该产品。
- **[EN]** Android libcurl: opt-in HTTP/3 (`CYLCurlEngine(http3 = true)`, with a fallback to HTTP/2): the bundled libcurl is built with ngtcp2 and nghttp3 on OpenSSL 3.5. The default stays HTTP/2. The libraries are about 12 to 19% larger (measured on the 8.17.0 libraries).
  **[CN]** Android libcurl：可选的 HTTP/3（`CYLCurlEngine(http3 = true)`，失败回退 HTTP/2）：内置 libcurl 用 OpenSSL 3.5 的 QUIC 加 ngtcp2 与 nghttp3 构建。默认仍是 HTTP/2。库体积约增加 12% 至 19%（以 8.17.0 库测得）。
- **[EN]** Android libcurl: a 32-bit `x86` library (tested on an API 30 x86 emulator in CI). The HarmonyOS libcurl engine depends on `cyl-curl-networking` by version and is released as `cyl-curl-networking-engine-curl-<version>.har`, attached to a release only with `CYL_RELEASE_CURL_HAR=1`.
  **[CN]** Android libcurl：新增 32 位 `x86` 库（CI 的 API 30 x86 模拟器已测试）。鸿蒙 libcurl 引擎按版本依赖 `cyl-curl-networking`，发布为 `cyl-curl-networking-engine-curl-<version>.har`，仅在设置 `CYL_RELEASE_CURL_HAR=1` 时附到发布中。
- **[EN]** Android and HarmonyOS libcurl 8.24.0 (CVE-2026-92392); a DELETE or custom method becomes GET after a 303; libcurl read timeout `readTimeoutMillis` (default 60 s, 0 off); with `http3 = true` a host with an unreachable IPv6 address can end up on HTTP/2.
  **[CN]** Android 与鸿蒙的 libcurl 升级到 8.24.0（CVE-2026-92392）；DELETE 或自定义方法收到 303 后改为 GET；libcurl 读超时 `readTimeoutMillis`（默认 60 秒，0 为关闭）；`http3 = true` 时，主机的 IPv6 地址不可达，请求可能落到 HTTP/2。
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
- **[EN]** iOS `CYLCurl`: a resolver thread whose lookup hangs no longer stops the network thread. `curl_easy_cleanup` joined that thread (14 s in a test with a stubbed `getaddrinfo`), so one cancelled or timed-out request could hold up every transfer; the easy handles now set `CURLOPT_QUICK_EXIT`, which detaches the thread, and it frees its own data when the lookup returns. `enqueue` and `wakeup` no longer wait while a transfer ends. Known limit: scripts/build-libcurl.sh still builds curl 8.17.0 (CVE-2026-92392, HTTP/2 upload) for iOS; Android and HarmonyOS are on 8.24.0 now, and iOS follows in pull request 30.
  **[CN]** iOS `CYLCurl`：查询卡住的解析线程不再让网络线程停摆。以前 `curl_easy_cleanup` 会等待该线程（用替换 `getaddrinfo` 的测试为 14 秒），一个被取消或超时的请求就能拖住所有传输；现在 easy handle 设置了 `CURLOPT_QUICK_EXIT`，该线程被分离，查询返回后自行释放数据。传输结束时 `enqueue` 与 `wakeup` 不再等待。已知限制：iOS 的 scripts/build-libcurl.sh 仍构建 curl 8.17.0（CVE-2026-92392，HTTP/2 上传）；Android 与鸿蒙已升级到 8.24.0，iOS 在 pull request 30 中跟进。
- **[EN]** iOS `CYLCurl`: redirects of requests libcurl does not follow itself (host mapping, DELETE, PATCH and other custom methods). With built-in redirection on, the protocol follows every hop itself (up to 20) and the app sees only the final response. With it off, the first request sends nothing after it hands the redirect over, and a redirect the app refuses now ends with the 3xx response and its body (it used to hang or end empty). A 3xx whose body arrives late no longer ends the task with -999 or an empty body. An empty or unusable `Location` is no redirect (the 3xx is the response; it no longer repeats the request), raw non-ASCII or spaces are percent-encoded first; any 3xx with a `Location` is followed by libcurl alone.
  **[CN]** iOS `CYLCurl`：libcurl 不自行跟随的请求（有域名映射、DELETE、PATCH 等自定义方法）的重定向。内置重定向开启时由协议自己逐跳跟随（最多 20 跳），应用只收到最终响应；关闭时首个请求交出重定向后不再发任何回调，应用拒绝跟随的重定向现在以 3xx 响应及其响应体结束（以前会挂起或得到空响应）。响应体晚到的 3xx 不再以 -999 或空响应体结束任务。空的或无法解析的 `Location` 不再算重定向（3xx 即响应，不再重复发送请求），含空格或原始非 ASCII 的值先做百分号编码；带 `Location` 的 3xx 一律只由 libcurl 跟随。
- **[EN]** iOS `CYLCurl`: a request body is kept as it is read (up to 8 MiB) and libcurl gets a seek callback, so POST and PUT bodies are sent again after 307/308 (PUT also after 301/302) and after a retry; a larger body fails with `NSURLErrorRequestBodyStreamExhausted` when libcurl follows; when the protocol follows or hands over the redirect, a stream body that was not read completely (over 8 MiB, or the 307/308 came first) fails the same way instead of being sent empty or cut (a `Data` body is sent again). PATCH and other methods with `Content-Length: 0` send it; uploads no longer send `Expect: 100-continue`.
  **[CN]** iOS `CYLCurl`：请求体在读取时保留（最多 8 MiB），并给 libcurl 设置 seek 回调，因此 POST、PUT 的请求体在 307/308（PUT 还包括 301/302）重定向和重试后会重新发送；更大的请求体在 libcurl 跟随时以 `NSURLErrorRequestBodyStreamExhausted` 失败；协议自己跟随或交出重定向时，没有读完的流式请求体（超过 8 MiB，或 307/308 先到）同样失败，而不是发送空的或被截断的请求体（`Data` 请求体会重新发送）。PATCH 等方法带 `Content-Length: 0` 时会发送该头；上传不再发送 `Expect: 100-continue`。
- **[EN]** iOS `CYLCurl` and `CYLHop`: Authorization and Cookie also stay behind when a redirect goes to another port or from https to http (where `CYLCurl` follows the hop itself and in `CYLHop`, http to https on the default ports keeps them; a redirect that libcurl follows drops both there); a caller's `Host` header is dropped when the host changes. A request with its own `Cookie` header turns libcurl's cookie engine off, so a cookie set by a redirect cannot make a second `Cookie` header. The response cache is not used by clients with certificate or host name checks off, or with a configured proxy. The entry for a host mapped to several addresses no longer expires.
  **[CN]** iOS `CYLCurl` 与 `CYLHop`：重定向到另一个端口，或从 https 到 http 时同样不带 Authorization 与 Cookie（`CYLCurl` 自己跟随的跳和 `CYLHop` 中，默认端口上 http 升级到 https 则保留；libcurl 自己跟随时同样丢弃）；主机变化时丢弃调用方的 `Host` 头。请求自带 `Cookie` 头时关闭 libcurl 的 Cookie 引擎，重定向设置的 Cookie 不会再产生第二个 `Cookie` 头。关闭证书或域名校验、或配置了代理的客户端不使用响应缓存。多地址映射的条目不再过期。
- **[EN]** iOS: `CYLNetworkConfiguration.connectTimeoutInterval` is `nil` by default (libcurl's own 2.5 s), so `CYLNetworkEngine.configure` with an untouched timeout no longer turns the `.libcurl` session from 30 s to 2.5 s. The `CYLCurlProtocol` setters replace the default configuration with a changed copy instead of changing it in place; a `.libcurl` session is current while the default configuration is the object it was made from (a setter between creating the session and remembering its settings is no longer lost, a connect timeout or closure assigned later is seen), and it removes its configuration when it is invalid.
  **[CN]** iOS：`CYLNetworkConfiguration.connectTimeoutInterval` 默认为 `nil`（libcurl 自己的 2.5 秒），所以未改动超时就调用 `CYLNetworkEngine.configure`，不再把 `.libcurl` 会话从 30 秒降到 2.5 秒。`CYLCurlProtocol` 的 setter 改为用修改后的副本替换默认配置，不再就地修改；`.libcurl` 会话在默认配置仍是创建它的那个对象时有效（创建会话与记录其设置之间的 setter 不再丢失，之后设置的连接超时与闭包都能生效），会话失效时移除自己的配置。
- **[EN]** iOS `CYLCurl`: security. Only `http` and `https` are allowed for a request and for every redirect (`CURLOPT_PROTOCOLS_STR`, `CURLOPT_REDIR_PROTOCOLS_STR`), and the protocol follows only `http`/`https` targets with a host (any other `Location`, such as `file:` or `gopher:`, leaves the 3xx as the response); a 3xx or 407/502 that an HTTP proxy answers to CONNECT is no longer taken for a redirect or response of the https server (`CURLOPT_SUPPRESS_CONNECT_HEADERS`: it stays an error, no cookie is stored). `CYLNetworkEngine.data(for:)` without `configure` makes a new session when a `CYLCurlProtocol` setter replaced the default configuration (a pin, CA or proxy set after the first request was ignored). With built-in redirection off, a refused redirect is delivered only when its transfer has ended and the grace period passed, in one go, and only while the app has not followed (no 3xx body in the final response, no lost redirect while the loader thread is busy); a held 3xx body is limited to 8 MiB. Stream bodies are sent again after a 307/308 the protocol follows or hands over, or the request fails with `NSURLErrorRequestBodyStreamExhausted`; the copy is freed once it has been sent (not while libcurl still sends from it after the target answered). Metrics observers hear the real result of a refused redirect and of the 20-redirect limit; `response.url` is the final URL also when libcurl follows; the configuration manager uses one plain lock (no queue with async barriers, which could deadlock when every worker thread was blocked on a lock whose holder was reading the default configuration), and a setter has taken effect when it returns; no log handler runs inside it.
  **[CN]** iOS `CYLCurl`：安全。请求与每次重定向只允许 `http`、`https`（`CURLOPT_PROTOCOLS_STR`、`CURLOPT_REDIR_PROTOCOLS_STR`），协议自己只跟随带主机的 `http`/`https` 目标（`file:`、`gopher:` 等其他 `Location` 不跟随，3xx 即响应）；HTTP 代理对 CONNECT 回复的 3xx 或 407/502 不再被当作 https 服务器的重定向或响应（`CURLOPT_SUPPRESS_CONNECT_HEADERS`：仍是错误，不存 Cookie）。未调用 `configure` 的 `CYLNetworkEngine.data(for:)` 在 `CYLCurlProtocol` 的 setter 替换了默认配置后会新建 session（之前首个请求之后设置的固定公钥、CA、代理被忽略）。内置重定向关闭时，被拒绝的重定向只在传输结束且等待时间已过后一次性交付，并且只在应用没有跟随时才交付（3xx 响应体不会混入最终响应，加载线程繁忙时也不会丢失重定向）；暂存的 3xx 响应体最多 8 MiB。流式请求体在协议自己跟随或交出的 307/308 之后会重新发送，否则请求以 `NSURLErrorRequestBodyStreamExhausted` 失败；副本发送完毕后释放（目标已响应、libcurl 仍在发送时不会释放）。指标观察者收到被拒绝的重定向与 20 次上限的真实结果；libcurl 自己跟随时 `response.url` 也是最终 URL；配置管理器改用一把普通锁（不再用带异步 barrier 的队列；当所有工作线程都阻塞在持有者正在读取默认配置的锁上时，队列会死锁），setter 返回时已生效；日志回调不在锁内运行。
- **[EN]** iOS `.libcurl` and Cronet sessions: `timeoutIntervalForRequest` is an idle time, as documented: an upload that takes longer than it no longer ends with -1001 while bytes flow. The `.libcurl` session no longer lets URLSession time the task (the interval goes to libcurl as a low-speed limit; the total and connect limits stay); the Cronet exchange restarts its idle timer when upload bytes are read and when the body rewinds.
  **[CN]** iOS `.libcurl` 与 Cronet 会话：`timeoutIntervalForRequest` 按文档是空闲时间：上传时间超过它、但字节仍在流动时，不再以 -1001 结束。`.libcurl` 会话不再让 URLSession 给任务计时（该值作为低速限制交给 libcurl；总时限与连接时限不变）；Cronet 交换在读取上传字节和请求体回绕时重置空闲计时。
- **[EN]** iOS `CYLCurl` response cache: a request with `Range` or `If-Range` neither reads nor writes the cache, a 206 is never stored (an older 206 entry is dropped), `cachePolicy` is honoured (`reloadIgnoringLocalCacheData` and `reloadIgnoringLocalAndRemoteCacheData` skip the lookup and the conditional headers; `returnCacheDataDontLoad` answers from the cache, also a stale entry, or fails with `NSURLErrorResourceUnavailable`), and an answer with `Vary: Cookie` is not stored or served. `returnCacheDataDontLoad` reaches the protocol only when the session has a `urlCache`; without one the system answers -1008 itself.
  **[CN]** iOS `CYLCurl` 响应缓存：带 `Range` 或 `If-Range` 的请求既不读也不写缓存，206 从不存储（旧的 206 条目会被丢弃）；遵守 `cachePolicy`（`reloadIgnoringLocalCacheData`、`reloadIgnoringLocalAndRemoteCacheData` 跳过查找和条件头；`returnCacheDataDontLoad` 用缓存回答，过期条目也可，没有则以 `NSURLErrorResourceUnavailable` 失败）；带 `Vary: Cookie` 的响应不存储也不提供。只有会话设置了 `urlCache` 时 `returnCacheDataDontLoad` 才会到达协议；没有时系统自己回答 -1008。
- **[EN]** iOS `CYLCurl`: `httpShouldHandleCookies = false` is honoured (no stored cookie is sent, the cookies of the answer are not stored); the header update of a 304 also reads lower-case names (HTTP/2 and HTTP/3); a body stream that fails while it is read ends the request with the error of the stream instead of -999; libcurl errors without an `NSURLError` mapping arrive as `NSURLErrorUnknown` with the libcurl error as the underlying error, 77 (CA file) as a certificate error and 97 (proxy) as `NSURLErrorCannotConnectToHost`.
  **[CN]** iOS `CYLCurl`：遵守 `httpShouldHandleCookies = false`（不发送已存 Cookie，也不存储响应的 Cookie）；304 的头更新同样识别小写头名（HTTP/2、HTTP/3）；请求体流在读取时出错，请求以该流的错误结束，而不是 -999；没有 `NSURLError` 对应的 libcurl 错误以 `NSURLErrorUnknown` 到达，libcurl 错误作为 underlying 错误；77（CA 文件）为证书错误，97（代理）为 `NSURLErrorCannotConnectToHost`。
- **[EN]** iOS `.libcurl` session: only 301, 302, 303, 307 and 308 with a non-empty `Location` are redirects (a 300, 304 or 305 is the response); the URL the system made of the `Location` is used (a space or non-ASCII character); a request CYLCurl does not take can never reach the system loader (a last URL protocol fails it); a body without `Content-Type` is sent as `application/octet-stream` as with Cronet; a GET with a body fails with a clear error instead of losing the body.
  **[CN]** iOS `.libcurl` 会话：只有 301、302、303、307、308 且 `Location` 非空才算重定向（300、304、305 即响应）；使用系统由 `Location` 生成的 URL（含空格或非 ASCII 字符）；CYLCurl 不接收的请求绝不会到达系统加载器（最后一个 URL 协议使其失败）；没有 `Content-Type` 的请求体与 Cronet 一致，以 `application/octet-stream` 发送；带请求体的 GET 以明确的错误失败，不再丢掉请求体。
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
  (`cyl-curl-networking-engine-curl`) ([docs](docs/Network-Engines-HarmonyOS.md)). Compiles with DevEco; tested on an x86_64 emulator; arm64-v8a and real devices never ran.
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
