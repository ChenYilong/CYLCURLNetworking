# Verification / 验证

中英文对照。`ci.yml` 在每个 PR 上跑 Linux（脚本、Android 单测与模拟器、三个包的测试）和 macOS（iOS 模拟器）检查，鸿蒙编译与真机测试以及两个 iOS 桥（verify-react-native、verify-flutter）只在本地；PR 另由 SonarCloud 分析。 / `ci.yml` checks every pull request (Linux: scripts, Android unit and emulator tests, the three packages' tests; macOS: iOS simulator); HarmonyOS compile and device tests and the two iOS bridges (verify-react-native, verify-flutter) are local only; SonarCloud also analyzes pull requests.

Cronet 各平台状态见 [README.md](../README.md) 的平台表。 / Cronet platform state: the table in the README.

## Cronet 层步骤 / Cronet steps

```sh
scripts/verify-ios/run.sh <your booted simulator UDID>   # 模拟器会装入测试根证书 / gets a test root certificate
scripts/verify-ios/unit.sh <your booted simulator UDID>  # libcurl 引擎与 Session 引擎测试，本机服务器 / libcurl engine and Session engine tests, local server
ANDROID_HOME=... JAVA_HOME=<JDK 17> GRADLE=<gradle 8.14> scripts/verify-android/run.sh <emulator serial>
scripts/verify-flutter/run.sh <your booted simulator UDID> [libcurl|cronet]        # 默认 / default libcurl
scripts/verify-react-native/run.sh <your booted simulator UDID> [libcurl|cronet]
# env: CYL_VERIFY_PORT=<port>（默认 / default 18443）, ENGINES=0（不开引擎 / engines off）
scripts/verify-harmonyos/run.sh                          # DevEco Studio: compile and package
scripts/verify-harmonyos/run.sh <hdc target>             # + engine tests on an emulator (tested on x86_64 and arm64-v8a emulators; real devices never ran)
scripts/verify-harmonyos/host-check.sh                   # no DevEco: static checks on Linux or macOS
```

## React Native、Flutter、小程序的验证 / Verification of React Native, Flutter and the mini program

2026-12-23，Windows 11。100 = 下表全部通过。 / 2026-12-23, Windows 11. 100 = every row passes.

| 平台 / Platform | 命令 / Command | 状态 / State |
|:---|:---|:---|
| React Native JS | `cd packages/react-native && npm install && npm test` | ✔ 17 |
| Mini program | `cd packages/miniprogram && npm test` | ✔ 12（模拟的 / mocked `wx`） |
| Flutter Dart | `cd packages/flutter/cyl_cronet && flutter pub get && flutter analyze && flutter test` | ✔ 14，analyze 无问题 / clean (Flutter 3.50.0) |
| Flutter Android | 见下 / below, `flutter build apk --release` | ✔ API 34 模拟器上跑通 / ran on an API 34 emulator (R8) |
| RN Android | 见下 / below, `gradlew assembleRelease` | ✔ React Native 0.89.1 与 0.79.2（0.79 需 Kotlin 2.1.21），同上 / same; 0.79 needs Kotlin 2.1.21 |
| RN iOS | `scripts/verify-react-native/run.sh <UDID> libcurl`，再跑 `cronet` / then `cronet` | ✔ iOS 27.2 模拟器，合并后的代码（`e4119cc`）/ iOS 27.2 simulator on the merged code: libcurl 13/13、Cronet 13/13 |
| Flutter iOS | `scripts/verify-flutter/run.sh <UDID> libcurl`，再跑 `cronet` / then `cronet` | ✔ 同上 / same: libcurl 14 tests，Cronet 14 tests |
| RN iOS reload | `MODE=reload scripts/verify-react-native/run.sh <UDID> libcurl`，再跑 `cronet` / then `cronet` | ✔ 真实 reload（Debug 版 + Metro，`DevSettings.reload()`），请求进行中：服务器看到连接被关闭，新 client 与 cancel 通过 / a real reload (Debug build and Metro) with a request in flight: the server saw the connection close, then a new client and a cancel pass; libcurl and Cronet |
| Flutter iOS restart | `MODE=restart scripts/verify-flutter/run.sh <UDID> libcurl`，再跑 `cronet` / then `cronet` | ✔ 真实 hot restart（`flutter run --machine`，`app.restart` 完全重启），请求进行中：服务器看到连接被关闭，新 client 与 cancel 通过 / a real full hot restart with a request in flight: the server saw the connection close, then a new client and a cancel pass; libcurl and Cronet |
| RN reload、Flutter restart（Android） / on Android | `scripts/verify-bridge-reload/run.sh`（`prepare`、`build`，再 `run <dir> <serial> rn` 与 `flutter` / then `run` once for each） | ✔ API 34 模拟器，React Native 0.89.1 与 Flutter，okhttp、libcurl、Cronet：请求进行中 reload / restart，服务器看到旧连接被关闭，新一轮的请求与 cancel 通过 / on an API 34 emulator, all three engines: with a request in flight the server saw the old connection close, and the new run's calls and cancel pass; passed again on 2026-12-30 with the released 1.101.2 engines (`boots=7 problems=0` for each framework) / 2026-12-30 用 1.101.2 引擎再次通过 |
| Mini program in WeChat | 微信开发者工具打开并调用 / call `new CylHttpClient().newCall(...)` in WeChat DevTools | ✔ 模拟器，对本地服务器（域名校验关闭）；**未在手机上运行** / simulator against a local server (domain check off); **not run on a phone** |

iOS 结果在合并后的代码（`e4119cc`，含 PR #28、#29、#30、#31）上得到，不再叠加任何补丁。两个 iOS 清单固定在 `bd8fc87`（`scripts/verify-bridges/pin.sh` 检查它能从 GitHub 解析）；1.101.2 起两个清单是 `exact: "1.101.2"`；运行脚本把固定换成工作副本。每个 trait 的用例数含新增的“Cookie 共享”用例。未运行：真机 iPhone。
The iOS results come from the merged code (`e4119cc`, with PRs #28, #29, #30 and #31), with nothing laid over it. Both iOS manifests pinned `bd8fc87` then (`scripts/verify-bridges/pin.sh` checked that it resolves from GitHub); since 1.101.2 they say `exact: "1.101.2"`, which resolves once the tag exists; the run scripts swap the pin for the working copy. The case counts include the new cookies-shared case. Not run: a real iPhone.

### Android 步骤（Windows PowerShell）/ Android steps (Windows PowerShell)

引擎制品随 1.101.2 及之后的发布版提供（0.3.0 没有）。只有测试比发布版更新的源码时，才需先从本仓库发布到 `Binaries\android\maven`。请在仓库副本里做，因为会改动受版本控制的目录；需要 JDK 17、Android SDK/NDK、Gradle 8.14。
The engine artifacts are in release 1.101.2 and later (not in 0.3.0). Only when you test source newer than a release, publish them from this repository into `Binaries\android\maven` first. Use a copy of the repository, because that directory is tracked. Needs JDK 17, the Android SDK and NDK, and Gradle 8.14.

```powershell
cd <copy>\android
gradle :cylnetworking:publishAllPublicationsToRepoRepository :cylnetworking-curl:publishAllPublicationsToRepoRepository :cylnetworking-cronet:publishAllPublicationsToRepoRepository
```

- Flutter：在 `packages\flutter\cyl_cronet\example\android\gradle.properties` 加 `cylEnginesVersion=1.101.2`，再到 `example` 目录运行 `flutter build apk --release`。 / Add that line, then build in `example`.
- React Native：在应用里 `npm install <copy>\packages\react-native`（或 `npm pack` 的包），在应用的 `android\gradle.properties` 加下面两行，再运行 `.\gradlew.bat assembleRelease`。 / Install the package in an app, add the two lines, build:

```properties
cylEnginesVersion=1.101.2
cylCronetMavenUrl=file:///C:/path/to/copy/Binaries/android/maven
```

“Windows / other” 没有指定平台和技术栈，没有为它写代码。 / "Windows / other" named no platform or stack, so no code was written for it.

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
| 2026-12-22 | iOS 26.5 simulator (CI runner) | 两个 WKWebView 用例当时在 iOS 27 以下跳过（2026-12-24 起只在 iOS 26 跳过） / both WKWebView cases were skipped below iOS 27 (proxy case failed; the direct control passed once and timed out once); 2026-12-24: only iOS 26 skips them now, see the rows below |
| 2026-12-24 | iOS 17.5 simulator | 两个 WKWebView 用例通过 / `testWKWebViewWithoutProxy` and `testProxyWithWKWebView` pass (with the skip taken out) |
| 2026-12-24 | iOS 26.5 simulator (own, 23F77) | 经 `CYLLocalProxy`、自写 Python CONNECT 代理、`URLSession` 的本地 CA 页面，以及经两个代理的 `example.com`，全部通过；两个 WKWebView 用例重复 10 次通过，完整 `run.sh` 187 用例 161 通过 0 失败；更早两次在机器负载 400 以上时两个用例（含直连）都失败（页面 commit 后不 finish），所以原因在 WebKit 或模拟器，不在 `CYLLocalProxy`；两个用例只在 iOS 26 跳过，`testProxyWithWKWebViewPublicHost`（`CYL_TEST_LIVE=1`）在那里运行；**没有在真机上测试**。/ all of: the test CA page through `CYLLocalProxy`, through a plain Python CONNECT proxy and through `URLSession`, and `example.com` through both proxies, pass; both WKWebView cases passed 10 of 10 repeated runs and in a full `run.sh` (187 cases, 161 passed, 0 failed); in two earlier runs under a machine load above 400 both cases, the direct one too, failed (the page commits, never finishes), so it is WebKit or the simulator, not `CYLLocalProxy`. The two cases are skipped on iOS 26 only; `testProxyWithWKWebViewPublicHost` (`CYL_TEST_LIVE=1`) runs there. **No real iPhone was tested.** |
| 2026-12-23 | iOS 27.2 simulator, `c9fc36c` + PR #29 (`5c2d1ef`) | React Native：libcurl 12/12、Cronet 12/12；Flutter：libcurl 13/13、Cronet 通过 / passed |
| 2026-12-24 | iOS 27.2 simulator, merged code `e4119cc` | React Native：libcurl 13/13、Cronet 13/13；Flutter：libcurl 14、Cronet 14 tests（已合并代码上的第一次 Cronet 运行 / the first Cronet run on merged code）；reload 与 restart 检查通过 / the reload and restart checks pass (both engines) |
