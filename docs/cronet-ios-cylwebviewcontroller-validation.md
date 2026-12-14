# 验证：CYLWebViewController 采用 cronet-ios 是否可行

> 日期：2026-12-14 · 范围：只读代码与文档，**没有在 Xcode / 真机上编译或运行**。
>
> 输入：
> - CYLWebViewController 调研文档 `docs/HTTPDNS-Network-Research.md`（PR #15 分支 `claude/inspiring-heisenberg-jch9mw`，提交 `c94ce7c`）
> - CYLWebViewController 源码（同一提交）：`Package.swift`、`Modules/Ajax/AjaxProtocolHook/*`、`Modules/Ajax/CYLJSBridgeAjaxDelegate.swift`
> - 本仓库的 cronet-ios 包（[cronet-ios.md](cronet-ios.md)，Cronet 107.0.5304.114）
> - Chromium `main` 分支（raw.githubusercontent.com，2026-12-14 检查）

> **2026-12-15 更新**：本仓库的 iOS Cronet 已换成自编的 154，`installIntoSessionConfiguration:` 不再存在（[cronet-ios.md](cronet-ios.md)）。下文基于 107 的 `NSURLSession` 接入草图已不适用。

## 结论

**技术上可行，但不建议作为 CYLWebViewController 的主方案；可以作为可选的传输层插件做验证。**

| 问题 | 结论 | 依据 |
| --- | --- | --- |
| 能不能接进 CYLWebViewController？ | **能，不用改它的核心代码** | 它已经有外部网络库接入点 `CYLJSBridgeConfig.ajaxDelegateManager`（协议 `CYLJSBridgeAjaxDelegateManager.dataTask(with:callbackDelegate:)`），被拦截的请求会交给这个 manager 发出（`CYLJSBridgeAjaxURLProtocol.swift:237`、`CYLJSBridgeXMLHttpRequest.swift:330`）。实现一个用 Cronet 的 manager 即可 |
| SPM 依赖能否兼容？ | **能** | CYLWebViewController 要求 iOS 15、tools 6.1；本仓库 `Package.swift` 是 iOS 12、tools 5.6，可以直接依赖。但应由 App 或一个独立的插件包依赖，不放进 CYLWebViewController 核心（它自己的结论也是"Chromium 只做独立包"） |
| 能否解决 WebView 的 IP 直连 + SNI？ | **能，但只覆盖被 `NSURLProtocol` 拦截的请求** | 拦截后的请求由 Cronet 发出，域名→IP 在 Cronet 解析层映射，SNI 与证书校验仍按原域名，不受 iOS 17 ATS 的 IP 限制。没被拦截的请求（WebSocket、媒体流、拦截开关关闭时的全部请求）不会走 Cronet |
| 能否长期维护（上线）？ | **不能按现状上线** | 见下一节：iOS 版 Cronet 已被 Chromium 删除，最新只到 M107/M108 |
| 和 CYLWebViewController 自己推荐的 iOS 17+ 方案比？ | **iOS 17+ 上不需要 Cronet** | `proxyConfigurations` + App 内本地代理只需要对 IP 建 TCP 连接、转发字节，TLS 由 WebKit 自己用真实域名完成。代理用系统 Network 框架就够了，Cronet 是 HTTP 客户端，也帮不上转发原始字节的忙 |

## 关键发现：iOS 版 Cronet 已不能从当前源码构建

我上一版调研文档写的"上线时在 macOS 上用当前 Stable 源码自行构建 iOS Cronet"是**错的**，这里更正：

| 检查项（Chromium `main`，2026-12-14） | 结果 |
| --- | --- |
| `components/cronet/README.md` | 明写："Cronet dropped its best-effort iOS implementation as of version M108. QUIC is available natively in iOS 15+." |
| `components/cronet/ios/Cronet.h` | 404（iOS 封装层已删除） |
| `components/cronet/native/include/cronet_c.h`、`components/cronet/native/BUILD.gn` | 404（跨平台 C 接口也已删除） |
| `components/cronet/BUILD.gn` | 仍在，但 `cronet_common` 依赖 `//components/cronet/android:cronet_jni_headers`，只面向 Android |
| `net/dns/mapped_host_resolver.h` | 仍在（`//net` 本身还支持 iOS，Chrome for iOS 在用） |

影响：
1. **iOS**：能拿到的最新官方产物就是本仓库打包的 107.0.5304.114（2022-11）。要更新版本，只能二选一：
   - 把 M107 的 `components/cronet/ios` 和 `components/cronet/native` **移植到新版 Chromium 并自己维护**（每 4 周一个 milestone，要跟着改）；
   - 直接基于 `//net`（`URLRequestContext`）**自己写一个精简版 Cronet**。
   两种都等于长期养一个 Chromium 分叉，工作量远大于调研文档原先的估计。
2. **"Chromium 编译后支持全平台"的前提不成立**：现在官方只维护 Android 版 Cronet。iOS、桌面（C 接口）、Flutter FFI（依赖 C 接口）都要靠上面的自维护分叉。
3. **Android 不受影响**：Cronet 在 Android 上仍由 Google 维护和发布。

## 在 CYLWebViewController 里的接法（草图，未编译）

用 CYLWebViewController 现有的公开协议，写在 App 或独立插件包里，不改它的核心：

```objc
@import Cronet;
@import CYLWebViewController;

@interface CYLCronetAjaxDelegateManager : NSObject <CYLJSBridgeAjaxDelegateManager, NSURLSessionDataDelegate>
@end

@implementation CYLCronetAjaxDelegateManager {
    NSURLSession *_session;
    NSMapTable<NSNumber *, id<CYLJSBridgeAjaxDelegate>> *_callbacks;   // taskIdentifier -> 回调对象
    NSLock *_lock;
}

- (instancetype)init {
    if ((self = [super init])) {
        // 前提：App 启动时已调用 [Cronet start]（以及 HostResolverRules / 证书锁定等配置）
        NSURLSessionConfiguration *config = [NSURLSessionConfiguration defaultSessionConfiguration];
        [Cronet installIntoSessionConfiguration:config];
        _session = [NSURLSession sessionWithConfiguration:config delegate:self delegateQueue:nil];
        _callbacks = [NSMapTable strongToWeakObjectsMapTable];
        _lock = [NSLock new];
    }
    return self;
}

- (NSURLSessionDataTask *)dataTaskWithRequest:(NSURLRequest *)request
                             callbackDelegate:(NSObject<CYLJSBridgeAjaxDelegate> *)callbackDelegate {
    NSURLSessionDataTask *task = [_session dataTaskWithRequest:request];
    [_lock lock]; [_callbacks setObject:callbackDelegate forKey:@(task.taskIdentifier)]; [_lock unlock];
    return task;   // 调用方负责 resume
}

- (id<CYLJSBridgeAjaxDelegate>)callbackFor:(NSURLSessionTask *)task {
    [_lock lock]; id<CYLJSBridgeAjaxDelegate> cb = [_callbacks objectForKey:@(task.taskIdentifier)]; [_lock unlock];
    return cb;
}

- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)dataTask
didReceiveResponse:(NSURLResponse *)response completionHandler:(void (^)(NSURLSessionResponseDisposition))completionHandler {
    id<CYLJSBridgeAjaxDelegate> cb = [self callbackFor:dataTask];
    [cb JSBridgeAjax:cb didReceiveResponse:response];
    completionHandler(NSURLSessionResponseAllow);
}

- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)dataTask didReceiveData:(NSData *)data {
    id<CYLJSBridgeAjaxDelegate> cb = [self callbackFor:dataTask];
    [cb JSBridgeAjax:cb didReceiveData:data];
}

- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    id<CYLJSBridgeAjaxDelegate> cb = [self callbackFor:task];
    [cb JSBridgeAjax:cb didCompleteWithError:error];
    [_lock lock]; [_callbacks removeObjectForKey:@(task.taskIdentifier)]; [_lock unlock];
}
@end

// 注册（App 启动时）
// CYLJSBridgeConfig.ajaxDelegateManager = [CYLCronetAjaxDelegateManager new];
```

HTTPDNS 结果变化时调用 `[Cronet setHostResolverRulesForTesting:@"MAP host ip, ..."]`（见 [cronet-ios.md](cronet-ios.md)）。启动时的映射也用这个接口（`start` 之后）：`HostResolverRules` 实验参数在 iOS 上实测无效。

## 需要真机验证的风险

| # | 风险 | 说明 |
| --- | --- | --- |
| 1 | **重定向** | CYLWebViewController 的 `ajaxDelegateManager` 注释写明：走外部网络库时，重定向由外部库自己跟随，issue #66 的修复（301/302/303 交还 WebView）不生效，页面只看到最终响应。要么接受，要么给 CYLWebViewController 加一个"只替换内置 session 的 `URLSessionConfiguration`"的开关（内置路径在 `CYLJSBridgeAjaxURLProtocol.swift:471` 用 `URLSessionConfiguration.default` 建共享 session），这样能保留 #66 的行为。这是对 CYLWebViewController 的一处小改动，需要在那个仓库另提 PR |
| 2 | **Cookie** | 内置路径设了 `httpShouldHandleCookies = false`，Cookie 头由 CYLWebViewController 自己从 `NSHTTPCookieStorage` 写入，响应的 `Set-Cookie` 也由它自己保存。需确认 Cronet 会原样发出手动设置的 `Cookie` 头、不会叠加自己的 Cookie 存储，并且 `Set-Cookie` 出现在 `HTTPURLResponse.allHeaderFields` 里 |
| 3 | **delegate 回调** | 掘金文章评论和 CYLWebViewController 文档都提到：Cronet 以 `NSURLProtocol` 方式接入 `NSURLSession` 时有回调缺口（如进度）。网页资源加载只依赖 response / data / complete 三个回调，影响可能不大，但要测流式响应是否按块回调、取消是否及时 |
| 4 | **嵌套拦截** | CYLWebViewController 的 `NSURLProtocol` 里再发 Cronet 的请求，需确认内层请求不会被 CYLWebViewController 的协议重复拦截 |
| 5 | **安全与审核** | 107 是 2022 年的版本，缺 BoringSSL 和 `//net` 之后的安全修复；`setHostResolverRulesForTesting:` 不是稳定接口 |
| 6 | **包体** | 动态 framework 真机切片约 5.8 MB（未压缩二进制），需评估是否值得 |
| 7 | **覆盖范围** | CYLWebViewController 的 `NSURLProtocol` 拦截依赖私有 API（`WKBrowsingContextController`，默认关闭的开关）；开关关闭时 Cronet 完全不参与 |

## 建议

1. **iOS 17+（约 93% 设备）**：按 CYLWebViewController 文档的结论，用 `proxyConfigurations` + App 内本地代理，代理用 Network 框架连 HTTPDNS 返回的 IP。不需要 Cronet。
2. **iOS 15–16 / 私有拦截开关打开时**：可以用本仓库的 cronet-ios 107 做**验证**，按上面的草图接入，跑完 7 项风险测试再决定。若验证通过但无法接受 107 的安全风险，降级后端用本仓库现有能力升级的 libcurl（`CURLOPT_RESOLVE`，可随上游持续更新）比养 Chromium 分叉划算。
3. **"Chromium 全平台"目标需要重新评估**：除非愿意长期维护 iOS Cronet 分叉，否则实际可行的组合是：Android 用官方 Cronet，iOS 用系统网络栈（代理 / Network 框架）或 curl。调研文档 §0、§2、§6、§7 已按此更正。
