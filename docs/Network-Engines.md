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
The patch also differs from curl 8.24.0 in two places, to keep the behavior of the earlier build: the public key pin applies to every redirect hop,
and an IPv4 literal is also looked up with `AF_UNSPEC`, so it works on an IPv6-only (NAT64) network (not tested on a real one). This curl has no SMB and adds MQTTS;
the library accepts only HTTP and HTTPS.
[CN] `ios/Sources/CYLCurl` 修改自阿里云 EMASCurl（Apache-2.0）：文件与符号由 EMAS 改名为 CYL，CA 文件改为从 SwiftPM 资源包读取，Objective-C 源码已移植为 Swift。
预编译的 `libcurl-HTTP2.xcframework` 含 curl、nghttp2，以及移植到该版本 curl 的 EMASCurl Secure Transport 后端（`scripts/libcurl-sectransp.patch`，许可证见 `third-party-licenses/`）。
为保持旧版本行为，补丁另有两处与 curl 8.24.0 不同：公钥固定对每一跳重定向都生效；IPv4 字面量地址额外用 `AF_UNSPEC` 解析，以支持纯 IPv6（NAT64）网络（未在真实网络测试）。
该版本 curl 移除了 SMB、新增了 MQTTS；本库只接受 HTTP 与 HTTPS。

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
- [ ] `CYLCURLNetworking` (the Alamofire-like API) still always uses Cronet. / 上层 API 仍固定使用 Cronet。
- [x] Host mapping (HTTPDNS) in `CYLNetworkEngine`: `CYLNetworkEngineConfiguration.dnsResolver` (libcurl: `CURLOPT_RESOLVE`; Cronet: a `resolve` header per request). / 统一入口已支持 HTTPDNS。
- [ ] HTTP/3 build of libcurl. / libcurl 的 HTTP/3 版本。
- [x] Release note in `Release.md`: the package needs Swift tools 6.1. / `Release.md` 已注明需要 Swift tools 6.1。
