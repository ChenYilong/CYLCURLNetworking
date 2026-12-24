# 全平台 Cronet 方案可行性验证（iOS / Android / Flutter / React Native / 小程序 / 鸿蒙）

背景与总体调研见 [chromium-cronet-research.md](chromium-cronet-research.md)；iOS 细节见 [cronet-ios.md](cronet-ios.md)；接入 CYLWebViewController 的验证见 [cronet-ios-cylwebviewcontroller-validation.md](cronet-ios-cylwebviewcontroller-validation.md)。

## 结论

| 平台 | 底层 | IP 直连（SNI 正确） | 本仓库内容 | 本环境验证结果 | 可行性 |
| --- | --- | --- | --- | --- | --- |
| Android | Cronet **155.0.8059.16**（Google Maven `cronet-embedded:500.1.0`，持续更新） | ✅ HostResolverRules；运行时更新需重建引擎 | `Binaries/android/maven`（Maven 镜像）+ `android/cylcronet`（Kotlin 封装 `io.github.chenyilong:cyl-curl-networking-cronet:1.101.2`） | ✅ 单元测试 + Android 15 模拟器实测 IP 直连（源码构建；已发布的 0.1.0 AAR 缺权限声明） | **可行，推荐** |
| iOS | Cronet **154.0.8037.49**（本仓库从 naiveproxy 源码编译，C API） | ✅ 启动参数 `HostResolverRules`；运行时改映射重建引擎 | `Binaries/ios`（XCFramework）+ `Package.swift`（产品 `Cronet`、`CYLCronet`），Swift 封装 | ✅ iOS 27.2 模拟器实测；真机只编译 | **可行** |
| Flutter | 调用上面两者 | 同 Android / iOS | `packages/flutter/cyl_cronet`（MethodChannel） | ✅ `flutter analyze`、Dart 单元测试、示例 App 测试、Android APK 构建 | **可行** |
| React Native | 调用上面两者 | 同 Android / iOS | `packages/react-native`（NativeModules，TS；iOS 为 Swift） | ✅ TypeScript 编译 + 3 个 JS 测试 + Android 模块编译；iOS 27.2 模拟器实测（App target 需直接依赖 `Cronet`） | **可行** |
| 微信小程序 | `wx.request`（微信客户端网络栈） | ❌ 不可能：不能加载原生代码，域名需在白名单，IP 请求过不了 TLS 校验 | `packages/miniprogram`（同名 API，`setHostMappings` 只告警） | ✅ 4 个 node 测试（模拟 `wx`） | **只能做 API 对齐，没有 Cronet 能力** |
| 鸿蒙 NEXT | 系统 RCP（Remote Communication Kit），不是 Cronet | ✅（按文档）RCP 静态 DNS 规则，端口固定 443 | `packages/harmonyos/cyl_cronet`（ArkTS HAR） | 模拟器上请求和域名映射通过（2026-12-15） | **模拟器验证通过，真机未验证** |

一句话：**Android 和 iOS 的 IP 直连都已在模拟器上实测通过，Flutter / RN 的 iOS 端也已实测；小程序做不到 IP 直连；鸿蒙不用 Cronet，改用系统 RCP，只验证到编译。**

> 2026-12-15：iOS 从官方 107 换成自行编译的 154（[cronet-ios.md](cronet-ios.md)）。下文提到 107 的段落是升级前的记录。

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
  android/maven/                    静态 Maven 仓库：org.chromium.net:* 500.1.0 镜像 + io.github.chenyilong:cyl-curl-networking-cronet:1.101.2
Package.swift                       SPM：Cronet、CYLCronet
ios/Sources/CYLCronet/              iOS 封装（Swift，Objective-C 可调用）
android/                            Gradle 工程，产出 io.github.chenyilong:cyl-curl-networking-cronet 并发布到 Binaries/android/maven
packages/flutter/cyl_cronet/        Flutter 插件
packages/react-native/              React Native 模块
packages/miniprogram/               小程序 npm 包
packages/harmonyos/cyl_cronet/      鸿蒙 HAR
```

### 使用方式

**iOS（SPM）**：`.package(url: "https://github.com/ChenYilong/CYLCURLNetworking.git", from: "1.101.2")`，产品 `Cronet`、`CYLCronet`、`CYLNetworkEngine` 等；需要 Swift tools 6.1。

**Android（Gradle）**：

```kotlin
// settings.gradle.kts
dependencyResolutionManagement {
    repositories {
        google()
        mavenCentral()
        maven("https://raw.githubusercontent.com/ChenYilong/CYLCURLNetworking/master/Binaries/android/maven")
    }
}
// app/build.gradle.kts
dependencies { implementation("io.github.chenyilong:cyl-curl-networking-cronet:1.101.2") }
```

镜像里已包含 Cronet 的全部 `org.chromium.net` 依赖，只剩 `androidx.annotation` 从 Google Maven 拉取。如果要求完全离线，可以改成 `implementation("org.chromium.net:cronet-embedded:500.1.0")` 直接从 Google Maven 拉，两者是同一组文件（SHA-1 一致）。

**Flutter**（git 依赖，指向发布标签；pub.dev 上目前只有 0.3.0）：

```yaml
dependencies:
  cyl_curl_networking:
    git:
      url: https://github.com/ChenYilong/CYLCURLNetworking.git
      path: packages/flutter/cyl_cronet
      ref: 1.101.2
```

插件的 Android 构建会自动把上面的 Maven 地址加进 App 的仓库列表（仓库内用相对路径，`-PcylCronetMavenUrl=` 可覆盖）。iOS 侧通过 Flutter 的 SPM 集成依赖本仓库的 `CYLCronet`，需要 `flutter config --enable-swift-package-manager`。

**React Native**：安装发布版附带的包（npm 不能安装 git 仓库的子目录；npm 仓库可能落后于 GitHub 发布，目前只有 0.3.0）：`npm install https://github.com/ChenYilong/CYLCURLNetworking/releases/download/1.101.2/cyl-curl-networking-react-native-1.101.2.tgz`。Android 和 iOS 都自动链接；iOS 走 Swift Package Manager（[Usage-ReactNative.md](Usage-ReactNative.md)）。

**小程序**：`npm install https://github.com/ChenYilong/CYLCURLNetworking/releases/download/1.101.2/cyl-curl-networking-miniprogram-1.101.2.tgz`，在开发者工具里"构建 npm"。

**鸿蒙**：下载发布版的 `cyl-curl-networking-1.101.2.har`（<https://github.com/ChenYilong/CYLCURLNetworking/releases/download/1.101.2/cyl-curl-networking-1.101.2.har>）放进项目，在 `oh-package.json5` 里写 `"cyl-curl-networking": "file:../libs/cyl-curl-networking-1.101.2.har"`（ohpm 仓库还没有发布）。

### 二进制放 git 的代价

- 现在 `Binaries/` 约 54 MB，`.git` 约 53 MB。SPM 和 Flutter/RN 从 git 安装时都会克隆完整历史，**每升级一次 Cronet，所有使用者的克隆体积都会增加约 30–40 MB**。
- 单文件最大的是 `cronet-bundled-500.1.0.aar`（14 MB），离 GitHub 的 50 MB 警告线还远。
- 版本多了以后，iOS 改回 Release 附件 + `binaryTarget(url:checksum:)`，Android 改为直接依赖 Google Maven，只把 `cylcronet` 自己的 AAR 放在镜像里。API 不用变。

## 各平台验证记录

### 2026-12-15 本机验证（macOS 27.3）

脚本可重复运行，服务器在本机，不依赖外网主机：`scripts/verify-ios/run.sh`、`scripts/verify-android/run.sh`、`scripts/verify-harmonyos/run.sh`。

| 项 | 环境 | 结果 |
| --- | --- | --- |
| `CYLCronet`、`CYLLocalProxy` 编译 | Xcode 27.2，iOS 模拟器与真机 SDK（未签名） | ✅ |
| iOS 启动时映射、POST、302 重定向、证书域名校验、未映射域名、运行时改映射（含 IPv6）、`installIntoSessionConfiguration:` | iOS 27.2 模拟器（XCTest，无宿主 App） | ✅（修复启动映射之后） |
| iOS `CYLLocalProxy` + `WKWebView`（`URLSession` 用例已删除，不再覆盖） | 同上 | ✅ |
| `swift test` | macOS | ❌ 无法运行：`Package.swift` 声明了 macOS，但 Cronet 没有 macOS 切片。测试请在模拟器上跑 |
| Android 单元测试 16 个 | JDK 17.0.21，Gradle 8.14.3 | ✅ |
| Android `cylcronet` IP 直连；`cyllocalproxy` + WebView | Android 15 arm64 模拟器，WebView 124 | ✅（源码构建，不是已发布的 AAR） |
| React Native 模块 iOS：启动前错误码、POST、运行时改映射（`scripts/verify-react-native/run.sh`） | React Native 0.89.0，iOS 27.2 模拟器 | ✅。发现：只按 `spm_dependency` 安装的 App 启动即崩溃（`Cronet.framework` 没有嵌入），需把 `Cronet` 产品加到 App target |
| 鸿蒙 HAR | DevEco Studio 6.0.1 | ✅ 编译通过（只有 syscap 提示类警告） |
| Flutter 插件 iOS：启动映射、POST、运行时改映射（`scripts/verify-flutter/run.sh`） | Flutter 3.47.9 / Dart 3.13.7，iOS 27.2 模拟器 | ✅（当时脚本副本放宽了 `sdk: ^3.14.3`，2026-12-15 起插件本身为 `^3.13.0`；原约束会挡住当时稳定版 Flutter） |

发现并处理的问题：

1. **iOS 启动时的 `hostMappings` 无效**：原实现用实验参数 `HostResolverRules`，Cronet 107 iOS 上不生效（请求报 `-1004`）。改为 `start` 之后调用 `setHostResolverRulesForTesting:`。
2. **`cylcronet` 没有声明任何权限**：App 没有自行声明 `ACCESS_NETWORK_STATE` 时，`CYLCronet.start` 之后直接抛 `SecurityException`。源码和 Flutter / RN 插件已补；**仓库里已发布的 0.1.0 AAR 没有重新构建**。
3. **iOS 改映射不影响已建立的连接**：保持长连接时，改回旧 IP 后请求仍走原连接。
4. **iOS 证书被拒时的错误码是 `-999`（cancelled）**，不是 `-1202`。
5. Flutter、RN 插件和文档里的分支名仍指向已合并的分支，已改为 `master`。

仍未验证（及所需条件）：

| 项 | 缺什么 |
| --- | --- |
| iOS / Android / 鸿蒙真机运行；前后台切换；WebSocket、Cookie | 真机与签名 |
| QUIC / HTTP3 | 支持 QUIC 的测试服务器 |
| 宿主 App 内的 ATS 行为；iOS 17 / 18 | 示例 App 和对应模拟器 |
| 鸿蒙真机上的 RCP 行为（模拟器已于 2026-12-15 验证） | 真机与签名 |

以下各小节是最初（Linux 环境）的记录。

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
- Android：`CylCronetModule.kt` + `CylCronetPackage.kt`，依赖 `io.github.chenyilong:cyl-curl-networking-cronet:1.101.2`；`react-android` 版本由 App 的 RN Gradle 插件提供。
- iOS：`ios/Package.swift`（`Swift/` 模块本体，`ObjC/` 注册宏）。
- 通过：`tsc` 编译、3 个 node 测试（模拟 `react-native`）。Android 模块单独编译通过（见"构建结果"）。
- 当时没验证 iOS 和完整 RN App；2026-12-15 起经 SwiftPM 在模拟器上用完整 App 验证（`scripts/verify-react-native`）。

### 微信小程序（`packages/miniprogram`）

- 小程序不能加载原生库，网络只能走 `wx.request`，所以**没有 Cronet，也做不到 IP 直连**：DNS 由微信客户端解析；请求域名必须在后台"request 合法域名"里；直接请求 IP 会因证书域名不匹配失败。
- 包提供同名 API，`enableHttp2` / `enableQuic` 透传给 `wx.request`；`setHostMappings` 只打印一次告警；`userAgent` 无法设置。
- 需要 HTTPDNS 效果时只能在服务端解决（例如多地域接入、Anycast），不在客户端。
- 通过：4 个 node 测试（模拟 `wx`）。

### 鸿蒙 NEXT（`packages/harmonyos/cyl_cronet`）

- 鸿蒙 NEXT 不运行 Android 代码，Cronet 也没有 OHOS 构建（自己移植需要改 Chromium 的 OHOS 平台层，工作量和 iOS 自维护相当）。
- 改用系统 RCP：`rcp.createSession({ requestConfiguration: { dns: { dnsRules: [{ host, port, ipAddresses }] } } })`，按文档是连接 IP、TLS 仍用 URL 的域名，相当于 Cronet 的 HostResolverRules。
- 最初未编译。2026-12-15 用 DevEco Studio 6.0.1 编译通过，RCP 名称与 SDK 一致；未运行。

## 风险与待办

0. **WebView 流量不经过 Cronet**：WebView 的 HTTPDNS / IP 直连建议用本地 CONNECT 代理（iOS 17+ `proxyConfigurations`、Android `ProxyController`），Cronet 负责原生请求。见 [webview-local-server-research.md](webview-local-server-research.md)；代理已实现为 `CYLLocalProxy`，见 [cyllocalproxy.md](cyllocalproxy.md)。
1. **iOS 版本冻结**（最大风险）：Cronet 107 之后没有官方 iOS 构建。上线前要么接受 2022 年的网络栈和 BoringSSL，要么投入自维护 iOS 封装层。CYLWebViewController 自己的建议（iOS 17+ 用 `proxyConfigurations` + 本地代理）不依赖 Cronet，可以作为 iOS 主方案，Cronet 作为可选插件。
2. iOS 和 Android 的 Cronet 版本相差 48 个大版本，QUIC 版本、行为差异需要在两端分别测试。
3. 包体积：Android 每个 ABI 增加约 3–4 MB（`cronet-bundled` AAR 共 14 MB，四个 ABI），建议 App 用 ABI 拆分；iOS 约 5.8 MB。
4. 已解决：改走 SwiftPM 后 `Cronet` 自动嵌入，不用手动加到 App target。
5. 需要有设备的环境补齐：真机请求、HTTPDNS 切换、前后台、QUIC。
6. 打 tag 后，把文档和配置里的 `master` 换成版本号。修复权限后的 `cylcronet` 需要以新版本号发布（由仓库所有者决定）。

## 构建结果

| 构建 | 环境 | 结果 |
| --- | --- | --- |
| Flutter 示例 App：`flutter build apk --debug --target-platform android-arm64` | Flutter 3.50.3，AGP 9.3.1，Kotlin 2.4.20，compileSdk 36 | ✅ 通过。APK 内含 `lib/arm64-v8a/libcronet.155.0.8059.16.so`（7.3 MB，未压缩），以及 armeabi-v7a（4.4 MB）、x86_64（8.3 MB）的同名库。Cronet 和 `cylcronet` 从仓库内的 `Binaries/android/maven` 解析 |
| React Native Android 模块：`:rncylcronet:compileReleaseKotlin` | 独立 Gradle 工程引入 `packages/react-native/android`，`react-android` 0.79.2，AGP 8.13.2，Kotlin 2.1.21 | ✅ 通过，`CylCronetModule`、`CylCronetPackage` 编译成功。没有在完整 RN App 中构建 |

说明：Maven Central 会把 `react-android` 的 AAR 重定向到 `repo.reactnative.dev`，这台构建机需要允许该域名。
