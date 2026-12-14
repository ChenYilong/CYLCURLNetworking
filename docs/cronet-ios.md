# Cronet for iOS

Chromium 网络栈（Cronet）的 iOS 二进制，以 XCFramework 形式通过 SPM 分发。背景见 [chromium-cronet-research.md](chromium-cronet-research.md)。
The iOS build of Cronet, distributed as an XCFramework through SPM.

## 当前版本

| 项 | 值 |
| --- | --- |
| Cronet 版本 | **154.0.8037.49** |
| 来源 | 从 [SagerNet/naiveproxy](https://github.com/SagerNet/naiveproxy) 提交 `7078e4ca`（BSD 许可）**自行编译**；Google 官方在 M108 停止构建 iOS Cronet |
| 本仓库的改动 | 一处链接修正：`base/features.cc` 在 iOS 上不再调用没有编译进来的 `MessagePumpKqueue::InitializeFeatures` |
| 切片 | `ios-arm64`、`ios-arm64_x86_64-simulator` |
| 最低系统 | **iOS 15** |
| 接口 | 只有 C API（`Cronet_*`，263 个导出函数）。**没有** Objective-C 的 `Cronet` 类 |
| 形式与大小 | 动态 framework；`Binaries/ios/Cronet.xcframework` 约 20 MB；许可证在 framework 内的 `LICENSE` |

注意 / Limits:

- 这不是 Google 发布的二进制：安全更新要靠跟进 naiveproxy 后重新编译。 / Updates mean rebuilding.
- framework 内的 `LICENSE` 汇总了 Chromium 和链接进来的第三方组件许可；perfetto 和 protobuf 在精简源码树里没有许可文件，只写了许可名和链接。 / Third-party notices are in `LICENSE`; two are links only.
- 真机只编译过，没有运行过。 / Built for devices, not run on one.

## 安装（SPM）

```swift
.package(url: "https://github.com/ChenYilong/CYLCURLNetworking.git", branch: "master")
// target dependency:
.product(name: "CYLCronet", package: "CYLCURLNetworking")
```

动态 framework，SPM 会自动嵌入。React Native 还要把 `Cronet` 产品加到 App target（[Usage-ReactNative.md](Usage-ReactNative.md)）。

## 用法（`CYLCronet`，Swift）

```swift
let options = CYLCronetOptions()
options.hostMappings = ["api.example.com": "203.0.113.10"]
CYLCronet.start(options: options)

CYLCronet.request(url: "https://api.example.com/ping", method: "GET", headers: nil, body: nil) { response, error in }
CYLCronet.setHostMappings(["api.example.com": "203.0.113.11"])   // HTTPDNS 结果变化时
```

Objective-C 用 `@import CYLCronet;`：`startWithOptions:`、`setHostMappings:`、`requestWithURL:method:headers:body:completion:`。

行为 / Behaviour:

- `request` 返回 `CYLCronetTask`，可 `cancel()`。`start` 之前返回 nil，错误域 `CYLCronet`、code 1。
- 网络错误在 `NSURLErrorDomain`（证书域名不符 `-1202`，解析失败 `-1003`，取消 `-999`，60 秒没有进展 `-1001`）。
  `userInfo[CYLCronet.netErrorKey]` 是 Chromium 错误码，`NSUnderlyingErrorKey` 是原始错误。107 版对证书错误给 `-999`。
- 默认 `User-Agent` 是 `Cronet/<版本>`。
- Cookie 自动保存在 `HTTPCookieStorage.shared` 并随请求发送，重定向时也一样。**没有 HTTP 缓存**（107 版经 `URLSession` 时
  有 `URLCache`）。重定向自动跟随。带 body 但没有 `Content-Type` 时按 `application/octet-stream` 发送。
- `setHostMappings` 会**新建一个引擎**（和 Android 一样）：进行中的请求在旧引擎上完成，之后的请求用新映射、新连接。
- 响应头名全小写时（HTTP/2）改写为 `Content-Type` 这种写法。Objective-C 里按其它大小写查找（旧版不区分大小写）会取不到。
- SNI 与证书校验仍按原域名。单个请求的 `resolve` / `connectTo` 头见 [CYLCURLNetworking.md](CYLCURLNetworking.md)。
- 0.1（Cronet 107）的 `install(into:)`（接管 `URLSession`）**已删除**：154 没有对应实现。需要让系统网络栈走 IP 直连时用 [CYLLocalProxy](cyllocalproxy.md)。

需要直接用 C API 时 `import Cronet`。

## 重新编译 / 升级

```bash
scripts/cronet-ios/build_from_source.sh <工作目录>            # 默认编译三个切片并打包
NAIVE_REF=<分支或提交> scripts/cronet-ios/build_from_source.sh <工作目录>
```

需要 macOS、Xcode、约 15 GB 空间；产物在 `<工作目录>/out/Cronet.xcframework`。然后替换 `Binaries/ios/Cronet.xcframework`，
跑 `scripts/verify-ios/run.sh`，并更新本页版本号。二进制在 git 里，每次升级都会让仓库变大。

`Binaries/ios/Cronet-Static.xcframework.zip` 和 `checksums.txt` 是旧的 107 官方包，`Package.swift` 不使用它们；
`scripts/cronet-ios/package_prebuilt.py` 只用于重做 107。

## 版本核查与 107 的历史（2026-12-15）

方法：直接列出 Google 公开桶 `gs://chromium-cronet/ios/`（即社区文章《iOS 集成 Cronet 方法和测试过程》用 `gsutil` 挑版本的做法；这里用无需登录的 JSON 接口 `https://storage.googleapis.com/storage/v1/b/chromium-cronet/o?prefix=ios/&delimiter=/`）。

| 版本 | 生成日期 | 性质 |
| --- | --- | --- |
| **107.0.5304.114**（本仓库此前使用） | 2022-11-11 | M107 稳定分支，**最新的稳定版构建** |
| 108.0.5325.0（版本号最大） | 2022-09-27 | M108 主干快照（补丁号 0）；iOS 从未进入 M108 稳定分支（Android 的 M108 稳定版从 5359 起） |
| 114.0.5735.140、116.0.5820.0（文章提到） | — | 版本号**高于** 107，但桶里已不存在（HTTP 404），见 [chromium-cronet-research.md](chromium-cronet-research.md) 附录 |

`experimental/ios/` 只有 77.x 等旧版本。如需改用 108.0.5325.0：`scripts/cronet-ios/package_prebuilt.py --version 108.0.5325.0`（二进制进 git，仓库会再增大约 30–40 MB）。

与该文章的做法差异：文章用 `lipo` 把真机与 Intel 模拟器合成一个胖二进制，因此没有 arm64 模拟器切片；本仓库打成 XCFramework，真机 arm64、模拟器 arm64 和 x86_64 可以并存。
