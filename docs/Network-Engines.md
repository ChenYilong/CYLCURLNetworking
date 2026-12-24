# Network engines / 网络引擎

[EN] `CYLNetworkEngine` sends a request through one of two engines, chosen by a SwiftPM package trait. libcurl is the default.
[CN] `CYLNetworkEngine` 通过两个引擎之一发送请求，由 SwiftPM package trait 选择，默认 libcurl。
Android: [Network-Engines-Android.md](Network-Engines-Android.md); HarmonyOS: [Network-Engines-HarmonyOS.md](Network-Engines-HarmonyOS.md).

```swift
.package(url: "https://github.com/ChenYilong/CYLCURLNetworking.git", branch: "master")                       // libcurl
.package(url: "https://github.com/ChenYilong/CYLCURLNetworking.git", branch: "master", traits: ["Cronet"])   // Cronet
```

```swift
import CYLNetworkEngine
CYLNetworkEngine.data(for: request) { data, status, error in }
```

| | libcurl (default) | Cronet |
|:---|:---|:---|
| Product on its own | `CYLCurl` (`NSURLProtocol`) | `CYLCronet` |
| Before the first request | nothing | `CYLNetworkEngine.current.configure(_:)` or `CYLCronet.start(options:)` |
| Protocols | HTTP/1.1, HTTP/2 | HTTP/2, QUIC |

[EN] The settings of both engines go through protocols (`CYLNetworkEngineProtocol`, `CYLNetworkEngineConfiguration`,
`CYLNetworkDNSResolving`, `CYLNetworkTransactionMetrics`, `CYLNetworkLogging`): [Network-Engine-Protocols.md](Network-Engine-Protocols.md).
[CN] 两个引擎的配置都经由协议设置，见 [Network-Engine-Protocols.md](Network-Engine-Protocols.md)。

```swift
let engine = CYLNetworkEngine.current               // CYLCurlEngine or CYLCronetEngine / 由 trait 决定
let configuration = engine.makeConfiguration()
configuration.dnsResolver = MyHTTPDNSResolver()     // CYLNetworkDNSResolving
configuration.connectTimeoutInterval = 3            // libcurl only; Cronet throws unsupported / 仅 libcurl
try engine.configure(configuration)
CYLNetworkEngine.data(for: request) { data, status, error in }
```

[EN] Android: an OkHttp-style client over OkHttp (default), libcurl or Cronet, see [Network-Engines-Android.md](Network-Engines-Android.md).
[CN] Android 端：OkHttp 风格接口，引擎可选 OkHttp（默认）、libcurl、Cronet，见 [Network-Engines-Android.md](Network-Engines-Android.md)。

## Origin and licenses / 来源与许可证

[EN] `ios/Sources/CYLCurl` is modified from EMASCurl (Alibaba Cloud, Apache-2.0): files and symbols renamed from EMAS to CYL,
the CA file is read from the SwiftPM resource bundle, and the Objective-C sources are ported to Swift. License: `ios/Sources/CYLCurl/LICENSE-EMASCurl`. The prebuilt
`libcurl-HTTP2.xcframework` contains curl, nghttp2 and EMASCurl's Secure Transport backend ported to that curl
(`scripts/libcurl-sectransp.patch`; licenses in `third-party-licenses/`).
The patch also differs from curl 8.24.0 in two places, to keep the behavior of the earlier build: the public key pin applies to every HTTPS redirect hop,
and an IPv4 literal is also looked up with `AF_UNSPEC`, so it works on an IPv6-only (NAT64) network (not tested on a real one). This curl has no SMB and adds MQTTS;
the library accepts only HTTP and HTTPS, for redirects too.
Known limit: with a `socks5://` proxy that resolves locally, a request to an IPv4 literal on a NAT64 network sends the proxy the synthesized IPv6 address and does not retry with IPv4; curl 8.17.0 behaved the same.
[CN] `ios/Sources/CYLCurl` 修改自阿里云 EMASCurl（Apache-2.0）：文件与符号由 EMAS 改名为 CYL，CA 文件改为从 SwiftPM 资源包读取，Objective-C 源码已移植为 Swift。
预编译的 `libcurl-HTTP2.xcframework` 含 curl、nghttp2，以及移植到该版本 curl 的 EMASCurl Secure Transport 后端（`scripts/libcurl-sectransp.patch`，许可证见 `third-party-licenses/`）。
为保持旧版本行为，补丁另有两处与 curl 8.24.0 不同：公钥固定对每一跳 HTTPS 重定向都生效；IPv4 字面量地址额外用 `AF_UNSPEC` 解析，以支持纯 IPv6（NAT64）网络（未在真实网络测试）。
该版本 curl 移除了 SMB、新增了 MQTTS；本库只接受 HTTP 与 HTTPS（重定向同样如此）。
已知限制：使用本地解析的 `socks5://` 代理时，在 NAT64 网络上请求 IPv4 字面量地址，发给代理的是合成的 IPv6 地址，且不会用 IPv4 重试（curl 8.17.0 同样如此）。

## Swift port / Swift 移植

[EN] `CYLCurl` is Swift. `CYLCurlShim` (plain C) holds typed wrappers for `curl_easy_setopt`, `curl_easy_getinfo`, `curl_multi_setopt`,
`curl_share_setopt` and `CURLVERSION_NOW`, which Swift cannot use directly. Objective-C callers use `@import CYLCurl;`
(`#import <CYLCurl/...h>` is gone); class names and selectors are unchanged. Not available to Objective-C any more:
`CYLCURL_SDK_VERSION` (now `kCYLCurlSDKVersion`), `CYLCurlLog` and the `CYL_LOG_*` macros, and the block typedef names (the block types are the same).
[CN] `CYLCurl` 已用 Swift 实现。`CYLCurlShim`（纯 C）只封装 Swift 无法直接使用的 `curl_easy_setopt`、`curl_easy_getinfo`、
`curl_multi_setopt`、`curl_share_setopt` 与 `CURLVERSION_NOW`。Objective-C 调用方使用 `@import CYLCurl;`
（原 `#import <CYLCurl/...h>` 头文件已删除），类名与方法选择子不变。Objective-C 中不再可用：
`CYLCURL_SDK_VERSION`（现为 `kCYLCurlSDKVersion`）、`CYLCurlLog` 与 `CYL_LOG_*` 宏、block 的 typedef 名称（block 类型本身不变）。

## Not done / 未完成

- [x] libcurl: one GET to `https://example.com` returned status 200 on an iOS 27.2 simulator (2026-12-17). / libcurl 在模拟器上请求返回 200。
- [x] Cronet through `CYLNetworkEngine`: one request with a `dnsResolver` returned 200 from a local TLS server on an iOS 26.1 simulator (2026-12-17). / Cronet 经统一入口请求返回 200。
- [x] `libcurl.a` rebuilt from source with `scripts/build-libcurl.sh` (curl 8.24.0, nghttp2, Secure Transport): no local paths. curl removed NTLM, so this build has none. / 已从源码编译 curl 8.24.0，不含本地路径；curl 已移除 NTLM，本构建不再支持。
- [x] Squash-merged (#19), so the old binary is not in `master`. / 已 squash 合并，旧二进制不在 `master` 中。
- [x] `CYLCURLNetworking` (the Alamofire-like API): Cronet by default, `SessionConfiguration.engine = .libcurl` opt-in per `Session` (owner's option A, 2026-12-22). / 上层 API 默认使用 Cronet，可按 Session 选择 libcurl。
- [x] Host mapping (HTTPDNS) in `CYLNetworkEngine`: `CYLNetworkEngineConfiguration.dnsResolver` (libcurl: `CURLOPT_CONNECT_TO`, and for several addresses a generated name with a `CURLOPT_RESOLVE` entry; Cronet: a `resolve` header per request). / 统一入口已支持 HTTPDNS。
- [ ] HTTP/3 build of libcurl. Android: done, opt-in with `CYLCurlEngine(http3 = true)` (ngtcp2 and nghttp3 on OpenSSL 3.5, `HTTP3`, on by default, in `build-libcurl-android.sh`); the same recipe is not applied to HarmonyOS. iOS: not possible with Secure Transport, which has no QUIC; it would be a second binary (OpenSSL 3.5) behind a trait. / libcurl 的 HTTP/3 版本：Android 已完成（可选启用）；鸿蒙未应用同一方案；iOS 的 Secure Transport 不支持 QUIC，需要第二个（OpenSSL 3.5）二进制并由 trait 选择。
- [x] Release note in `Release.md`: the package needs Swift tools 6.1. / `Release.md` 已注明需要 Swift tools 6.1。

## Known limits / 已知限制

iOS `CYLCurl`. Each line is a limit that is kept on purpose or not yet fixed. / iOS `CYLCurl` 的已知限制（有意保留或尚未修复）。

- **The connection pool holds 128 connections**, busy ones included, for all hosts together (`CURLMOPT_MAXCONNECTS`; without it libcurl 8.24.0 keeps two per running transfer). When it is full, a connection that turns idle closes the oldest idle one. / 连接池合计最多保留 128 条连接（忙碌连接也计算在内，`CURLMOPT_MAXCONNECTS`；不设置时 libcurl 8.24.0 每个进行中的传输只保留两条）。池满后，又有连接转为空闲时关闭最早的空闲连接。
- **No network monitor.** A connection that died without a reset (Wi-Fi to mobile data, a NAT that drops the flow) is noticed only by a timeout: the first request after the change can still time out. After a timeout on a transfer that had a connection (libcurl's own, the idle timer of a `.libcurl` `Session`, or the URL loading system's when the request got no response within its `timeoutInterval`), and after the HTTP/2 errors 16 and 92, the pooled connections are not reused. This clears the whole pool, so other hosts open new connections too. In an app's own `URLSession`, a timeout from a shorter `timeoutIntervalForRequest` or from `timeoutIntervalForResource` is not seen. / 没有网络监听。无复位即失效的连接（Wi-Fi 切到移动网络、NAT 丢弃连接）只能靠超时发现：网络切换后的第一个请求仍可能超时。带连接的传输超时后（libcurl 自己的、`.libcurl` `Session` 的空闲计时器，或请求在其 `timeoutInterval` 内没有任何响应时 URL 加载系统的超时），以及 HTTP/2 错误 16、92 之后，池中的连接不再复用。清空的是整个连接池，其他主机也会新建连接。App 自己的 `URLSession` 中，更短的 `timeoutIntervalForRequest` 或 `timeoutIntervalForResource` 造成的超时无法识别。
- **A gzip or deflate answer without its end** fails with `NSURLErrorCannotDecodeContentData` after the body was delivered (curl 8.24.0; 8.17.0 accepted it). / 缺少结尾的 gzip 或 deflate 响应在交付响应体之后以 `NSURLErrorCannotDecodeContentData` 失败（curl 8.24.0；8.17.0 接受它）。
- **An HTTP/2 GOAWAY with an error code** ends a request the server did not process with `NSURLErrorBadServerResponse`; curl 8.24.0 does not send it again. After a GOAWAY without error it is sent on a new connection, as before. / 带错误码的 HTTP/2 GOAWAY 使服务器未处理的请求以 `NSURLErrorBadServerResponse` 结束，curl 8.24.0 不再重发；无错误的 GOAWAY 仍像以前一样在新连接上发送。
- **The answer of a redirect followed with a user or password** (in the request URL or in a `Location`) is not cached when libcurl follows it: libcurl leaves both out of the URL the cache is keyed by. / libcurl 跟随的重定向，若请求 URL 或 `Location` 带用户名或密码，响应不缓存：缓存键所用的 URL 不含这两项。
- **Lower-case percent escapes are sent in upper case** (`%2f` becomes `%2F`) in the path (in every case), and in the query of a redirect that libcurl follows itself, by curl 8.24.0 (`lib/urlapi.c`); a hop that the protocol or the app follows keeps the query as written. This holds for iOS, Android and HarmonyOS, which all use curl 8.24.0. A server that signs or compares the raw path must expect upper case. / curl 8.24.0 把小写的百分号转义按大写发送（`%2f` 变为 `%2F`）：路径（任何情况），以及 libcurl 自己跟随的重定向的查询串（`lib/urlapi.c`）；协议或应用跟随的一跳保留原样的查询串。iOS、Android、鸿蒙都使用 curl 8.24.0，因此三端相同。对原始路径做签名或比较的服务器必须按大写处理。
- **A caller's `Host` header on a redirect chain A → B → A** is sent again on the third hop when libcurl follows the chain itself (it compares every hop with the first origin); a chain that the protocol follows itself drops it from B on. / 重定向链 A → B → A 中，libcurl 自己跟随时第三跳会再次发送调用方的 `Host` 头（它把每一跳与第一个源比较）；协议自己跟随的链从 B 起就丢弃它。
- **An IPv6 literal written in long form, with a `Host` header**, stores the answer's cookies under the address, not under the header's name: libcurl shortens the literal, so the two no longer compare equal. / 以长格式书写 IPv6 字面量并带 `Host` 头时，响应的 Cookie 记在地址下而不是该头的主机名下：libcurl 会缩写字面量，两者不再相等。
- **Public key pinning supports RSA 2048, RSA 4096, EC P-256 and EC P-384 keys** (iOS). A correct pin for another key, such as RSA 3072, is refused; this was so before curl 8.24.0 as well. / 公钥固定只支持 RSA 2048、RSA 4096、EC P-256、EC P-384 密钥（iOS）。其他密钥（如 RSA 3072）即使固定值正确也会被拒绝；升级 curl 8.24.0 之前同样如此。
- **Redirects of a request that libcurl does not follow itself** (a host mapping, or a custom method such as DELETE or PATCH). With built-in redirection on, the protocol follows each hop itself (up to 20; only `http` and `https` targets with a host, any other `Location` such as `file:` or `ftp:` leaves the 3xx as the response), so the app's redirect delegate is never asked and sees only the final response; a hop is not checked again against `domainWhiteList`/`domainBlackList`, `urlPathBlackList` or `disabledWhenUsingSystemProxy` (those are read only when a request starts). With built-in redirection **off**, the redirect goes to the URL loading system (`wasRedirectedTo`): when the app follows it, the first request sends nothing more. The URL loading system gives no signal when the app **refuses**, so a refused redirect is delivered only when its transfer has ended **and** 0.5 s have passed without a `stopLoading` (a timer that ran late, because the loader thread was busy, waits 0.5 s more): the 3xx, its whole body and the ending arrive together, so a slow or large 3xx body shows the app nothing until it has ended, and a body over 8 MiB ends the request with the response and `NSURLErrorDataLengthExceedsMaximum`. A `.libcurl` `Session` decides without a wait (`CYLCurlTransport` refuses the redirect at once and cancels). A redirect target outside the allow list, or on the block list, then leaves CYLCurl (system loader, without the configured CA, pinning, proxy or mapping). A `Location` with raw non-UTF-8 bytes (GBK, Latin-1) is read as Latin-1 and percent-encoded as UTF-8 on this path, where libcurl would send the raw bytes. / 由协议自己跟随（有域名映射或自定义方法）：内置重定向开启时协议内部逐跳跟随（最多 20 跳；只跟随带主机的 `http`/`https` 目标，`file:`、`ftp:` 等其他 `Location` 不跟随，3xx 即响应），应用的重定向代理不会被询问，只收到最终响应，各跳不再按白/黑名单、`urlPathBlackList`、`disabledWhenUsingSystemProxy` 检查（这些只在请求开始时读取）；内置重定向**关闭**时交给 URL 加载系统（`wasRedirectedTo`），应用跟随则首个请求不再发任何回调。应用**拒绝**时系统不给任何信号，因此被拒绝的重定向要在传输已结束**并且**交出后 0.5 秒内没有收到 `stopLoading` 才交付（定时器因加载线程繁忙而迟到时再等 0.5 秒）：3xx、完整响应体与结束回调一起到达，所以缓慢或很大的 3xx 响应体在结束之前应用什么也看不到，超过 8 MiB 则以该响应和 `NSURLErrorDataLengthExceedsMaximum` 结束请求。`.libcurl` 的 `Session` 不需要等待（`CYLCurlTransport` 立即拒绝并取消）。白名单外或黑名单内的目标会离开 CYLCurl（走系统加载器，没有配置的 CA、固定公钥、代理与映射）。此路径上 `Location` 的原始非 UTF-8 字节（GBK、Latin-1）按 Latin-1 读取并以 UTF-8 做百分号编码，而 libcurl 会原样发送原始字节。
- **A request body is kept while it is read, up to 8 MiB**, so libcurl can send it again after 307/308 (and PUT after 301/302) or a retry on a new connection. The copy is freed when it has been sent after the final response started, For a hop the protocol follows, the first hop keeps its copy (up to 8 MiB of a `Data` body) until the whole task has ended, while the new hop has its own. A body larger than 8 MiB cannot be rewound: when libcurl follows the redirect, the request fails with `NSURLErrorRequestBodyStreamExhausted` (also for `Data` and file bodies); when the protocol follows or hands over, only a **stream** body fails the same way (a `Data` body gets a fresh stream from the copied request, so it is sent again whatever its size). A 307/308 that comes before a stream body was read fails only when the protocol follows or hands over the redirect; when libcurl follows, it rewinds and sends everything. A retry on a dead reused connection is covered by the same seek callback; it was not tested (the dead connection cannot be made on demand). The copies of parallel uploads add up. / 请求体读取时会保留（最多 8 MiB），以便 307/308（PUT 还包括 301/302）重定向或在新连接上重试时重新发送。副本在最终响应开始后发送完毕时释放，协议自己跟随的一跳，第一跳保留它的副本（`Data` 请求体最多 8 MiB）直到整个任务结束，新的一跳有自己的副本。超过 8 MiB 的请求体无法回退：libcurl 跟随时请求以 `NSURLErrorRequestBodyStreamExhausted` 失败（`Data` 与文件请求体同样）；协议自己跟随或交出时只有**流式**请求体这样失败（`Data` 请求体由复制出的请求得到新的流，无论多大都会重新发送）。在流式请求体读完之前到达的 307/308，只有协议自己跟随或交出时才失败；libcurl 跟随时会回退并发送全部内容。死连接上的重试走同一个 seek 回调，未测试（无法按需制造死连接）。并行上传的副本会累加。
- **The default configuration must not be changed in place.** The `CYLCurlProtocol` setters and `setDefaultConfiguration(_:)` replace it with a changed copy; the `.libcurl` session of `CYLCURLNetworking` and the private session of `CYLNetworkEngine.data(for:)` (while no `configure` was called) notice a change by the identity of the object. Assigning to the object that `CYLCurlProtocol.defaultConfiguration()` returns is not supported. / 默认配置不能就地修改：setter 与 `setDefaultConfiguration(_:)` 会换成修改后的副本；`CYLCURLNetworking` 的 `.libcurl` session 与 `CYLNetworkEngine.data(for:)` 的内部 session（未调用 `configure` 时）以对象身份判断是否变化；直接给 `defaultConfiguration()` 返回的对象赋值不受支持。
- **Configurations of `CYLNetworkEngine.configure` sessions are kept.** The `.libcurl` session of `CYLCURLNetworking` removes the configuration it installed when its session is invalid; each `CYLNetworkEngine.configure` call in `CYLCurlEngine` still leaves one entry (with its resolver and observer closures) for the life of the process. / `CYLNetworkEngine.configure` 创建的 session 的配置会保留：`CYLCURLNetworking` 的 `.libcurl` 会话在 session 失效时移除自己安装的配置；`CYLCurlEngine` 每次 `configure` 仍会留下一条配置（连同解析器与观察者闭包），直到进程结束。
- **The generated host name of a mapping to several addresses** (`cylmap-<hash>.invalid`) has a permanent resolve entry (no leading `+`, which would make it expire after curl's default 60 s, so that a late retry on a new connection asked the system DNS for the `.invalid` name). Not tested: it needs a wait of more than 60 s, so the check rests on reading `lib/vdns/dnscache.c` (`Curl_loadhostpairs`). / 多地址映射的生成名称（`cylmap-<hash>.invalid`）的 resolve 条目是永久的（不带前导 `+`；带 `+` 会在 curl 默认的 60 秒后过期，迟到的重试就会向系统 DNS 查询这个 `.invalid` 名称）。未做测试（需要等待 60 秒以上），依据是对 `lib/vdns/dnscache.c`（`Curl_loadhostpairs`）的阅读。
- **A hanging DNS lookup** does not stop the network thread: curl 8.24.0 runs lookups on the multi handle's own resolver threads and does not wait for a running one. The library raises their number from 20 to 64. A request that has to look a name up uses two, and a cancelled request keeps its running lookups, so fewer than 32 requests with hanging lookups at a time, also to one host, leave other hosts resolving. `CURLOPT_QUICK_EXIT` has no effect on the multi interface any more and is no longer set on iOS. / DNS 查询卡住不会拖住网络线程：curl 8.24.0 在 multi handle 自己的解析线程上查询，且不等待进行中的查询。本库把线程数从 20 提高到 64。每个需要解析域名的请求占两个线程，请求取消后进行中的查询仍占用线程，因此同时少于 32 个查询卡住的请求（即使是同一主机）时，其他主机仍可解析。`CURLOPT_QUICK_EXIT` 对 multi 接口已无作用，iOS 不再设置。
- **Redirection off, a `Location` with another scheme** (`file:`, `ftp:`): the 3xx is the response and the redirect delegate is not asked. / 内置重定向关闭时，`Location` 为其他协议（`file:`、`ftp:`）：3xx 即响应，不会询问重定向代理。
- **Redirection off, a 307/308 with a stream body that cannot be sent again**: the task fails with `NSURLErrorRequestBodyStreamExhausted` before the delegate is asked. / 内置重定向关闭时，流式请求体无法重新发送的 307/308：任务在询问代理之前就以 `NSURLErrorRequestBodyStreamExhausted` 失败。
- **A proxy that refuses CONNECT** (407, 502) shows up as `NSURLErrorCannotConnectToHost` (curl 8.24.0; `NSURLErrorNetworkConnectionLost` before), without the status (the CONNECT answer is not passed on). / 拒绝 CONNECT 的代理（407、502）表现为 `NSURLErrorCannotConnectToHost`（curl 8.24.0 起；此前为 `NSURLErrorNetworkConnectionLost`），不带状态码（CONNECT 的回复不会传给应用）。
- **Each new private `CYLNetworkEngine.data(for:)` session** made after a setter leaves one configuration for the life of the process, like each `configure` call. / 设置器之后新建的每个 `CYLNetworkEngine.data(for:)` 内部 session，与每次 `configure` 一样，会在进程内留下一条配置。
- **The Secure Transport backend of iOS gets no fixes from curl.** It is ported (`scripts/libcurl-sectransp.patch`, from EMASCurl): curl removed it, so a security fix in curl's own backends does not reach it. `docs/Release.md` has a step that reads curl's advisories before each release. How long iOS stays on this backend is the owner's decision (B3-IOS). / iOS 的 Secure Transport 后端得不到 curl 的修复：它是移植而来（`scripts/libcurl-sectransp.patch`，来自 EMASCurl），curl 已移除它，curl 自有后端的安全修复不会到达这里。`docs/Release.md` 有一步在每次发布前查看 curl 公告。iOS 还在该后端上停留多久由仓库所有者决定（B3-IOS）。
- **A `Session` request given as `URLRequest` with `httpBodyStream`** sends an empty body on 307/308 and on a retry (both engines); use `Data` bodies there. / 以 `URLRequest` 传入 `httpBodyStream` 的 `Session` 请求，在 307/308 与重试时发送空请求体（两种引擎都是）；请改用 `Data` 请求体。
- **A body stream that has no bytes yet** (a pipe or bound stream pair) pauses the upload; other transfers go on. The network thread looks at the stream again after 1 ms, then ever more rarely up to 20 ms, until it has bytes, has ended or has failed. A custom `InputStream` must report `hasBytesAvailable` or an end or error `streamStatus`, or the upload stays paused until its idle time ends it (CYLCurl counts it, as libcurl does not while an upload is paused). / 暂时没有字节的请求体流（管道、绑定流对）会暂停上传，其他传输照常进行。网络线程 1 毫秒后再次查看，之后间隔逐渐加大到 20 毫秒，直到流有数据、结束或出错。自定义 `InputStream` 必须通过 `hasBytesAvailable` 或结束、错误的 `streamStatus` 反映状态，否则上传一直暂停到空闲超时（libcurl 在上传暂停时不计时，由 CYLCurl 计时）。
- **A 304 after a redirect** is taken as the revalidation of the first URL's entry when libcurl follows the redirect itself; the system proxy is chosen for the first URL only in that case. / libcurl 自己跟随重定向时，重定向后收到的 304 会被当作第一个 URL 缓存条目的重新验证；系统代理也只按第一个 URL 选择。
- **libcurl's cookie engine** (redirection on, for a GET, HEAD, POST or PUT without its own `Cookie` header, also the first request) sends at most 150 cookies and a `Cookie` line of less than 8190 bytes in total; the rest is left out silently (three stored cookies of 3 KB each lose the third). A **PAC** (proxy auto-configuration) system proxy is ignored. / 内置重定向开启时（GET、HEAD、POST、PUT，且请求没有自己的 `Cookie` 头，第一次请求也一样），libcurl 的 Cookie 引擎每个请求最多发送 150 个 Cookie，且 `Cookie` 行总长小于 8190 字节；其余的被静默丢弃（三个各 3 KB 的已存 Cookie 会丢掉第三个）。系统的 **PAC**（代理自动配置）代理被忽略。
- **The log handler runs while a lock is held** when `CYLCurlEngine` or the `.libcurl` session makes a session (`CYLCurlProtocol.install` logs): a handler must not call back into the engine or the session. / `CYLCurlEngine` 或 `.libcurl` 会话创建 session 时（`CYLCurlProtocol.install` 会写日志），日志回调在持锁状态下运行：回调不得再调用引擎或会话。
- **Idle time with `CYLNetworkEngine.data(for:)` (libcurl)**: the idle time is a libcurl low-speed limit, so a stalled transfer ends about 6 s later than the interval (libcurl averages the speed over about 5 s), and nothing times the request out while a resolver of the app blocks the network thread. An app that installs `CYLCurlProtocol` in its **own** `URLSession` has to raise `timeoutInterval` for long uploads: the URL loading system times a task out after that interval of silence, and an upload is silent. / `CYLNetworkEngine.data(for:)`（libcurl）的空闲时间是 libcurl 的低速限制，所以停滞的传输比设定值晚约 6 秒结束（libcurl 在约 5 秒窗口内平均速度），App 的解析器阻塞网络线程期间没有任何东西让请求超时。把 `CYLCurlProtocol` 安装到**自己的** `URLSession` 的 App，上传较久时必须调大 `timeoutInterval`：URL 加载系统在该间隔内没有任何回调就让任务超时，而上传期间没有回调。
- **A held 3xx body over 8 MiB** (redirection off) reaches metrics observers as `NSURLErrorCancelled`, while the app gets `NSURLErrorDataLengthExceedsMaximum`. / 内置重定向关闭时，超过 8 MiB 的暂存 3xx 响应体：指标观察者收到 `NSURLErrorCancelled`，应用收到 `NSURLErrorDataLengthExceedsMaximum`。
