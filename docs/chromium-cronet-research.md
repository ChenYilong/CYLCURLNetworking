# 调研：将 Chromium 网络栈（Cronet）编译为多端二进制并通过 CYLCURLNetworking 统一分发

> 状态：调研稿 · 日期：2026-12-14 · 目标使用方：CYLWeb
>
> 标记说明：**【待实测】** = 需要在真实构建环境中跑一次才能得出准确数字；**【待核实】** = 依赖外部平台当前政策/版本，落地前需再查官方文档。

---

## 0. 结论先行（TL;DR）

| 问题 | 结论 |
| --- | --- |
| 要编译的是整个 chromium 吗？ | **不是**。只需要 Chromium 的网络栈子集 **Cronet**（`//components/cronet`），它是 Google 官方为 Android / iOS 提供的、可嵌入 App 的 Chromium 网络库（HTTP/2、HTTP/3(QUIC)、Brotli、BoringSSL）。 |
| Android 需要自己编吗？ | **大概率不需要**。Google 在 Google Maven 上官方发布 `org.chromium.net:cronet-embedded` / `cronet-api` / `cronet-fallback`，另有 Play Services 提供的 Cronet。仅当需要**打补丁**（如自定义 DNS/HTTPDNS 钩子）时才需自编。 |
| iOS 需要自己编吗？ | **需要**。Google 早已不再维护对外的 iOS Cronet 预编译包（历史上的 CocoaPods `Cronet` 已停更）【待核实】，必须在 macOS 上从源码构建 `Cronet.framework`，再打成 `XCFramework`。 |
| 编好的库能直接放进本仓库 git 里吗？ | **不建议放进 git 树**。GitHub 单文件 >100 MB 拒收、>50 MB 警告，且 SPM 会克隆整个仓库历史，二进制入库会让每个使用者都下载全部历史版本。**推荐放在本仓库的 GitHub Releases 附件里**（单文件上限 2 GB，不计入仓库体积），由 `Package.swift` 的 `binaryTarget(url:checksum:)` 和 Maven 元数据指向它。 |
| 需要单独的"镜像仓库"吗？ | **不需要镜像 Chromium 源码**（体积远超 GitHub 限制）。只在本仓库保存：Chromium 版本号锁定 + 补丁 + 构建脚本。Android 的 Maven 仓库可用**本仓库的 `gh-pages` 分支**（静态 Maven 布局）或 Maven Central 承载，也无需额外仓库。 |
| SPM / Gradle 能否都在本仓库支持？ | **可以**。`Package.swift` 必须放在仓库根目录；Gradle 侧发布 AAR 到 Maven（Maven Central / gh-pages 静态仓库 / JitPack 三选一，见 §5.3）。 |
| RN / Flutter？ | 以"组件/插件"形式放在 `packages/` 下：RN 用 TurboModule + 替换 RN 底层网络层；Flutter 用 plugin（Android 可直接复用官方 `cronet_http`，iOS 需走 Cronet 的 C API + FFI 或 ObjC 桥）。 |
| 小程序？ | **无法使用 Cronet / 任何原生库**。小程序只能通过宿主提供的 `wx.request` 等 API 联网，WebAssembly 也拿不到 socket。只能提供**同名 API 的 JS 适配层**，保证上层业务代码一致。 |
| 最大的难点 | ① Chromium 构建环境（磁盘 100 GB+、数小时编译、iOS 必须 macOS）；② CI 无法用 GitHub 免费 runner；③ HTTPDNS 等定制需要给 Chromium 打补丁并持续 rebase；④ iOS 静态库方案下 BoringSSL 符号冲突；⑤ CYLWeb 若基于 WKWebView，WebView 自身的流量**无法**直接走 Cronet。 |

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
| 通用 | **C API**（`components/cronet/native`，头文件 `cronet_c.h`，`Cronet_EngineParams` / `Cronet_UrlRequest`…） | `libcronet.so` / 动态库 | 跨平台统一 ABI，适合给 Flutter FFI、RN JSI、C++ 共享层使用 |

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

### 3.4 HTTPDNS 与现有能力的迁移

现有方案是 HTTPDNS 解析出 IP → `LCCurlObject.IPs` → curl 直连。Cronet 对应能力较弱：

| 方案 | 可行性 | 问题 |
| --- | --- | --- |
| 实验参数 `HostResolverRules`（`MAP host ip`） | 可用，无需改源码 | **引擎级**配置，非按请求；IP 变化需重建 Engine（代价大） |
| IP 直连 + `Host` 头 | 不推荐 | HTTPS 下 SNI / 证书校验出错 |
| **给 Chromium 打补丁**，在 `HostResolver` 增加外部解析回调并暴露到 Java/ObjC/C API | 最佳体验 | 需要长期维护补丁，每次升 Chromium 都要 rebase |
| 放弃 HTTPDNS，依赖 Cronet 自身 DNS（含 DoH） | 最简单 | 需评估国内劫持场景 |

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

## 6. 备选方案对比（是否一定要 Chromium）

| 方案 | HTTP/3 | 双端一致 | 包体增量 | 构建复杂度 | HTTPDNS | 结论 |
| --- | --- | --- | --- | --- | --- | --- |
| **Cronet（本调研）** | ✅ | ✅ | iOS 动态库约 10 MB 级/架构、Android 每 ABI 数 MB【待实测】 | 很高（iOS 自编） | 需补丁或引擎级规则 | 需要 QUIC 与强一致性时选择 |
| 升级 libcurl 8.x（+ nghttp2 / ngtcp2 / nghttp3 + BoringSSL/quictls） | ✅（实验性渐成熟） | ✅ | 2–5 MB | 中（普通交叉编译，CI 免费 runner 可承担） | ✅ `CURLOPT_RESOLVE` 原生支持，与现有设计一致 | **改造成本最低**，可作为第一阶段 |
| 平台原生（URLSession / OkHttp） | iOS 15+ URLSession 支持 HTTP/3；OkHttp 默认无 | ❌ | 0 | 低 | 各自实现 | 最轻，但双端行为不一致 |

建议：**阶段一**先把现有 libcurl 升级并 XCFramework 化、补齐 SPM/Gradle/RN/Flutter/小程序的统一 API 与分发管线（这部分与 Cronet 无关、必须做）；**阶段二**在统一 API 之下新增 Cronet 后端，可按端灰度切换。

---

## 7. 实施路线（建议）

| 阶段 | 内容 | 产出 / 验收 |
| --- | --- | --- |
| P0 调研验证（1–2 周） | 在自托管机器上跑通 Android/iOS Cronet 构建；记录磁盘、时长、产物体积；Android 先直接用 Google Maven 版本验证 | 构建脚本 + 实测数据回填本文【待实测】项 |
| P1 分发骨架（1–2 周） | 根目录 `Package.swift`（先用现有 curl 的 XCFramework 验证 binaryTarget 流程）、Android 模块 + 发布到所选 Maven、Release CI | CYLWeb 能通过 SPM / Gradle 拉取 |
| P2 统一 API（2–3 周） | iOS/Android 封装层 API 对齐；RN、Flutter、小程序适配包 | 各端 Demo |
| P3 Cronet 后端（3–4 周） | iOS `Cronet.xcframework` 接入；HTTPDNS 方案定型（规则 or 补丁）；NetLog、指标上报 | 与 curl 后端 A/B 对比数据 |
| P4 运维 | Chromium 版本季度升级、补丁 rebase、安全通告跟进、License 自动生成 | 升级 Runbook |

---

## 8. 待决问题

1. CYLWeb 中需要被 Cronet 覆盖的流量具体是哪些（Native 接口 / 资源预取 / WebView 本身）？这决定了收益上限（见 §3.5）。
2. 是否必须保留 HTTPDNS？若必须，是否接受维护 Chromium 补丁？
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
