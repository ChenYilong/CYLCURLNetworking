# Network engines / 网络引擎

[EN] `CYLNetworkEngine` sends a request through one of two engines, chosen by a SwiftPM package trait. libcurl is the default.
[CN] `CYLNetworkEngine` 通过两个引擎之一发送请求，由 SwiftPM package trait 选择，默认 libcurl。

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
| Before the first request | nothing | `CYLCronet.start(options:)` |
| Protocols | HTTP/1.1, HTTP/2 | HTTP/2, QUIC |

## Origin and licenses / 来源与许可证

[EN] `ios/Sources/CYLCurl` is modified from EMASCurl (Alibaba Cloud, Apache-2.0): files and symbols renamed from EMAS to CYL,
the CA file is read from the SwiftPM resource bundle. License: `ios/Sources/CYLCurl/LICENSE-EMASCurl`. The prebuilt
`libcurl-HTTP2.xcframework` contains curl and nghttp2 (`third-party-licenses/`).
[CN] `ios/Sources/CYLCurl` 修改自阿里云 EMASCurl（Apache-2.0）：文件与符号由 EMAS 改名为 CYL，CA 文件改为从 SwiftPM 资源包读取。
预编译的 `libcurl-HTTP2.xcframework` 含 curl 与 nghttp2。

## Not done / 未完成

- [x] libcurl: one GET to `https://example.com` returned status 200 on an iOS 27.2 simulator (2026-12-17). / libcurl 在模拟器上请求返回 200。
- [ ] Cronet through `CYLNetworkEngine` was only built, no request sent. / Cronet 仅编译通过，未发请求。
- [ ] Owner: the prebuilt `libcurl.a` (byte-identical to upstream's public file) has the upstream builder's home folder path in its debug strings. Keep it, or rebuild from source. / 预编译库的调试信息里含上游构建者的主目录路径（与上游公开文件一致），由所有者决定保留或重新编译。
- [ ] `CYLCURLNetworking` (the Alamofire-like API) still always uses Cronet. / 上层 API 仍固定使用 Cronet。
- [ ] Host mapping (HTTPDNS) is not in `CYLNetworkEngine`; use each engine's own API. / 统一入口未含 HTTPDNS。
- [ ] HTTP/3 build of libcurl; a build script that reproduces the xcframework here. / libcurl 的 HTTP/3 版本与本仓库内的构建脚本。
- [ ] Release note: the package now needs Swift tools 6.1. / 需要 Swift tools 6.1。
