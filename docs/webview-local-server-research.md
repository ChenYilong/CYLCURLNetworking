# WebView 本地 Server / 本地代理 调研（iOS WKWebView + Android WebView）

日期：2026-12-14。相关文档：[chromium-cronet-research.md](chromium-cronet-research.md)（Cronet 总体调研）、[cross-platform-feasibility.md](cross-platform-feasibility.md)（全平台可行性）、CYLWebViewController 的 `docs/HTTPDNS-Network-Research.md`（PR #15 分支，iOS 17 `proxyConfigurations` 路线）。

调研对象：
- iOS：[Vapor](https://github.com/vapor/vapor)、GCDWebServer、Swifter、`WKURLSchemeHandler`，以及 Network.framework / SwiftNIO 自建。
- Android：NanoHTTPD、AndroidAsync、Jetpack `WebViewAssetLoader`，以及 `ProxyController` + 自建本地代理。
- 用户提供的两段方案说明（Android 一段，iOS 一段）也一并核对，见第 6 节。

证据等级：**[已核实]** 本次实际查过（git 仓库、Maven 元数据、Package.swift）；**[文档]** 按官方文档 / 广泛已知的 API 行为，本环境没有运行；**[推断]** 根据原理推出，需真机验证。

## 0. 结论

先分清"本地 Server"想解决哪一类问题。CYLWeb 有两类需求，答案不同：

| 需求 | 本地 HTTP Server（Vapor / GCDWebServer / NanoHTTPD…） | 推荐方案 |
| --- | --- | --- |
| **A. 离线包 / 本地静态资源**（跨域、绝对路径、离线可用） | 能做，但要管端口、后台保活、明文 HTTP 配置 | iOS `WKURLSchemeHandler`，Android `WebViewAssetLoader`（无端口）。前端强依赖 `http://localhost` 或大量本地音视频时，才用本地 HTTP Server |
| **B. 在线页面的 HTTPDNS / IP 直连**（本仓库和 CYLWebViewController 的主要目标） | **做不到**。普通 HTTP Server 只能服务发给它自己的请求，不能接管 WebView 访问 `https://真实域名` 的流量；要让它接管，只能改 URL（SNI/证书/Cookie 全错）或做 HTTPS 中间人（要装证书，不可行） | **本地 CONNECT 代理 + 系统代理设置**：iOS 17+ `proxyConfigurations`，Android `androidx.webkit.ProxyController`。代理只转发 TLS 字节，TLS 仍由 WebView 用真实域名完成，SNI 和证书校验都正确 |

所以对问题的直接回答：

- **iOS 能不能用 Vapor？** 技术上能在 iOS 上跑（Vapor 4 声明 iOS 13+ **[已核实]**），但**不推荐**：
  - 依赖二十多个 Swift 包（SwiftNIO、NIO-SSL、HTTP/2、async-http-client、swift-crypto、swift-certificates、console-kit…）**[已核实]**，包体积和编译时间都大，这些能力 App 内几乎用不上。
  - Vapor 5（目前 5.0.0-beta.6）的 `Package.swift` 在 main 上声明 `.iOS(.v27)` **[已核实]**，App 的最低系统版本跟不上。
  - 需求 A 有 `WKURLSchemeHandler`；需求 B 要的是 CONNECT 代理，不是 Web 框架。CONNECT 代理用系统自带的 Network.framework（`NWListener` + `NWConnection`）几百行就能写完，零依赖。如果团队偏好 SwiftNIO，直接用 `swift-nio`（Vapor 的底层），不要引入整个 Vapor。
- **Android 能不能用 NanoHTTPD / AndroidAsync？** 只适合需求 A 的"必须 localhost"场景；两者都已多年不更新（第 2 节）。需求 A 首选 `WebViewAssetLoader`；需求 B 用 `ProxyController` + 自建 CONNECT 代理。
- **双端统一架构**（第 4 节）：静态资源走 SchemeHandler / AssetLoader；WebView 在线流量走"本地 CONNECT 代理 + HTTPDNS"；原生 API 请求走 Cronet（本仓库 `CYLCronet`）。本地代理建议做进本仓库，作为 `CYLLocalProxy`，iOS / Android 各一份，Flutter / RN 复用。

## 1. iOS 候选

| 方案 | 形式 | 维护状态 **[已核实]** | 依赖 / 体积 | 适合需求 | 评价 |
| --- | --- | --- | --- | --- | --- |
| **`WKURLSchemeHandler`**（系统，iOS 11+） | `app://localhost/...` 自定义协议 | 系统 API | 无 | A | **A 的首选**。无端口、无 ATS 配置、不受前后台切换影响 |
| **iOS 17+ `proxyConfigurations` + 本地 CONNECT 代理** | WebView 访问真实 `https://域名`，经本机代理 | 系统 API | 代理用 Network.framework 自写，无依赖 | B | **B 的首选**。阿里云 HTTPDNS 文档推荐的路线（CYLWebViewController 调研已读）。属性挂在 `WKWebsiteDataStore` 还是 `WKWebViewConfiguration` 需对照苹果头文件（CYLWebViewController 调研 TODO 中已列）**[文档]** |
| Network.framework 自建 HTTP Server | `http://127.0.0.1:port` | 系统 API | 无 | A（必须 localhost 时） | 简单静态文件服务自己写也不难，但 Range、MIME、目录映射都要自己做 |
| GCDWebServer | `http://localhost:port` | 最新 3.5.4，最后提交 **2020-08-17**；README 仍是 Travis 徽章 | ObjC，小 | A | 功能最全（目录映射、Range、自动后台挂起），但已停更 6 年，用前要自己 fork 维护 |
| Swifter | `http://localhost:port` | 最新 tag 1.5.0-rc.1，最后提交 **2021-11-26** | 纯 Swift，小 | A | 同样停更 |
| SwiftNIO（`apple/swift-nio`） | 任意 | 活跃 | 中等（NIO 核心几个模块） | A、B | 写 CONNECT 代理或 HTTP Server 都可以，Apple 有 connect-proxy 示例；比 Network.framework 多一层依赖 |
| Vapor 4 / 5 | `http://localhost:port` | 4.122.4 / 5.0.0-beta.6，活跃 | 重：二十多个包；5.x 要求 iOS 27 | A | 服务端框架，放进 App 得不偿失，见第 0 节 |

### 1.1 iOS 本地 HTTP Server 的共同坑 **[文档]/[推断]**

- **后台挂起**：App 进后台约 30 秒内被挂起，监听 socket 会被系统回收，回到前台 `localhost` 请求失败、页面白屏。要监听 `willEnterForeground` 重启 Server（GCDWebServer 的 `automaticallySuspendInBackground` 就是做这个），端口可能变化，页面里写死的端口会失效。
- **ATS**：加载 `http://localhost` 需要 `NSAllowsLocalNetworking = YES`（iOS 10+，只放开本地地址，不影响其他域名的 ATS）。
- **端口冲突**：用端口 0 让系统分配，再把实际端口告诉页面。用户给的 GCDWebServer 示例注释写"port 传 0 自动分配"，代码却写的 8080，要以代码为准改成 0。
- **安全**：只能绑定 `127.0.0.1`，不能绑 `0.0.0.0`，否则同一 Wi-Fi 下的其他设备能访问 App 的资源。本机其他 App 也能访问回环端口，需要时加随机 token（URL 参数或 Header）校验。
- **iOS 14+ 本地网络权限**：只用回环地址不会弹"本地网络"授权框；绑定局域网地址或用 Bonjour 会弹 **[文档]**。GCDWebServer 的 `bonjourName` 要传 nil。

### 1.2 `WKURLSchemeHandler` 的限制 **[文档]**

- 不能注册 `http` / `https` / `file` 等 WebKit 内置协议（`setURLSchemeHandler:forURLScheme:` 会抛异常）。MKWebResources 用 swizzle `handlesURLScheme:` 绕过，属于私有行为，CYLWebViewController 调研已列为风险。
- 页面 origin 是 `app://localhost`，它请求线上 API 是跨域，服务端要返回 CORS 头（或由 Native 代发请求）。本地 HTTP Server 方案的 `http://localhost:port` 同样跨域，这一点两者没有区别。
- `<video>` / `<audio>` 的 Range 请求要自己解析 `Range` 头并返回 206，比 GCDWebServer 麻烦。
- **Service Worker**：WKWebView 里的 Service Worker 只对 App-Bound Domains（iOS 14+，Info.plist `WKAppBoundDomains`）开放，自定义协议页面不能注册 Service Worker **[文档]**。`http://localhost` 能否作为 App-Bound Domain 启用 Service Worker，**待验证**。
- WebAssembly 在自定义协议下可用；`WebAssembly.instantiateStreaming` 要求响应 `Content-Type: application/wasm`，Handler 要设置正确的 MIME **[文档]**。

## 2. Android 候选

| 方案 | 形式 | 维护状态 **[已核实]** | 适合需求 | 评价 |
| --- | --- | --- | --- | --- |
| **`WebViewAssetLoader`**（`androidx.webkit`，当前 1.18.0） | `https://appassets.androidplatform.net/assets/...` | Google 维护 | A | **A 的首选**。无端口，https 安全上下文，Service Worker 可用 |
| **`ProxyController.setProxyOverride` + 本地 CONNECT 代理**（`androidx.webkit`，需 `WebViewFeature.PROXY_OVERRIDE`） | WebView 访问真实 `https://域名`，经本机代理 | Google 维护 | B | **B 的首选**，与 iOS 17 的路线对称。对整个进程的所有 WebView 生效 |
| `shouldInterceptRequest` + Cronet | 拦截后由 Cronet 代发，Cronet 用 HostResolverRules 直连 IP | — | B（部分） | 只拿得到 GET 请求的完整信息，POST body 拿不到（需要 JS 注入补），Cookie 要自己同步；能和本仓库 `cylcronet` 直接组合，适合作为低版本 WebView 不支持 PROXY_OVERRIDE 时的退路 |
| NanoHTTPD（`org.nanohttpd:nanohttpd:2.3.1`） | `http://127.0.0.1:port` | Maven 最后发布 **2016-08**，仓库最后提交 **2019-07-03** | A | 轻量，但已停更多年；请求/响应模型，不适合做 CONNECT 隧道 |
| AndroidAsync（`com.koushikdutta.async:androidasync:3.1.0`） | `http://127.0.0.1:port` | Maven 最后发布 **2020-11**，仓库最后提交 **2022-11-23** | A | NIO、支持 WebSocket，但同样基本停更 |

### 2.1 Android 本地 HTTP Server 的坑 **[文档]**

- targetSdk ≥ 28 默认禁止明文 HTTP，加载 `http://127.0.0.1` 需要 Network Security Config 对 `127.0.0.1` / `localhost` 放开 cleartext。
- 端口用 0 由系统分配；只绑定回环地址；同机其他 App 能访问回环端口，需要 token 校验。
- 进程被杀后 Server 消失，WebView 恢复页面时会白屏，要在 `Application`/`Activity` 恢复时重启。
- `http://localhost` 按规范属于安全上下文，Service Worker 可用；但 Android WebView 的 Service Worker 需要用 `ServiceWorkerController` 单独设置拦截，`shouldInterceptRequest` 拦不到 SW 发出的请求 **[文档]**。

## 3. 需求 B：本地 CONNECT 代理为什么能解决 SNI **[推断]**

```
WKWebView / Android WebView
   │ ① CONNECT api.example.com:443（明文，发往 127.0.0.1:port）
   ▼
本地代理（App 进程内，CYLLocalProxy）
   │ ② HTTPDNS 解析 api.example.com → 203.0.113.10（失败回退系统 DNS）
   │ ③ TCP 连接 203.0.113.10:443，回 "200 Connection Established"
   │ ④ 之后双向转发字节，不解密
   ▼
源站：WebView 自己完成 TLS，ClientHello 里 SNI = api.example.com，证书按 api.example.com 校验
```

- 不需要改 URL、不需要证书、不碰 Cookie，HTTP/1.1、HTTP/2、WebSocket（wss）都只是隧道里的字节。
- POST body、重定向、Cookie 都由 WebView 自己处理，没有 `NSURLProtocol` / `shouldInterceptRequest` 丢 body 的问题。
- 明文 `http://` 页面经代理时是普通 HTTP 代理请求（绝对 URI），代理也要支持；这部分可以只做转发。
- **Cronet 在这条路上用不上**：隧道只转发 TCP 字节，Cronet 不提供裸 TCP。WebView 的 IP 直连由代理完成，Cronet 继续用于原生 API 请求和 Flutter / RN 的网络请求。
- 风险：iOS 后台挂起导致代理端口失效（回前台重建监听并重新设置 `proxyConfigurations`）；代理本身成为全部 WebView 流量的单点，要处理超时、连接上限、错误时回退直连；iOS 16 及以下没有 `proxyConfigurations`，只能沿用现有 `NSURLProtocol` 方案。

## 4. 推荐的双端统一架构

| 层 | iOS | Android | 本仓库位置 |
| --- | --- | --- | --- |
| 离线资源（需求 A） | `WKURLSchemeHandler`，`app://` 协议 | `WebViewAssetLoader`，`https://appassets.androidplatform.net` | 放在 CYLWebViewController / 业务侧，本仓库不需要 |
| WebView 在线流量 HTTPDNS（需求 B） | iOS 17+ `proxyConfigurations` → `CYLLocalProxy`（Network.framework） | `ProxyController` → `CYLLocalProxy`（Java socket） | **已实现**：`ios/Sources/CYLLocalProxy`、`android/cyllocalproxy`，见 [cyllocalproxy.md](cyllocalproxy.md) |
| 原生 / Flutter / RN 请求 | `CYLCronet`（Cronet 154） | `cylcronet`（Cronet 155） | 已有 |
| 低版本兜底 | iOS ≤16：现有 `NSURLProtocol` + Ajax hook | WebView 不支持 PROXY_OVERRIDE：`shouldInterceptRequest` + `cylcronet` | CYLWebViewController 已有 / 待做 |

两端前端 origin 不一致（`app://localhost` 与 `https://appassets.androidplatform.net`）。如果前端希望两端一样，可以两端都用"本地 HTTP Server + `http://127.0.0.1:port`"，代价是第 1.1、2.1 节的那些坑。一般建议前端用相对路径，不写死 origin。

建议的下一步：

1. iOS 真机 spike：`proxyConfigurations` + Network.framework CONNECT 代理，覆盖 HTTPS 页面、WebSocket、带 body 的 POST、Cookie、前后台切换。
2. Android spike：`ProxyController.setProxyOverride` 指向同样的代理，检查各 WebView 版本对 `PROXY_OVERRIDE` 的支持率。
3. （2026-12-14 已先行实现 `CYLLocalProxy`，见 [cyllocalproxy.md](cyllocalproxy.md)；spike 用它来做。）两者都通过后，（HTTPDNS 结果由 `setHostMappings` 同一份数据提供，与 `CYLCronet` 共用），再在 CYLWebViewController 中接入。

## 5. 回答"前端有没有 Service Worker / WebAssembly"

这个问题决定需求 A 选哪种方案：

| 前端用到 | iOS `WKURLSchemeHandler` | iOS 本地 HTTP Server | Android `WebViewAssetLoader` | Android 本地 HTTP Server |
| --- | --- | --- | --- | --- |
| Service Worker | ❌（只限 App-Bound Domains） | 待验证（需 App-Bound Domains） | ✅ | ✅（localhost 是安全上下文） |
| WebAssembly | ✅（MIME 设为 `application/wasm`） | ✅ | ✅ | ✅ |
| 本地音视频 Range | 要自己实现 206 | ✅（GCDWebServer 内置） | ✅（AssetLoader 支持流式返回，Range 行为待验证） | 视库而定 |
| 页面写死 `http://localhost:port` | ❌ 要改前端 | ✅ | ❌ 要改前端 | ✅ |

CYLWeb 的前端是否用到 Service Worker，需要业务方确认；目前没有信息，本文不做假设。

## 6. 对用户提供的方案说明的核对

| 原文说法 | 核对结果 |
| --- | --- |
| `webView.loadUrl("https://androidplatform.net")` | 不对。默认域名是 **`appassets.androidplatform.net`**，示例应为 `https://appassets.androidplatform.net/assets/index.html` **[文档]** |
| `androidx.webkit:webkit:1.12.0` | 能用，当前稳定版已到 1.18.0 **[已核实，Google Maven]** |
| NanoHTTPD "只有一个 Java 文件" | 早期版本是单文件；2.x 的 core 模块已拆成多个类，但依旧很小。2.3.1 发布于 2016 年，之后没有新版本 **[已核实]** |
| AndroidAsync "性能更好、支持 WebSocket" | 功能描述正确；3.1.0 是 2020 年的版本，仓库 2022 年后无提交 **[已核实]** |
| GCDWebServer `start(withPort: 8080, …)`，注释说"传 0 自动分配" | 代码和注释矛盾，应传 0；另外库已停更（2020） |
| Swifter "SPM 添加 https://github.com" | 地址被截断，应为 `https://github.com/httpswift/swifter`；库停更（2021） |
| "iOS 退后台 Socket 被挂起，回前台需重启 Server" | 正确，这也是 iOS 不推荐本地 Server 的主要原因 |
| "苹果不允许拦截 http、https、file" | 正确（公开 API 层面）；MKWebResources 通过 swizzle 绕过，有风险 |
| "WKURLSchemeHandler 处理 video Range 很繁琐" | 正确 |
| Android "WebViewAssetLoader 无端口安全隐患" | 正确 |

两段说明都只讨论了需求 A（本地静态资源），**没有涉及 HTTPDNS / SNI**。CYLWeb 的核心诉求是需求 B，所以本地 HTTP Server 库（Vapor、GCDWebServer、Swifter、NanoHTTPD、AndroidAsync）都不是 CYLWeb 网络方案的答案；答案是第 3、4 节的本地 CONNECT 代理。

## 7. 未验证项

2026-12-15 补充：本地 CONNECT 代理已在 iOS 27.2 模拟器（`WKWebView` + `proxyConfigurations`）和 Android 15 模拟器（`ProxyController`）上实测通过，见 [cyllocalproxy.md](cyllocalproxy.md)。下面两条是最初调研时的状态。

- 本环境没有 Xcode、iOS 设备和 Android 模拟器，以上所有运行时行为都没有实测。
- `proxyConfigurations` 的所属类型、Android `PROXY_OVERRIDE` 的版本覆盖率、`http://localhost` 能否作为 App-Bound Domain、`WebViewAssetLoader` 的 Range 行为：都需要真机确认。
