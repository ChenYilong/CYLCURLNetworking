# 全平台 Cronet 方案可行性验证（iOS / Android / Flutter / React Native / 小程序 / 鸿蒙）

背景与总体调研见 [chromium-cronet-research.md](chromium-cronet-research.md)；iOS 细节见 [cronet-ios.md](cronet-ios.md)；接入 CYLWebViewController 的验证见 [cronet-ios-cylwebviewcontroller-validation.md](cronet-ios-cylwebviewcontroller-validation.md)。

## 结论

| 平台 | 底层 | IP 直连（SNI 正确） | 本仓库内容 | 本环境验证结果 | 可行性 |
| --- | --- | --- | --- | --- | --- |
| Android | Cronet **155.0.8059.16**（Google Maven `cronet-embedded:500.1.0`，持续更新） | ✅ HostResolverRules；运行时更新需重建引擎 | `Binaries/android/maven`（Maven 镜像）+ `android/cylcronet`（Kotlin 封装 `com.chenyilong:cylcronet:0.1.0`） | ✅ 编译、4 个单元测试、发布到镜像、从 raw.githubusercontent.com 拉取均通过 | **可行，推荐** |
| iOS | Cronet **107.0.5304.114**（官方最后一版 iOS 预编译包，2022-11） | ✅ HostResolverRules；`setHostResolverRulesForTesting:` 运行时更新 | `Binaries/ios`（XCFramework）+ `Package.swift`（产品 `Cronet`、`CYLCronet`） | ⚠️ 打包可复现；**封装层与运行时未编译/未运行**（没有 Xcode） | **技术上可行，但版本冻结在 107**，不建议上线 |
| Flutter | 调用上面两者 | 同 Android / iOS | `packages/flutter/cyl_cronet`（MethodChannel） | ✅ `flutter analyze`、Dart 单元测试、示例 App 测试、Android APK 构建 | **可行** |
| React Native | 调用上面两者 | 同 Android / iOS | `packages/react-native`（NativeModules，TS） | ✅ TypeScript 编译 + 3 个 JS 测试 + Android 模块编译；iOS 未验证 | **可行** |
| 微信小程序 | `wx.request`（微信客户端网络栈） | ❌ 不可能：不能加载原生代码，域名需在白名单，IP 请求过不了 TLS 校验 | `packages/miniprogram`（同名 API，`setHostMappings` 只告警） | ✅ 4 个 node 测试（模拟 `wx`） | **只能做 API 对齐，没有 Cronet 能力** |
| 鸿蒙 NEXT | 系统 RCP（Remote Communication Kit），不是 Cronet | ✅（按文档）RCP 静态 DNS 规则 | `packages/harmonyos/cyl_cronet`（ArkTS HAR） | ❌ 未编译（没有鸿蒙 SDK） | **思路可行，待 DevEco 验证** |

一句话：**Android 完全可行；Flutter / RN 作为 iOS+Android 的包装层可行；iOS 受限于 Cronet 107 无法升级；小程序做不到 IP 直连；鸿蒙不用 Cronet，改用系统 RCP。**

## 统一 API

各平台对外是同一组调用，方便 CYLWeb 的上层代码共用：

| 调用 | 说明 |
| --- | --- |
| `start(options)` | `enableQuic` / `enableHttp2` / `enableBrotli`（默认 true）、`userAgent`、`hostMappings`（域名 → IP） |
| `setHostMappings(map)` | HTTPDNS 结果更新。iOS 修改运行中的引擎；Android、鸿蒙重建引擎/会话；小程序忽略并告警 |
| `request(url, {method, headers, body})` | 返回 `{url, status, headers, body}`；跟随重定向；重复的响应头用 `, ` 合并；网络错误的错误码为 `network` |

Flutter 的 body 是 `Uint8List`；React Native 的 bridge 只能传字符串，body 用 base64（`bodyBase64`）；小程序是 `ArrayBuffer`。

## 仓库结构（二进制直接放在 git 里）

```
Binaries/
  ios/Cronet.xcframework            动态库目录，Package.swift 的 binaryTarget(path:) 引用（18 MB）
  ios/Cronet-Static.xcframework.zip 静态库（22.4 MB），手动集成用
  android/maven/                    静态 Maven 仓库：org.chromium.net:* 500.1.0 镜像 + com.chenyilong:cylcronet:0.1.0
Package.swift                       SPM：Cronet、CYLCronet
ios/Sources/CYLCronet/              iOS Objective-C 封装
android/                            Gradle 工程，产出 com.chenyilong:cylcronet 并发布到 Binaries/android/maven
packages/flutter/cyl_cronet/        Flutter 插件
packages/react-native/              React Native 模块
packages/miniprogram/               小程序 npm 包
packages/harmonyos/cyl_cronet/      鸿蒙 HAR
```

### 使用方式

**iOS（SPM）**：`.package(url: "https://github.com/ChenYilong/CYLCURLNetworking.git", branch: "claude/focused-hypatia-nx219r")`，产品 `Cronet` 或 `CYLCronet`。合并后改为 tag。

**Android（Gradle）**：

```kotlin
// settings.gradle.kts
dependencyResolutionManagement {
    repositories {
        google()
        mavenCentral()
        maven("https://raw.githubusercontent.com/ChenYilong/CYLCURLNetworking/claude/focused-hypatia-nx219r/Binaries/android/maven")
    }
}
// app/build.gradle.kts
dependencies { implementation("com.chenyilong:cylcronet:0.1.0") }
```

镜像里已包含 Cronet 的全部 `org.chromium.net` 依赖，只剩 `androidx.annotation` 从 Google Maven 拉取。如果要求完全离线，可以改成 `implementation("org.chromium.net:cronet-embedded:500.1.0")` 直接从 Google Maven 拉，两者是同一组文件（SHA-1 一致）。

**Flutter**：`cyl_cronet: { git: { url: https://github.com/ChenYilong/CYLCURLNetworking.git, path: packages/flutter/cyl_cronet, ref: claude/focused-hypatia-nx219r } }`。插件的 Android 构建会自动把上面的 Maven 地址加进 App 的仓库列表（仓库内用相对路径，`-PcylCronetMavenUrl=` 可覆盖）。iOS 侧通过 Flutter 的 SPM 集成依赖本仓库的 `CYLCronet`，需要 `flutter config --enable-swift-package-manager`。

**React Native**：`npm install github:ChenYilong/CYLCURLNetworking#claude/focused-hypatia-nx219r`（子目录安装需要打包发布，或用 `file:` 指向 checkout 下的 `packages/react-native`）。Android 自动链接；iOS 用 podspec 里的 `spm_dependency`（RN ≥ 0.75）拉本仓库的 `CYLCronet`。

**小程序**：把 `packages/miniprogram` 作为 npm 包，在开发者工具里"构建 npm"。

**鸿蒙**：把 `packages/harmonyos/cyl_cronet` 作为本地 HAR 模块引用（`"@chenyilong/cyl_cronet": "file:../cyl_cronet"`）。

### 二进制放 git 的代价

- 现在 `Binaries/` 约 54 MB，`.git` 约 53 MB。SPM 和 Flutter/RN 从 git 安装时都会克隆完整历史，**每升级一次 Cronet，所有使用者的克隆体积都会增加约 30–40 MB**。
- 单文件最大的是 `cronet-bundled-500.1.0.aar`（14 MB），离 GitHub 的 50 MB 警告线还远。
- 版本多了以后，iOS 改回 Release 附件 + `binaryTarget(url:checksum:)`，Android 改为直接依赖 Google Maven，只把 `cylcronet` 自己的 AAR 放在镜像里。API 不用变。

## 各平台验证记录

### Android

- Cronet 来源：Google Maven `org.chromium.net:cronet-embedded:500.1.0`。500.x 是新的打包方式：`cronet-embedded` → `cronet-bundled`（含 `libcronet.*.so`，Chromium 155.0.8059.16，minSdk 24，armeabi-v7a / arm64-v8a / x86 / x86_64）→ `cronet` / `cronet-api` / `cronet-common` / `cronet-fallback` / `cronet-shared` / `httpengine-native-provider`。镜像到 `Binaries/android/maven`，每个文件的 SHA-1 与 Google Maven 一致。
- `gradle :cylcronet:testDebugUnitTest :cylcronet:assembleRelease`：通过（4 个测试，规则拼接、IPv6 方括号、JSON 转义、非法字符）。构建从仓库内镜像解析 Cronet，等于验证了镜像本身。
- 通过 `https://raw.githubusercontent.com/...` 访问镜像文件返回 200，SHA-1 匹配。
- 没验证：真机/模拟器上的 Cronet 运行（本环境没有 KVM，不能跑模拟器）、QUIC、HostResolverRules 实际生效。
- 设计取舍：Android Cronet 没有运行时修改映射的接口，`setHostMappings` 会新建引擎，新请求没有旧引擎的连接池，首个请求会重新握手。

### iOS

- 打包脚本 `scripts/cronet-ios/package_prebuilt.py` 在 Linux 上两次运行 SHA-256 一致；`llvm-lipo -archs` 显示真机 arm64、模拟器 x86_64 + arm64。
- 没验证：`Package.swift` 的 SPM 解析、`CYLCronet` 的编译、Cronet 107 在 iOS 17/18 上的运行。需要在 Mac 上执行 `swift package resolve` 和 `xcodebuild -scheme CYLCronet -destination 'generic/platform=iOS Simulator'`。
- 107 的限制见 [cronet-ios.md](cronet-ios.md)：不能从当前 Chromium 源码重建，安全修复停在 2022-11。

### Flutter（`packages/flutter/cyl_cronet`）

- 用 Flutter 3.50.3 的插件模板生成，去掉 Pigeon，改为 `MethodChannel('cyl_cronet')`：三个方法不需要代码生成。
- Android：`CylCronetPlugin.kt` 调 `com.chenyilong.cylcronet.CYLCronet`，回调切回主线程再回复 Dart。
- iOS：`CylCronetPlugin.swift` 调 `CYLCronet`（`NS_SWIFT_NAME` 已加到头文件），SPM 依赖本仓库。
- 通过：`flutter analyze`（无问题）、插件 4 个 Dart 测试（参数编码、响应解码、错误码）、示例 App 的 widget 测试。
- Android APK：`flutter build apk --debug`（示例 App，arm64）通过，见本文末尾"构建结果"。
- 没验证：iOS 构建、设备上的集成测试（`example/integration_test`，需要网络和设备）。

### React Native（`packages/react-native`）

- JS/TS：`NativeModules.CylCronet`，`normalizeOptions` 补全默认值，保证两端收到同样的字段。旧架构 bridge 模块，在新架构下通过 interop 层运行（RN 0.74+ 默认开启）；以后可以改成 TurboModule。
- Android：`CylCronetModule.kt` + `CylCronetPackage.kt`，依赖 `com.chenyilong:cylcronet:0.1.0`；`react-android` 版本由 App 的 RN Gradle 插件提供。
- iOS：`ios/RNCylCronet.m` + podspec 的 `spm_dependency`。
- 通过：`tsc` 编译、3 个 node 测试（模拟 `react-native`）。Android 模块单独编译通过（见"构建结果"）。
- 没验证：iOS（没有 Xcode / CocoaPods），完整 RN App。

### 微信小程序（`packages/miniprogram`）

- 小程序不能加载原生库，网络只能走 `wx.request`，所以**没有 Cronet，也做不到 IP 直连**：DNS 由微信客户端解析；请求域名必须在后台"request 合法域名"里；直接请求 IP 会因证书域名不匹配失败。
- 包提供同名 API，`enableHttp2` / `enableQuic` 透传给 `wx.request`；`setHostMappings` 只打印一次告警；`userAgent` 无法设置。
- 需要 HTTPDNS 效果时只能在服务端解决（例如多地域接入、Anycast），不在客户端。
- 通过：4 个 node 测试（模拟 `wx`）。

### 鸿蒙 NEXT（`packages/harmonyos/cyl_cronet`）

- 鸿蒙 NEXT 不运行 Android 代码，Cronet 也没有 OHOS 构建（自己移植需要改 Chromium 的 OHOS 平台层，工作量和 iOS 自维护相当）。
- 改用系统 RCP：`rcp.createSession({ requestConfiguration: { dns: { dnsRules: [{ host, port, ipAddresses }] } } })`，按文档是连接 IP、TLS 仍用 URL 的域名，相当于 Cronet 的 HostResolverRules。
- **未编译**：本环境没有鸿蒙 SDK。代码里用到的 RCP 名称（`StaticDnsRule`、`Response.effectiveUrl` 等）需要在 DevEco Studio 中核对。

## 风险与待办

0. **WebView 流量不经过 Cronet**：WebView 的 HTTPDNS / IP 直连建议用本地 CONNECT 代理（iOS 17+ `proxyConfigurations`、Android `ProxyController`），Cronet 负责原生请求。见 [webview-local-server-research.md](webview-local-server-research.md)；代理已实现为 `CYLLocalProxy`，见 [cyllocalproxy.md](cyllocalproxy.md)。
1. **iOS 版本冻结**（最大风险）：Cronet 107 之后没有官方 iOS 构建。上线前要么接受 2022 年的网络栈和 BoringSSL，要么投入自维护 iOS 封装层。CYLWebViewController 自己的建议（iOS 17+ 用 `proxyConfigurations` + 本地代理）不依赖 Cronet，可以作为 iOS 主方案，Cronet 作为可选插件。
2. iOS 和 Android 的 Cronet 版本相差 48 个大版本，QUIC 版本、行为差异需要在两端分别测试。
3. 包体积：Android 每个 ABI 增加约 3–4 MB（`cronet-bundled` AAR 共 14 MB，四个 ABI），建议 App 用 ABI 拆分；iOS 约 5.8 MB。
4. 需要有 Mac 的环境补齐：SPM 解析、`CYLCronet` 编译、Flutter iOS 构建、RN iOS pod install。
5. 需要有设备的环境补齐：Android/iOS 上实际请求、HostResolverRules 生效、HTTPDNS 切换。
6. 合并到 master 后，把文档和配置里的分支名 `claude/focused-hypatia-nx219r` 换成 tag。

## 构建结果

| 构建 | 环境 | 结果 |
| --- | --- | --- |
| Flutter 示例 App：`flutter build apk --debug --target-platform android-arm64` | Flutter 3.50.3，AGP 9.3.1，Kotlin 2.4.20，compileSdk 36 | ✅ 通过。APK 内含 `lib/arm64-v8a/libcronet.155.0.8059.16.so`（7.3 MB，未压缩），以及 armeabi-v7a（4.4 MB）、x86_64（8.3 MB）的同名库。Cronet 和 `cylcronet` 从仓库内的 `Binaries/android/maven` 解析 |
| React Native Android 模块：`:rncylcronet:compileReleaseKotlin` | 独立 Gradle 工程引入 `packages/react-native/android`，`react-android` 0.79.2，AGP 8.13.2，Kotlin 2.1.21 | ✅ 通过，`CylCronetModule`、`CylCronetPackage` 编译成功。没有在完整 RN App 中构建 |

说明：Maven Central 会把 `react-android` 的 AAR 重定向到 `repo.reactnative.dev`，这台构建机需要允许该域名。
