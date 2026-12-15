# Cronet for iOS

Chromium 网络栈（Cronet）的 iOS 二进制，以 XCFramework 形式通过 SPM 分发。背景与整体方案见 [chromium-cronet-research.md](chromium-cronet-research.md)。

## 当前版本

| 项 | 值 |
| --- | --- |
| Cronet 版本 | **107.0.5304.114**（Chrome 107 Stable 分支 `branch-heads/5304`） |
| 来源 | Google 官方预编译包 `gs://chromium-cronet/ios/107.0.5304.114/`（Release-iphoneos / Release-iphonesimulator / Release-m1simulator），本仓库只做重新打包，**未修改二进制** |
| 切片 | `ios-arm64`（真机）、`ios-arm64_x86_64-simulator`（Intel + Apple Silicon 模拟器） |
| 最低系统 | framework 自身 `MinimumOSVersion` = 11.0；`Package.swift` 声明 iOS 12（Xcode 15+ 的下限） |
| 产物 | `Cronet.xcframework.zip` 动态，10.8 MB（SPM 默认使用）；`Cronet-Static.xcframework.zip` 静态，22.4 MB |
| SHA-256 | 动态 `06dc00f4ad68cb61e86e43dd0ff9c0faeac9be226e15608541fd68507d793b34`<br>静态 `b7fde504ba4e8bf7b19c24e2a2bc631f2b3e8e24065ce34284a9bb24485dd5d8` |
| 存放位置 | 直接提交在本仓库 git 中：`Binaries/ios/Cronet.xcframework`（解压后的目录，`Package.swift` 用 `binaryTarget(path:)` 引用）、`Binaries/ios/Cronet-Static.xcframework.zip`、`Binaries/ios/checksums.txt` |

> ⚠️ **只用于验证，不建议直接上线**：Google 在 M108 之后不再向 `chromium-cronet` 存储桶发布 iOS 构建，107 是最后一个有完整 Release 产物的稳定版（2022 年 11 月）。此后 Chromium 修复的网络栈和 BoringSSL 安全漏洞都不在这个版本里。**也不能用当前源码重新构建**：Chromium `main` 已删除 `components/cronet/ios` 和 `components/cronet/native`（README："Cronet dropped its best-effort iOS implementation as of version M108"）。要用更新版本，只能自己把 M107 的封装层移植到新版 Chromium 并长期维护。是否值得，见 [cronet-ios-cylwebviewcontroller-validation.md](cronet-ios-cylwebviewcontroller-validation.md)。

### 版本核查（2026-12-15）

方法：直接列出 Google 公开桶 `gs://chromium-cronet/ios/`（即社区文章《iOS 集成 Cronet 方法和测试过程》用 `gsutil` 挑版本的做法；这里用无需登录的 JSON 接口 `https://storage.googleapis.com/storage/v1/b/chromium-cronet/o?prefix=ios/&delimiter=/`）。

| 版本 | 生成日期 | 性质 |
| --- | --- | --- |
| **107.0.5304.114**（本仓库使用） | 2022-11-11 | M107 稳定分支，**最新的稳定版构建** |
| 108.0.5325.0（版本号最大） | 2022-09-27 | M108 主干快照（补丁号 0）；iOS 从未进入 M108 稳定分支（Android 的 M108 稳定版从 5359 起） |
| 114.0.5735.140、116.0.5820.0（文章提到） | — | 版本号**高于**本仓库使用的 107，但桶里已不存在（HTTP 404），见 [chromium-cronet-research.md](chromium-cronet-research.md) 附录 |

`experimental/ios/` 只有 77.x 等旧版本。如需改用 108.0.5325.0：`scripts/cronet-ios/package_prebuilt.py --version 108.0.5325.0`（二进制进 git，仓库会再增大约 30–40 MB）。本仓库**不从源码编译** Cronet，只重新打包官方预编译产物。

与该文章的做法差异：文章用 `lipo` 把真机与 Intel 模拟器合成一个胖二进制，因此没有 arm64 模拟器切片；本仓库打成 XCFramework，真机 arm64、模拟器 arm64 和 x86_64 可以并存。

## 安装（SPM）

```swift
// Package.swift
dependencies: [
    .package(url: "https://github.com/ChenYilong/CYLCURLNetworking.git", branch: "master"),
    // 合并到主分支并打 tag 之后改为： from: "x.y.z"
],
targets: [
    .target(name: "YourTarget", dependencies: [
        .product(name: "Cronet", package: "CYLCURLNetworking"),
        // 或者用封装层（Swift，带 IP 直连映射）：
        // .product(name: "CYLCronet", package: "CYLCURLNetworking"),
    ]),
]
```

`CYLCronet`（`ios/Sources/CYLCronet`）是用 Swift 写的封装层，Flutter / React Native 插件在 iOS 上调用的就是它。Swift 名称：`start(options:)`、`setHostMappings(_:)`、`install(into:)`、`request(url:method:headers:body:completion:)`、`hostResolverRules(for:)`。Objective-C 用 `@import CYLCronet;`，selector 与原来一致：`startWithOptions:`、`setHostMappings:`、`installIntoSessionConfiguration:`、`requestWithURL:method:headers:body:completion:`。`start` 之前调用 `request`：返回 nil，回调得到域为 `CYLCronet`、code 1 的错误。已用 Xcode 27.2 编译，并在 iOS 27.2 模拟器上验证（见 [cross-platform-feasibility.md](cross-platform-feasibility.md)）。

Xcode 中：File → Add Package Dependencies… → 填写本仓库地址并选择上面的分支。

注意：
- Cronet 不包含 bitcode（Xcode 14 起 bitcode 已废弃，无影响）。
- 产物为动态 framework，SPM 会自动 Embed & Sign。

## 用法

### 1. 基本：接管 NSURLSession

```objc
@import Cronet;

[Cronet setHttp2Enabled:YES];
[Cronet setQuicEnabled:YES];
[Cronet setBrotliEnabled:YES];
[Cronet setHttpCacheType:CRNHttpCacheTypeDisk];
[Cronet setUserAgent:@"CYLWeb/1.0" partial:YES];
[Cronet start];                                   // 建议在主线程调用

NSURLSessionConfiguration *config = [NSURLSessionConfiguration defaultSessionConfiguration];
[Cronet installIntoSessionConfiguration:config];  // 用这个 config 创建的 session 走 Cronet
NSURLSession *session = [NSURLSession sessionWithConfiguration:config];
```

`setRequestFilterBlock:` 可以只让部分请求走 Cronet，其余仍走系统网络栈。

### 2. IP 直连（HTTPDNS）+ 正确的 SNI

Cronet 在自己的解析层把域名映射到 IP，TLS 握手的 SNI 和证书校验仍然使用原域名，并且不经过 CFNetwork，iOS 17 的 ATS 禁连 IP 规则不适用。

**方式 A：启动前用实验参数配置——实测无效，不要用**

2026-12-15 在 iOS 27.2 模拟器上，只用下面的写法时映射不生效（请求报 `-1004`）。请用方式 B，在 `start` 之后立即调用。

```objc
NSString *rules = @"MAP api.example.com 203.0.113.10, MAP img.example.com 203.0.113.20";
NSDictionary *options = @{ @"HostResolverRules": @{ @"host_resolver_rules": rules } };
NSData *json = [NSJSONSerialization dataWithJSONObject:options options:0 error:nil];
[Cronet setExperimentalOptions:[[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding]];
[Cronet start];
```

**方式 B：`start` 之后设置，HTTPDNS 结果变化时再次调用（实测有效）**

```objc
// 必须在 +start 之后调用；会替换当前全部规则
[Cronet setHostResolverRulesForTesting:@"MAP api.example.com 203.0.113.11"];
```

`setHostResolverRulesForTesting:` 是 iOS 版 Cronet 已有的接口，可以在 `start` 之后调用，所以 iOS 上**不打补丁就能动态更新映射**（调研文档 §3.4.2 中的方式 B）。但需要注意：
- 名字带 `ForTesting`，不属于稳定 API；若以后自己维护新版本的 iOS 封装层，要保留这个接口。
- 规则在整个引擎内生效，不是按单个请求生效；更新时需要带上全部域名的规则。
- 实测（模拟器）：对新连接立即生效；已建立的连接继续复用，不受影响。真机未测。

### 3. 证书锁定（SSL pinning）

```objc
NSError *error = nil;
[Cronet addPublicKeyPinsForHost:@"api.example.com"
                      pinHashes:[NSSet setWithObjects:primarySPKISHA256, backupSPKISHA256, nil]
              includeSubdomains:NO
                 expirationDate:[NSDate dateWithTimeIntervalSinceNow:3600 * 24 * 365]
                          error:&error];   // 必须在 +start 之前调用
```

### 4. 诊断

```objc
[Cronet startNetLogToFile:@"cronet-netlog.json" logBytes:NO];   // 写入 Documents 目录
// ...
[Cronet stopNetLog];
```

可在 Chrome 的 netlog-viewer 中打开。

### 5. 底层 C 接口

framework 同时包含 `cronet_c.h`（`Cronet_Engine` / `Cronet_UrlRequest` …）和 `bidirectional_stream_c.h`。不想经过 NSURLSession 桥接（例如需要可靠的上传/下载进度回调）时，可以直接用 C 接口；Flutter FFI 也走这一层。

## 已知问题

- 服务器证书与域名不符时，错误是 `NSURLErrorDomain -999`（cancelled），不是 `-1202`。

- 通过 `installIntoSessionConfiguration:` 接管 NSURLSession 时，部分 delegate 回调（如上传进度）可能不触发，需要真机验证；必要时改用 C 接口。
- WKWebView 的网络请求在独立进程里，**不会**走 Cronet。
- 静态版（`Cronet-Static.xcframework`）没有接入 `Package.swift`：它会把 BoringSSL 等符号直接链接进 App，容易和其他内含 OpenSSL/BoringSSL 的 SDK 冲突。确实需要时，解压 `Binaries/ios/Cronet-Static.xcframework.zip` 后手动集成。
- 动态版的模拟器切片由两个单架构二进制合并而成，原有签名已移除，Xcode 嵌入时会重新签名；真机切片保留 Google 的原始签名。

## 重新打包 / 升级

```bash
# macOS（lipo）或 Linux（llvm-lipo）都可以运行，只依赖 Python 标准库
scripts/cronet-ios/package_prebuilt.py --version 107.0.5304.114 --out out
# 产物：out/<version>/Cronet.xcframework.zip、Cronet-Static.xcframework.zip、checksums.txt
```

脚本生成的 zip 内容和时间戳是固定的，多次运行 SHA-256 不变。发布步骤：

1. 运行脚本；
2. 把 `Cronet.xcframework.zip` 解压到 `Binaries/ios/Cronet.xcframework`（替换旧目录），把 `Cronet-Static.xcframework.zip` 和 `checksums.txt` 复制到 `Binaries/ios/`；
3. 更新本文的版本号和 SHA-256；
4. 提交并打 tag。

二进制在 git 里，SPM 解析时会克隆完整历史，每次升级都会让仓库增大约 30 MB。版本多了以后可以改回 Release 附件 + `binaryTarget(url:checksum:)`。

如果以后自己维护新版本的 iOS 封装层，只要产出同样的 `Release-iphoneos` / `Release-iphonesimulator` / `Release-m1simulator` 目录结构，就可以复用打包和发布这部分流程。
