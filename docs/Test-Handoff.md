# Verification / 验证

中英文对照。`ci.yml` 在每个 PR 上跑 Linux（脚本、Android 单测与模拟器）和 macOS（iOS 模拟器）检查，鸿蒙编译与真机测试只在本地；PR 另由 SonarCloud 分析。 / `ci.yml` checks every pull request (Linux: scripts, Android unit and emulator tests; macOS: iOS simulator); HarmonyOS compile and device tests are local only; SonarCloud also analyzes pull requests.

Cronet 各平台状态见 [README.md](../README.md) 的平台表。 / Cronet platform state: the table in the README.

## Cronet 层步骤 / Cronet steps

```sh
scripts/verify-ios/run.sh <your booted simulator UDID>   # 模拟器会装入测试根证书 / gets a test root certificate
scripts/verify-ios/unit.sh <your booted simulator UDID>  # libcurl 引擎与 Session 引擎测试，本机服务器 / libcurl engine and Session engine tests, local server
ANDROID_HOME=... JAVA_HOME=<JDK 17> GRADLE=<gradle 8.14> scripts/verify-android/run.sh <emulator serial>
scripts/verify-flutter/run.sh <your booted simulator UDID>
scripts/verify-react-native/run.sh <your booted simulator UDID>
scripts/verify-harmonyos/run.sh                          # DevEco Studio: compile and package
scripts/verify-harmonyos/run.sh <hdc target>             # + engine tests on an emulator (tested on an x86_64 emulator; arm64-v8a and real devices never ran)
scripts/verify-harmonyos/host-check.sh                   # no DevEco: static checks on Linux or macOS
```

## Demo

`CYLCURLNetworkingDemo/CYLCURLNetworkingDemo.xcodeproj` 通过 SPM 按版本号引用已发布的包（`verify-ios` 在副本里换成本地包），直接在 Xcode 里运行。`verify-ios` 会构建它并
发一个带 `resolve` 头的请求。The demo uses the released version; `verify-ios` points a
copy at the working tree, builds it and sends one request with a `resolve` header.

## 记录 / Record

| Date | Environment | Result |
|:---|:---|:---|
| 2026-12-15 | Xcode 27.2, iOS 27.2 simulator | Cronet + proxy: 通过 / 3 verification + 8 parser tests pass |
| 2026-12-15 | Android 15 arm64 emulator, JDK 17, Gradle 8.14.3 | 通过 / 16 unit + 2 device tests pass |
| 2026-12-15 | Flutter 3.47.9, iOS 27.2 simulator | 插件通过 / plugin passes (sdk constraint relaxed in the copy; no longer needed) |
| 2026-12-15 | React Native 0.89.0, iOS 27.2 simulator | 模块通过 / module passes (Swift) |
| 2026-12-15 | DevEco Studio 6.0.1 | HAR 编译通过 / compiles; not run |
| 2026-12-15 | HarmonyOS emulator, released 0.3.0 `.har` in an app | 通过：系统 DNS 与映射到真实 IP 均 HTTP 200，映射到 127.0.0.1 连接失败 / passed; the loopback mapping fails to connect |
| 2026-12-15 | Android 15 emulator, 0.3.0 | 通过 / `verify-android`; a Flutter app (pub.dev) and a React Native app (release tarball) get HTTP 200 |
| 2026-12-15 | iOS 27.2 simulator | `verify-ios` 通过，含 `URLRequestConvertible` 用例 / passed, with the `URLRequestConvertible` case |
| 2026-12-15 | Xcode 27.2, simulator and device SDK | 编译失败 / build fails ([Issues.md](Issues.md) B1–B3); tests not run |
| 2026-12-15 | Xcode 27.2, iOS 27.2 simulator (iPhone 17 Pro) | Demo 通过 / demo gets HTTP 200 through `resolve` |
| 2026-12-21 | iOS 27.2 simulator, Xcode 27.2 | 通过 / `verify-ios/run.sh`; `verify-ios/unit.sh` 25 tests (15 `CYLCurlTests`, 10 protocol), 1 skipped (needs internet), also with Thread Sanitizer; `CYL_TEST_LIVE=1`: 25 tests, 3 skipped |
| 2026-12-21 | iOS 26.1 simulator | 仅 `testProxyWithWKWebView` 失败 / only `testProxyWithWKWebView` fails (timeout) |
| 2026-12-22 | iOS 26.5 simulator (CI runner) | 两个 WKWebView 用例在 iOS 27 以下跳过 / both WKWebView cases are skipped below iOS 27 (proxy case fails; the direct control passed once and timed out once); iOS 27.2 runs them |
