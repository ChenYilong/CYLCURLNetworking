# Verification / 验证

中英文对照。`ci.yml` 在每个 PR 上跑 Linux 检查（脚本、Android 单元测试、三个包的测试），SonarCloud 分析代码；设备验证在本地。 / `ci.yml` runs the Linux checks on each pull request (scripts, Android unit tests, the three packages' tests) and SonarCloud analyzes it; device verification is local.

Cronet 各平台状态见 [README.md](../README.md) 的平台表。 / Cronet platform state: the table in the README.

## Cronet 层步骤 / Cronet steps

```sh
scripts/verify-ios/run.sh <your booted simulator UDID>   # 模拟器会装入测试根证书 / gets a test root certificate
ANDROID_HOME=... JAVA_HOME=<JDK 17> GRADLE=<gradle 8.14> scripts/verify-android/run.sh <emulator serial>
scripts/verify-flutter/run.sh <your booted simulator UDID>
scripts/verify-react-native/run.sh <your booted simulator UDID>
scripts/verify-harmonyos/run.sh                          # DevEco Studio: compile and package
scripts/verify-harmonyos/run.sh <hdc target>             # + engine tests on an emulator (unverified, docs/Network-Engines-HarmonyOS.md)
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
| RN iOS | `ENGINES=1 scripts/verify-react-native/run.sh <UDID>` | 编译通过，脚本通过（只发 Cronet 模块的请求）/ built and passed on an iOS 27.2 simulator (`8ef257e`); the run sends only the Cronet module's requests |
| Flutter iOS | `ENGINES=1 scripts/verify-flutter/run.sh <UDID>` | 编译通过 / built on an iOS 27.2 simulator (`8ef257e`); 新客户端未发请求 / the new client sent no request |
| Mini program in WeChat | 微信开发者工具打开并调用 / call `new CylHttpClient().newCall(...)` in WeChat DevTools | ✔ 模拟器，对本地服务器（域名校验关闭）；**未在手机上运行** / simulator against a local server (domain check off); **not run on a phone** |

### Android 步骤（Windows PowerShell）/ Android steps (Windows PowerShell)

引擎制品不在 0.3.0 发布版里，先从本仓库发布到 `Binaries\android\maven`。请在仓库副本里做，因为会改动受版本控制的目录；需要 JDK 17、Android SDK/NDK、Gradle 8.14。
The engine artifacts are not in release 0.3.0: publish them from this repository into `Binaries\android\maven` first. Use a copy of the repository, because that directory is tracked. Needs JDK 17, the Android SDK and NDK, and Gradle 8.14.

```powershell
cd <copy>\android
gradle :cylnetworking:publishAllPublicationsToRepoRepository :cylnetworking-curl:publishAllPublicationsToRepoRepository :cylnetworking-cronet:publishAllPublicationsToRepoRepository
```

- Flutter：在 `packages\flutter\cyl_cronet\example\android\gradle.properties` 加 `cylEnginesVersion=0.3.0`，再到 `example` 目录运行 `flutter build apk --release`。 / Add that line, then build in `example`.
- React Native：在应用里 `npm install <copy>\packages\react-native`（或 `npm pack` 的包），在应用的 `android\gradle.properties` 加下面两行，再运行 `.\gradlew.bat assembleRelease`。 / Install the package in an app, add the two lines, build:

```properties
cylEnginesVersion=0.3.0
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
