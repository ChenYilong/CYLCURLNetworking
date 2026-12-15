# 调研：将 Chromium 网络栈（Cronet）编译为多端二进制并通过 CYLCURLNetworking 统一分发

> 状态：调研稿 v2（补充 IP 直连 / SSURLSession） · 日期：2026-12-14 · 目标使用方：CYLWeb
>
> ⚠️ **v3 更正（2026-12-14）**：Chromium `main` 上 `components/cronet/ios` 与 `components/cronet/native`（C API）**已被删除**，README 写明 "Cronet dropped its best-effort iOS implementation as of version M108"。因此本文下面凡是"iOS / C API 用当前 Stable 源码自行构建"的说法都**不成立**：iOS 最新只能用 M107（本仓库已打包，见 [cronet-ios.md](cronet-ios.md)），更新版本需要自己把 M107 的 iOS / C API 封装层移植到新版 Chromium 并长期维护。官方只继续维护 Android 版 Cronet。"Chromium 全平台"的可行性和对 CYLWebViewController 的影响见 [cronet-ios-cylwebviewcontroller-validation.md](cronet-ios-cylwebviewcontroller-validation.md)。
>
> 标记说明：**【待实测】** = 需要在真实构建环境中跑一次才能得出准确数字；**【待核实】** = 依赖外部平台当前政策/版本，落地前需再查官方文档。

---

## 0. 结论先行（TL;DR）

> **定位（v2 更新）**：本调研的核心诉求是 **iOS / Android 的 IP 直连（HTTPDNS）且正确支持 SNI**，并希望一套实现覆盖全平台。方向确定为：**以 Chromium 网络栈（Cronet）为主线，编译后支持全平台**；SSURLSession / libcurl 作为对照与降级备选（详见 §3.4、§6）。

| 问题 | 结论 |
| --- | --- |
| Chromium 能解决 iOS IP 直连 + SNI 吗？ | **能，而且是语义最正确的做法**。Chromium 用自己的 socket + BoringSSL，**不受 iOS ATS 限制**（iOS 17 起 ATS 默认禁止连接裸 IP 的问题不存在）；把"域名→IP"交给 Chromium 的解析层后，TLS 握手仍以**域名**作 SNI、以域名校验证书，不需要"信任任意证书"这种不安全写法。 |
| 现成能力够用吗？ | 引擎级 `HostResolverRules`（`MAP host ip`）开箱即用，但**不是按请求、运行时不可改**；要达到 SSURLSession 那种"每个请求指定 IP"的体验，需要给 Cronet **打一个小补丁**（可运行时更新映射或注入外部 DNS 回调，见 §3.4）。 |
| SSURLSession 能否替代？ | 可作为 **iOS 短期方案 / 对照组**，但不满足全平台目标：只支持 Swift、只支持 Apple 平台；基于 swift-corelibs-foundation，`URLAuthenticationChallenge` 等未实现 → **无法做证书锁定（SSL pinning）**；底层 curl 用 Secure Transport（Apple 已弃用），无 HTTP/3。 |

| 问题 | 结论 |
| --- | --- |
| 要编译的是整个 chromium 吗？ | **不是**。只需要 Chromium 的网络栈子集 **Cronet**（`//components/cronet`），它是 Google 官方为 Android / iOS 提供的、可嵌入 App 的 Chromium 网络库（HTTP/2、HTTP/3(QUIC)、Brotli、BoringSSL）。 |
| Android 需要自己编吗？ | P0 验证阶段**不需要**：Google Maven 官方发布 `org.chromium.net:cronet-embedded` / `cronet-api` / `cronet-fallback`，可直接用 `HostResolverRules` 验证 IP 直连。正式版因需要 IP 直连补丁（运行时更新映射），**需要自编**，与 iOS 共用同一套补丁。 |
| iOS 需要自己编吗？ | **无法从当前源码构建**（v3 更正）。官方存储桶 `gs://chromium-cronet/ios/` 只到 M108，最后一个完整 Release 稳定版是 **107.0.5304.114**（2022-11）；M108 起 Chromium 删除了 iOS 版 Cronet。验证可直接用 107（本仓库已打包为 XCFramework 并接入 SPM，见 [cronet-ios.md](cronet-ios.md)）；要用更新版本，只能自己移植并维护 iOS 封装层。社区包装（akshetpandey/Cronet.framework 已标注 Deprecated，fuziki/cronet-xcframework 停在 104）也都停更了。 |
| 编好的库能直接放进本仓库 git 里吗？ | **（v4 更新：按需求已放进 git，见 [cross-platform-feasibility.md](cross-platform-feasibility.md) 和 `Binaries/`；下面是当初的建议，规模变大后仍然适用。）** 不建议放进 git 树。GitHub 单文件 >100 MB 拒收、>50 MB 警告，且 SPM 会克隆整个仓库历史，二进制入库会让每个使用者都下载全部历史版本。**推荐放在本仓库的 GitHub Releases 附件里**（单文件上限 2 GB，不计入仓库体积），由 `Package.swift` 的 `binaryTarget(url:checksum:)` 和 Maven 元数据指向它。 |
| 需要单独的"镜像仓库"吗？ | **不需要镜像 Chromium 源码**（体积远超 GitHub 限制）。只在本仓库保存：Chromium 版本号锁定 + 补丁 + 构建脚本。Android 的 Maven 仓库可用**本仓库的 `gh-pages` 分支**（静态 Maven 布局）或 Maven Central 承载，也无需额外仓库。 |
| SPM / Gradle 能否都在本仓库支持？ | **可以**。`Package.swift` 必须放在仓库根目录；Gradle 侧发布 AAR 到 Maven（Maven Central / gh-pages 静态仓库 / JitPack 三选一，见 §5.3）。 |
| RN / Flutter？ | 以"组件/插件"形式放在 `packages/` 下：RN 用 TurboModule + 替换 RN 底层网络层；Flutter 用 plugin（Android 可直接复用官方 `cronet_http`，iOS 需走 Cronet 的 C API + FFI 或 ObjC 桥）。 |
| 小程序？ | **无法使用 Cronet / 任何原生库**。小程序只能通过宿主提供的 `wx.request` 等 API 联网，WebAssembly 也拿不到 socket。只能提供**同名 API 的 JS 适配层**，保证上层业务代码一致。 |
| 最大的难点 | ① Chromium 构建环境（磁盘 100 GB+、数小时编译、iOS 必须 macOS）；② CI 无法用 GitHub 免费 runner；③ IP 直连（HTTPDNS）的动态映射需要给 Chromium 打补丁并随版本持续 rebase；④ iOS 静态库方案下 BoringSSL 符号冲突；⑤ CYLWeb 若基于 WKWebView，WebView 自身的流量**无法**直接走 Cronet。 |

---

## 1. 背景与现状

### 1.1 本仓库现状

- 当前 `CYLCURLNetworking` 是 iOS ObjC 库，基于 **libcurl 7.45.0**（2015 年版本）：
  - `CYLCURLNetworking/ThirdParty/libcurl/libcurl.a` 为 fat 静态库，架构 `i386 / armv7 / armv7s / x86_64 / arm64`，约 6 MB。
  - **没有 arm64 模拟器切片**，Apple Silicon Mac 上模拟器无法链接；也不是 XCFramework，无法直接用于 SPM `binaryTarget`。
  - 另依赖 `AlicloudHttpDNS.framework`、`AlicloudUtils.framework`、`UTDID.framework`（同样是老式 fat framework）。
- 对外 API：`CYLCURLNetworking`（GET/POST/PUT/DELETE + 缓存策略）、`LCCurlObject`（含 `IPs` 字段，用于把 HTTPDNS 解析结果直接喂给 curl）。
- 目前无 `Package.swift`、无 `podspec`、无 Android 代码。

> 即使不引入 Chromium，现有 libcurl 也需要升级（7.45.0 有大量已公开 CVE）并改造为 XCFramework 才能支持 SPM。

### 1.2 为什么考虑 Chromium 网络栈

- 与 Chrome 同源的 HTTP/2、**HTTP/3 / QUIC**、连接迁移、Brotli、0-RTT、现代 TLS（BoringSSL）。
- 双端（Android/iOS）同一套协议实现，行为一致，便于 CYLWeb 做统一的网络质量优化与诊断（NetLog）。
- Google 持续维护，安全修复跟随 Chrome 发布节奏（约每 4 周一个 milestone）。

---

## 2. Cronet 是什么、能产出什么

Cronet 位于 Chromium 源码 `components/cronet/`，提供三套接口：

| 平台 | 接口 | 主要构建产物 | 说明 |
| --- | --- | --- | --- |
| Android | Java API（`org.chromium.net.CronetEngine` / `UrlRequest`） | `cronet_api.jar`、`cronet_impl_*.jar`、`libcronet.<ver>.so`（每 ABI 一个） | 官方 Maven 发布；可再包装为 AAR |
| iOS | ObjC API（`Cronet` 类），并可**注入 `NSURLSession`**（`+[Cronet installIntoSessionConfiguration:]`）或注册 `NSURLProtocol` | `Cronet.framework`（动态 framework） | 需自编；可再打成 XCFramework |
| 通用 | **C API**（`components/cronet/native`，头文件 `cronet_c.h`，`Cronet_EngineParams` / `Cronet_UrlRequest`…） | `libcronet.so` / 动态库 | 跨平台统一 ABI，适合给 Flutter FFI、RN JSI、C++ 共享层使用 **v3 更正：`main` 上已删除，最后可用版本同样是 M107/M108** |

关键构建入口（以实际 Chromium 版本为准【待核实】）：

```bash
# 获取源码（需 depot_tools）
fetch --nohooks --no-history chromium     # Android 在 Linux 上；iOS 用 `fetch ios`（macOS）
# .gclient 中设置 target_os = ["android"] 或 ["ios"]
gclient sync --no-history -D
# Cronet 自带的包装脚本
components/cronet/tools/cr_cronet.py gn --release          # 生成 out/Release 等目录
ninja -C out/Release cronet_package                       # Android: cronet_package_android 产出 .so/.jar
# iOS: 需要 target_os="ios"，产出 Cronet.framework（分别编 arm64 真机 / arm64+x86_64 模拟器）
```

---

## 3. 难点清单（按严重程度）

### 3.1 构建环境极重（最大难点）

| 项 | 量级 | 备注 |
| --- | --- | --- |
| 源码 + 依赖（`--no-history`） | 约 40–60 GB；含 Android/iOS 工具链后 **100 GB+** | 【待实测】 |
| 单次 Cronet Release 构建 | 8 核机器数小时；32 核以上约 1 小时级 | 只编 cronet 目标比完整 Chrome 少很多，【待实测】 |
| 主机限制 | **Android 只能在 Linux 构建；iOS 只能在 macOS（Xcode）构建** | 两套机器 |
| Chromium 版本节奏 | 每 ~4 周一个 Stable milestone | 建议锁定 Stable，按季度升级；安全漏洞时临时升级 |

**CI 影响**：GitHub 免费 hosted runner 只有十几 GB 可用磁盘、2–4 核，**无法完成 Chromium 构建**。可选：
1. 自托管 runner（推荐）：一台 Linux（≥16 核 / 64 GB 内存 / 300 GB SSD）+ 一台 Apple Silicon Mac（≥1 TB 磁盘）。
2. GitHub Larger runners（付费）【待核实价格与磁盘】。
3. 本地手动构建 + 脚本化上传 Release（最初期可接受）。

### 3.2 iOS：只能动态 framework 更稳，静态库风险高

- Cronet 官方 iOS 产物是**动态** `Cronet.framework`。动态库隐藏了内部的 BoringSSL、protobuf、abseil 等符号。
- 如果强行做**静态库**：
  - 需要把上百个 `.a` 合并（或改 GN 配置出 `static_library` / `cronet_static` 类目标【待核实】），体积巨大；
  - **BoringSSL / OpenSSL 符号冲突**：App 若同时集成 gRPC、Firebase、其他含 BoringSSL/OpenSSL 的 SDK（包括现在的 libcurl 若链接 OpenSSL），静态链接时极易重复符号或静默链接到错误实现。
  - 需额外处理 `-ObjC`、C++ 标准库（Chromium 使用自带 libc++，与系统 libc++ 混用存在 ODR 风险）。
- **建议：iOS 只提供动态 XCFramework**；"静态库"诉求如果来自"不想多一个动态库"，可接受的折中是 mergeable library（Xcode 15+）【待核实适用性】。
- 最低系统版本随 Chromium 提高（见 `build/config/ios/ios_sdk.gni` 的 deployment target），可能高于 CYLWeb 现有最低版本【待核实】。
- App Store：包含 BoringSSL 属于加密功能，需在出口合规（`ITSAppUsesNonExemptEncryption`）上做相应声明。

### 3.3 Android：官方已有，但定制要自编

- 直接依赖：`implementation("org.chromium.net:cronet-embedded:<ver>")`（自带 .so，每 ABI 约数 MB【待实测】），或 `com.google.android.gms:play-services-cronet`（不增包体，但依赖 GMS，**国内大部分设备不可用**，故国内应选 embedded）。
- 自编场景：需要 HTTPDNS 钩子、裁剪 ABI/功能、修 bug 时。产出 `.so` + jar 后需自行组装 AAR 并发布。
- `.so` 天然隐藏符号，Android 侧符号冲突风险小于 iOS 静态库。
- minSdk 随 Chromium 版本上调【待核实当前要求】。

### 3.4 IP 直连（HTTPDNS）+ SNI —— 本项目的核心难点

#### 3.4.1 问题背景（参考附件《iOS 实现 IP 直连的几种方案》，掘金 2023-12）

- 目的：防域名劫持/封禁。Android 的 OkHttp 可以直接注入 `Dns` 接口；**iOS 的 URLSession 没有提供自定义解析的入口**。
- 业界在 iOS 上的几种做法及问题：

| 方案 | 做法 | 问题 |
| --- | --- | --- |
| ① URL 中把 host 换成 IP + 信任证书 | `https://<ip>/…`，在 `didReceiveChallenge` 里无条件信任 | URLSession **只拿 URL 的 host 做 SNI**，忽略 `Host` 头 → SNI 场景（CDN/云服务器一 IP 多证书）握手直接失败（-1200，甚至不走 challenge 回调）；**iOS 17 起 ATS 默认禁止连接 IP 地址**，只能开 `NSAllowsArbitraryLoads`；无条件信任证书本身就是安全漏洞 |
| ② CFNetwork（`CFReadStreamCreateForHTTPRequest` + `kCFStreamSSLPeerName`） | 手动指定 SNI | API 已弃用、极底层，并发/重定向/代理/证书/缓存都要自己写；腾讯 HTTPDNS SDK 内含闭源实现 |
| ③ 直接用 libcurl（`CURLOPT_RESOLVE` / `CURLOPT_CONNECT_TO`） | curl 自己解析与握手 | C API，需自行封装（**本仓库现状**，基于 curl 7.45.0） |
| ④ SSURLSession（封装的 curl，见 §3.4.3） | URLSession 同名 API + 请求头 `resolve` / `connectTo` | Swift-only、功能缺失、无 SSL pinning |
| ⑤ **Chromium / Cronet**（附件评论区：今日头条客户端的做法） | Chromium 解析层映射 host→IP | 构建重、iOS 需自编；按请求映射需补丁（本节下文） |
| ⑥ 阿里云 EMASCurl（`aliyun/alicloud-ios-sdk-emascurl`） | 阿里云官方的 curl + NSURLProtocol 方案，配合其 HTTPDNS | 只覆盖 iOS；可作为 curl 降级后端的参考实现【待评估】 |

#### 3.4.2 Chromium 方案的技术点

**为什么语义正确**：Chromium 的请求链路是 `URLRequest → HttpStreamFactory → HostResolver → socket → SSLClientSocket(BoringSSL)`。只要在 `HostResolver` 层把域名解析成 HTTPDNS 给的 IP，后续 TLS 的 SNI 与证书校验仍然使用**原始域名**，等价于 curl 的 `--resolve`，且：
- 不经过 CFNetwork/URLSession → **ATS 规则不适用**，iOS 17 的 IP 限制无影响【待实测确认审核与运行时均无问题】；
- 证书校验在 iOS 上走系统 `SecTrust`（`CertVerifyProcIOS`），在 Android 走系统信任库，安全性与系统一致；
- HTTP/2 连接复用、QUIC 的 Alt-Svc 都按域名维度工作，不会因为 IP 直连而失效。

**实现方式（由易到难）**：

| 方式 | 改 Chromium？ | 粒度 | 说明 |
| --- | --- | --- | --- |
| A. 实验参数 `HostResolverRules`：`{"HostResolverRules":{"host_resolver_rules":"MAP api.example.com 1.2.3.4"}}` | 否 | **引擎级**、创建时固定 | 最快验证 SNI/证书/ATS 行为；IP 变化需重建 `CronetEngine`（丢连接池），只适合 P0 验证 |
| B. 补丁：让 `MappedHostResolver` 的规则可在运行时增删，并在 Java / ObjC / C API 暴露 `setHostResolverRules()` / `mapHost(host, ips)` | 是（小，约百行级） | 引擎级、可动态更新 | **推荐的第一版**。HTTPDNS 结果刷新时更新映射；补丁面小、rebase 成本低 |
| C. 补丁：在 Cronet 引擎上注册外部 DNS 回调（`HostResolver` 自定义实现，异步回调到宿主 HTTPDNS SDK） | 是（中） | 每次解析回调 | 与 OkHttp `Dns` 接口体验一致；需处理线程切换、超时、回退到系统 DNS |
| D. 补丁：按请求指定 IP（`UrlRequest.Builder` 增加 `setResolvedAddresses()`） | 是（大） | 按请求 | 与 SSURLSession 的 `resolve` 头一致，但与连接池/QUIC 会话复用冲突，不推荐 |

**需重点验证的风险**：
- 证书锁定：Android Cronet 提供 `addPublicKeyPins`；iOS Cronet 提供 `+addPublicKeyPinsForHost:pinHashes:includeSubdomains:expirationDate:error:`（已在 107 头文件中确认），两端都无需补丁。
- **iOS 实测（2026-12-15）**：Cronet 107 上方式 A 的实验参数不生效，只有 `setHostResolverRulesForTesting:` 有效（[cronet-ios.md](cronet-ios.md)）。Android 上方式 A 有效。
- **iOS 已有运行时映射接口**：iOS Cronet 头文件中有 `+[Cronet setHostResolverRulesForTesting:]`，注释写明在 `start` 之后调用，可以在运行时替换映射规则，相当于不打补丁就实现了方式 B。但它带 `ForTesting` 后缀，不属于稳定 API，升级 Chromium 时要确认还在；Android / C 接口上没有对应接口，仍需补丁。用法见 [cronet-ios.md](cronet-ios.md)。
- 附件评论提到"Chromium iOS 不再维护、注入 URLSession 后部分 delegate（如下载进度）不回调"：这是 **`+[Cronet installIntoSessionConfiguration:]` 走 NSURLProtocol 桥接**的已知局限。建议 iOS 侧**直接调用 Cronet 的 ObjC/C API**（`bidirectional_stream` 或 C API 的 `Cronet_UrlRequest`），由本仓库的封装层自行实现进度回调，不依赖 NSURLSession 桥接【待实测】。
- HTTPDNS SDK 本身（阿里云/腾讯）是各自平台的原生 SDK，补丁只负责"接收 IP"，不内置 HTTPDNS 服务；IP 获取失败时回退 Chromium 自身 DNS。

#### 3.4.3 SSURLSession 调研（https://github.com/zhtut/SSURLSession）

基于本次拉取的源码（主分支最新提交 2025-08-06）：

| 项 | 情况 |
| --- | --- |
| 来源 | 用 `update.py` 从 `swiftlang/swift-corelibs-foundation` 的 `Sources/FoundationNetworking` 拷出 `URLSession`、`URLCache`、`URLProtocol` 等源码并做文本替换，形成独立的 `SSURLSession.URLSession` |
| IP 直连 | 在 `HTTPURLProtocol.swift` 中读取请求头 `resolve`（`host:443:ip`）/ `connectTo`（`host:443:ip:443`），映射到 curl 的 `CURLOPT_RESOLVE` / `CURLOPT_CONNECT_TO`，并在发送前移除这两个头；SNI 正确 |
| 依赖链 | `SSURLSession` → `zhtut/CFURLSessionInterface`（0.2.0，最后提交 2023-12）→ `zhtut/curl`（8.0.1 pin，tag 最高 8.5.0，最后提交 2024-01） |
| curl 二进制 | `zhtut/curl` 把 **`curl.xcframework` 直接提交在 git 仓库里**，`Package.swift` 用 `binaryTarget(path:)` —— 正是 §5 中不建议的"二进制入 git"做法的实例 |
| TLS | curl 以 `--with-secure-transport` 编译（Apple Secure Transport，已被 Apple 弃用；curl 上游已计划/已移除对 Secure Transport 的支持【待核实具体版本】）；含 nghttp2（HTTP/2），**无 HTTP/3** |
| 平台 / 语言 | 仅 Apple（podspec：iOS 11 / macOS 10.13）；**仅 Swift**，ObjC 不能直接使用（`URLSession` 等是纯 Swift 类型） |
| 功能缺失 | 继承自 swift-corelibs-foundation：`URLAuthenticationChallenge`、`URLProtectionSpace`、`URLCredentialStorage` 未实现 → **收不到证书挑战，无法做 SSL pinning**；作者自述"商用不够" |
| 体积 | 源码约 600 KB；curl.xcframework 另计 |
| 许可 | MIT（上游 swift-corelibs-foundation 为 Apache-2.0） |

**结论**：SSURLSession 证明了"URLSession 同名 API + curl resolve"在 iOS 上可行，可作为：
1. **P0 期间的对照组**（与 Cronet 方案对比成功率、耗时、包体）；
2. Cronet 未就绪前 iOS 的**临时降级方案**（需自行 fork 升级 curl、改用 BoringSSL/OpenSSL 并补上证书校验回调）。

但它**不能**满足"全平台 + ObjC 可用 + 证书锁定 + HTTP/3"的目标，不作为主线。其 `update.py` "脚本化同步上游 + 打补丁"的维护模式值得借鉴到 Chromium 补丁管理上（§5.1 `chromium/patches/`）。

#### 3.4.4 与本仓库现有实现的映射

现有 `LCCurlObject.IPs` + 阿里云 HTTPDNS 的能力，迁移到 Cronet 后由封装层负责：HTTPDNS SDK 取 IP → 调用补丁暴露的 `mapHost()` → 正常按域名发请求。对上层（CYLWeb）API 不变。

### 3.5 CYLWeb 若是 WebView 容器 —— 注意流量覆盖范围

- **iOS WKWebView** 的网络请求在独立进程，`NSURLProtocol` / 注入 `NSURLSession` **都拦截不到**；只能通过 `WKURLSchemeHandler` 处理**自定义 scheme**（不能接管 http/https），或改造为离线包/代理。→ Cronet 只能覆盖 Native 发起的请求（接口、预加载、资源下载）。
- **Android WebView** 的 `shouldInterceptRequest` 可接管 GET，但拿不到 POST body，需要 JS 注入配合。
- 因此"Cronet 加速 CYLWeb"的收益需要先明确：是 Native API 请求、离线包/资源预取，还是网页本身？

### 3.6 License 与合规

- Chromium 为 BSD-3，Cronet 依赖数十个 third_party（BoringSSL、zlib、brotli、protobuf、icu 等）。分发二进制时需附带聚合的 `LICENSE`（可用 Chromium 的 `tools/licenses/licenses.py` 生成）。

---

## 4. 各端集成形态

| 端 | 形态 | 底层 | 说明 |
| --- | --- | --- | --- |
| iOS 原生 | SPM（主）+ CocoaPods（可选） | `Cronet.xcframework`（binaryTarget） + `CYLNetworking` ObjC/Swift 封装层（源码 target） | 封装层保持现有 `CYLCURLNetworking` 风格 API，可做 curl / Cronet 双后端切换 |
| Android 原生 | Gradle（Maven 坐标） | `cronet-embedded`（官方）或自编 AAR + Kotlin 封装层 | 封装层 API 与 iOS 对齐 |
| React Native | npm 包（`packages/react-native`） | 复用上面两端原生库 | 方案 A：TurboModule 暴露 `request()`；方案 B：替换 RN 默认网络层，使 `fetch`/XHR 透明走 Cronet——Android 通过 `OkHttpClientProvider` + Google 的 `cronet-transport-for-okhttp` 拦截器，iOS 通过自定义 `RCTHTTPRequestHandler` 并把 Cronet 注入 `NSURLSessionConfiguration` |
| Flutter | Flutter plugin（`packages/flutter`） | Android 可直接复用 dart-lang 官方 `cronet_http`；iOS 需自建：ObjC 桥或 Cronet C API + `dart:ffi` | 对外实现 `package:http` 的 `Client` 接口，业务无感切换 |
| 小程序 | npm 包（`packages/miniprogram`），纯 JS | `wx.request` / `my.request` 等 | **无法用 Chromium**；只做同名 API 适配、统一错误码、重试/缓存策略 |
| Web/H5（如需要） | npm 包 | `fetch` | 同上，仅 API 对齐 |

---

## 5. 仓库与分发方案（核心问题：能不能都放本仓库）

### 5.1 建议目录结构

```
CYLCURLNetworking/                 # 本仓库（建议后续改名或保留，对外品牌可叫 CYLNetworking）
├── Package.swift                  # SPM 清单，必须在根目录
├── CYLCURLNetworking.podspec      # 可选
├── settings.gradle.kts            # 让 JitPack / 源码依赖可用（可选）
├── chromium/
│   ├── VERSION                    # 锁定的 Chromium 版本号，如 1xx.0.xxxx.xx
│   ├── patches/                   # 对 Cronet 的补丁（HTTPDNS 钩子等）
│   └── build/                     # build_android.sh / build_ios.sh / make_xcframework.sh / gen_licenses.sh
├── ios/Sources/CYLNetworking/     # ObjC/Swift 封装层（源码，进 SPM）
├── android/cylnetworking/         # Kotlin 封装层（AAR 模块）
├── packages/
│   ├── react-native/
│   ├── flutter/
│   └── miniprogram/
├── docs/
└── .github/workflows/             # 打 tag → （自托管 runner）构建 → 上传 Release → 更新 checksum/Maven 元数据
```

### 5.2 iOS：SPM + GitHub Releases

```swift
// Package.swift（示意）
// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "CYLNetworking",
    platforms: [.iOS(.v15)],               // 以 Chromium 要求为准
    products: [
        .library(name: "CYLNetworking", targets: ["CYLNetworking"]),
    ],
    targets: [
        .binaryTarget(
            name: "Cronet",
            url: "https://github.com/ChenYilong/CYLCURLNetworking/releases/download/<ver>/Cronet.xcframework.zip",
            checksum: "<swift package compute-checksum 的结果>"
        ),
        .target(
            name: "CYLNetworking",
            dependencies: ["Cronet"],
            path: "ios/Sources/CYLNetworking"
        ),
    ]
)
```

要点：
- `binaryTarget` 只接受 **XCFramework 的 zip**，需包含 `ios-arm64` 与 `ios-arm64_x86_64-simulator` 两个切片。
- 发布顺序：先上传 Release 附件 → 计算 checksum → 提交 `Package.swift` → 打 tag。（CI 中自动化，避免 checksum 与 tag 不一致。）
- SPM 依赖解析会 `git clone` 整个仓库，所以**二进制绝不进 git 历史**，这点直接决定了"放 Release 而不是放仓库文件"。
- 若仓库为私有，SPM 下载 Release 附件需要 `~/.netrc` 认证；建议本仓库保持公开。

### 5.3 Android：Gradle / Maven 三选一

| 方案 | 使用方写法 | 优点 | 缺点 |
| --- | --- | --- | --- |
| **A. Maven Central**（推荐长期） | `mavenCentral()` + `io.github.chenyilong:cylnetworking:<ver>` | 无需配置仓库、无需认证、CDN 稳定、国内有镜像 | 需注册 Sonatype Central Portal、GPG 签名；发布不可撤回 |
| **B. 本仓库 `gh-pages` 分支作静态 Maven 仓库** | `maven { url = uri("https://chenyilong.github.io/CYLCURLNetworking/maven") }` | 无需另建仓库、零成本、完全自主 | GitHub Pages 有站点 1 GB / 单文件 100 MB / 带宽软限制【待核实】；国内访问 github.io 不稳定；AAR 进了 gh-pages 分支的 git 历史（但与主分支隔离，SPM 默认不拉该分支内容——SPM 克隆仍会下载所有分支对象，需评估，或改为独立仓库） |
| C. JitPack | `maven("https://jitpack.io")` + `com.github.ChenYilong:CYLCURLNetworking:<tag>` | 与 GitHub tag 直接联动 | JitPack 构建机**无法编 Chromium**，只能让它下载预编译产物再打包（`jitpack.yml` 自定义脚本）；服务稳定性一般 |
| D. GitHub Packages | 需配置 token | 与仓库绑定 | **公开包也需要 token 才能拉取**，对使用方不友好，不推荐 |

> 关于 B 方案的补充：如果担心 `gh-pages` 中的二进制拖慢 SPM 克隆，就把 Maven 静态仓库放到一个**单独的 `CYLNetworking-maven` 仓库**——这就是"镜像仓库"唯一合理的用途：**存放 Maven 产物**，而不是镜像 Chromium 源码。
>
> 如果 Android 不需要定制 Cronet，那么本仓库只需发布**薄封装层 AAR**（几十 KB），Cronet 本体由使用方从 Google Maven 拉取，体积问题基本消失。

### 5.4 RN / Flutter / 小程序的分发

- RN：发布 npm（`@cyl/networking-react-native` 之类），`podspec` 和 `build.gradle` 分别依赖上面的 iOS 二进制与 Android Maven 坐标。也支持 `"dependencies": {"…": "github:ChenYilong/CYLCURLNetworking#<tag>"}` 但 npm 不支持子目录，需用 `workspaces` 或单独发布。
- Flutter：pub.dev 发布，或 `git: { url: ..., path: packages/flutter, ref: <tag> }`（Flutter 支持 git 子目录依赖）。
- 小程序：npm 发布，开发者工具"构建 npm"。

### 5.5 "全部放本仓库"可行性小结

| 内容 | 放在哪 | 是否可行 |
| --- | --- | --- |
| 封装层源码（iOS/Android/RN/Flutter/小程序） | 本仓库 git | ✅ |
| Chromium 版本锁定、补丁、构建脚本 | 本仓库 git | ✅ |
| Chromium 源码镜像 | 不存放 | ❌ 体积远超 GitHub 限制，也没必要 |
| `Cronet.xcframework.zip` | 本仓库 **Releases 附件** | ✅（推荐） |
| Android AAR / .so | Maven Central，或本仓库 Releases + 静态 Maven（gh-pages / 独立 maven 仓库） | ✅ |
| 预编译二进制直接 commit 进主分支 | — | ⚠️ 技术上 <100 MB 可提交，但 SPM/克隆成本随版本线性增长，**不推荐**；Git LFS 对 SPM 支持差、且有流量配额 |

---

## 6. 备选方案对比

| 方案 | IP 直连 + SNI | 证书锁定 | HTTP/3 | 平台覆盖 | 包体增量 | 构建/维护成本 | 结论 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| **Cronet / Chromium** | ✅ 解析层映射（iOS 107 有运行时接口；Android 需小补丁） | ✅ 两端都有接口 | ✅ | **官方只剩 Android**；iOS 停在 M107，C API（桌面 / Flutter FFI）同样已删除 | iOS 动态库真机切片约 5.8 MB；Android 每 ABI 数 MB【待实测】 | Android 中；iOS 极高（需自维护分叉） | Android 采用；iOS 见验证文档 |
| SSURLSession（curl + swift-corelibs URLSession） | ✅ 请求头 `resolve`/`connectTo` | ❌ challenge 未实现 | ❌ | 仅 Apple、仅 Swift | curl 数 MB | 中（依赖个人维护的 3 个仓库） | iOS 对照组 / 临时降级 |
| 升级本仓库 libcurl 8.x（+BoringSSL、nghttp2、可选 ngtcp2） | ✅ `CURLOPT_RESOLVE` | ✅ 可自实现 | 实验性 | 全平台（C） | 2–5 MB | 中（普通交叉编译，免费 CI 可承担） | 降级后端 / 过渡期方案 |
| 替换 host + 信任证书（URLSession） | ❌ SNI 失败；iOS 17 ATS 限制 | ❌ | — | iOS | 0 | 低 | **不采用**（不安全） |
| CFNetwork + `kCFStreamSSLPeerName` | ✅ | 可 | ❌ | 仅 Apple | 0 | 高（全部自己实现，API 已弃用） | 不采用 |
| 平台原生 + 系统 DNS（URLSession / OkHttp `Dns`） | iOS ❌ / Android ✅ | ✅ | iOS ✅ / OkHttp ❌ | 各自 | 0 | 低 | 双端不一致，不满足 iOS 需求 |
| 七牛 HappyDNS 等 DNS 库 | 只负责**拿到 IP**，不解决 iOS 发请求时的 SNI | — | — | — | 小 | 低 | 可作为 IP 来源之一，需配合上面的网络库 |

结论（v3 更正）：**Android 用官方 Cronet；iOS 不再以 Cronet 为主线**，iOS 17+ 用 WebView 代理 / Network 框架，Native 请求用升级后的 curl 或系统网络栈，Cronet 107 仅作验证（见 [cronet-ios-cylwebviewcontroller-validation.md](cronet-ios-cylwebviewcontroller-validation.md)）。原结论为：主线 Cronet，全平台统一；保留 curl 后端（本仓库现有能力升级而来）作为 Cronet 初始化失败、或包体敏感场景的降级。封装层 API 设计成"后端可插拔"，CYLWeb 无感切换。

---

## 7. 实施路线（建议）

| 阶段 | 内容 | 产出 / 验收 |
| --- | --- | --- |
| P0 验证（1–2 周） | ① 自托管机器跑通 Android/iOS Cronet 构建，记录磁盘、时长、体积；② 用**未打补丁**的 Cronet + `HostResolverRules` 验证 IP 直连：SNI 站点（CDN 多证书）握手、iOS 17+ 不开 ATS 例外能否连通、证书校验是否按域名；③ 同场景跑 SSURLSession 作对照 | 构建脚本 + 实测数据回填【待实测】项；IP 直连可行性结论 |
| P1 补丁 + 分发骨架（2–3 周） | 实现 §3.4.2 方式 B 补丁（运行时 `mapHost`，含 Java/ObjC/C API）；`chromium/patches/` + 构建脚本；根目录 `Package.swift`（binaryTarget 指向 Release）、Android AAR 发布、Release CI | CYLWeb 能通过 SPM / Gradle 拉取打过补丁的 Cronet |
| P2 统一 API + HTTPDNS 接入（2–3 周） | iOS/Android 封装层 API 对齐（保留现有 `CYLCURLNetworking` 风格），接入阿里云 HTTPDNS → `mapHost`；证书锁定、进度回调、NetLog | 原生 Demo，IP 直连全链路打通 |
| P3 全平台组件（3–4 周） | RN（TurboModule + 替换 fetch 底层）、Flutter plugin（Android 复用 cronet；iOS 走 C API + FFI）、桌面端（C API 动态库，按需）、小程序 JS 适配层 | 各端 Demo |
| P4 运维 | Chromium 版本季度升级、补丁 rebase、安全通告跟进、License 自动生成；curl 降级后端维护 | 升级 Runbook |

---

## 8. 待决问题

1. CYLWeb 中需要被 Cronet 覆盖的流量具体是哪些（Native 接口 / 资源预取 / WebView 本身）？这决定了收益上限（见 §3.5）。
2. IP 直连粒度：引擎级动态映射（§3.4.2 方式 B，补丁小）是否足够，还是必须做到按请求指定 IP（方式 D，补丁大且与连接复用冲突）？
3. iOS 是否强制要求"静态库"？原因是什么（包体、启动速度、审核）？
4. 包体预算：iOS / Android 各允许增加多少 MB？
5. 是否接受依赖 Google Maven（Android 官方 Cronet），还是所有产物必须自托管？
6. 自托管构建机由谁提供与维护？
7. 是否需要支持 HarmonyOS NEXT（Chromium 社区有 OHOS 移植，但非官方）？
8. 本仓库是否保持公开（影响 SPM 下载 Release 附件是否需要认证）？

---

## 附录 A：参考

- Chromium Cronet 源码与文档：`components/cronet/README.md`、`components/cronet/android/`、`components/cronet/ios/`、`components/cronet/native/`
- Android 开发者文档：Cronet（developer.android.com/develop/connectivity/cronet）
- Google `cronet-transport-for-okhttp`（OkHttp 接入 Cronet）
- dart-lang `http` 仓库下的 `cronet_http` / `cupertino_http`
- Swift Package Manager：Distributing binary frameworks as Swift packages
- GitHub 文档：About large files on GitHub、About releases、GitHub Pages limits
- Sonatype Central Portal（Maven Central 发布）
- ttz，《iOS 实现 IP 直连的几种方案》，掘金，2023-12-13（本次附件）
- zhtut/SSURLSession、zhtut/CFURLSessionInterface、zhtut/curl（GitHub）
- swiftlang/swift-corelibs-foundation：`Docs/Status.md`（FoundationNetworking 实现状态）
- Apple：iOS 17 Release Notes（ATS 默认禁止连接 IP 地址）、`NSAllowsLocalNetworking` / `NSExceptionDomains` 文档

## 附：社区文章里的版本与本仓库版本对比（2026-12-15 核对）

文章《iOS 集成 Cronet 方法和测试过程》（AndyLi，2023-09-01，<https://juejin.cn/post/7273690775178493952>）写道：浏览版本记录，最新的版本是 2023.6.8 编译的 **116.0.5820.0**；实际下载使用的是 2023.6.16 编译的 114.0.5735.140。

**结论：本仓库正在使用的 107.0.5304.114 比 116.0.5820.0 低（主版本差 9），不是更高。**

| 版本 | 与本仓库版本相比 | 2026-12-15 在公开桶 `gs://chromium-cronet/ios/` 中 |
| --- | --- | --- |
| 116.0.5820.0（文章称最新） | 高 | 不存在（HTTP 404） |
| 114.0.5735.140（文章实际使用） | 高 | 不存在（HTTP 404） |
| 108.0.5325.0 | 高（版本号最大，但为 2022-09 的主干快照） | 有二进制 |
| **107.0.5304.114（本仓库）** | — | 有二进制，2022-11-11 生成，最新的稳定版构建 |

因此“本仓库用的是最新版本”只在**今天还能从该桶下载到的稳定版**范围内成立。当时 116 目录里是否有可用的二进制无法核实：文章评论区有读者说 116 的链接进去是空文件夹，能看到的最新版本是 108.x。如果手头有 114 或 116 的 `Release-iphoneos`、`Release-iphonesimulator`、`Release-m1simulator` 产物，可以放到同样的目录结构里，用 `scripts/cronet-ios/package_prebuilt.py` 的打包步骤替换（脚本目前从公开桶下载，需要先改下载来源）。

复查命令：`scripts/cronet-ios/list_versions.py --last 15`。

## 附：`SagerNet/cronet-go` 能不能用（2026-12-15 实测）

仓库：<https://github.com/SagerNet/cronet-go>（naiveproxy 的 Go 绑定，`go` / `go_dev` 分支带预编译静态库）。

**结论：技术上能用，但不建议把它的预编译库直接放进本仓库；改为从同一份源码自行编译。**

| 项 | 实测结果 |
| --- | --- |
| iOS 切片 | `ios_arm64`、`ios_arm64_simulator`、`ios_amd64_simulator`，静态库 `libcronet.a` 约 46 MB |
| 版本 | `go`、`go_dev` 分支均为 **154.0.8037.49**（源码 `SagerNet/naiveproxy` 提交 `7078e4ca`） |
| 接口 | 只有 C API（`Cronet_Engine_*` 等），**没有** Objective-C 的 `Cronet` 类；`experimental_options` 可设置 |
| 最低系统 | iOS 15.0（本仓库 `Package.swift` 现为 iOS 12） |
| 链接 | ❌ 直接链接失败：缺 `base::MessagePumpKqueue::InitializeFeatures()`。补一个同名空实现后链接通过 |
| 运行 | 未测（没有运行第三方二进制） |
| 许可证 | 仓库是 **GPL-3.0**，`lib/` 下没有单独的许可声明；源码 `naiveproxy` 是 BSD |
| 用法 | 面向 Go（cgo / gomobile）；Swift 要自己通过 C 头文件调用，头文件需先包含 `stdbool.h` |

链接失败的原因（源码里确认）：Cronet 的 iOS 构建编译的是 `message_pump_io_ios.cc`，不编译 `message_pump_kqueue.cc`（`base/BUILD.gn`），
但 `base/features.cc` 仍然调用 `MessagePumpKqueue::InitializeFeatures()`。

换用它或自编的 154 都需要改封装层：`CYLCronet` 用 C API 重写；域名映射改为启动参数 `experimental_options` 里的
`HostResolverRules`（运行时改映射要重建引擎）；`install(into:)` 接管 `URLSession` 没有现成对应实现。

## 附：升级到 154 的结果（2026-12-15）

采用上面的结论：从 `SagerNet/naiveproxy` 提交 `7078e4ca` 自行编译 `154.0.8037.49`，替换 107。用法与限制见
[cronet-ios.md](cronet-ios.md)，本附录之前关于 iOS 107 的内容是升级前的记录。

- 链接缺陷按源码修正（`base/features.cc`），没有用空实现顶替。
- 静态库打成只导出 `Cronet_*` 的动态 framework，约 20 MB（原 107 目录约 21 MB）。
- `HostResolverRules` 启动参数在 154 上生效（107 iOS 不生效）。
- C API 发送的 `User-Agent` 就是传入的值，不传则没有这个头；封装层默认发 `Cronet/<版本>`。
