# Verification / 验证

中英文对照。仓库没有 CI workflow，PR 由 SonarCloud 分析。 / No CI workflow; SonarCloud analyzes pull requests.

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

## 交付给人工的验证 / Hand-off for manual verification (React Native, Flutter, mini program)

静态写成，只跑了下面标 ✔ 的；其余由你在装了对应工具链的机器上执行。 / Written statically; only ✔ ran. The rest runs on a machine with the toolchain. 100 = every command below passes.

| 平台 / Platform | 命令 / Command (macOS or Linux) | PowerShell (Windows) | 状态 / State |
|:---|:---|:---|:---|
| React Native JS | `cd packages/react-native && npm install && npm test` | same | ✔ 11 tests (tsc against a stub of `react-native`) |
| Mini program | `cd packages/miniprogram && npm test` | same | ✔ 9 tests (mocked `wx`) |
| Flutter Dart | `cd packages/flutter/cyl_cronet && flutter pub get && flutter analyze && flutter test` | same | 未跑 / not run |
| RN Android native | `scripts/verify-react-native/run.sh` builds the example; add `cylEnginesVersion=<ver>` to that app's `android/gradle.properties` first, then `./gradlew assembleDebug` in its `android/` | same line in `gradle.properties`, then `.\gradlew.bat assembleDebug` | 未编译 / not compiled |
| Flutter Android native | add `cylEnginesVersion=<ver>` to `packages/flutter/cyl_cronet/example/android/gradle.properties`, then `cd packages/flutter/cyl_cronet/example && flutter build apk` | same | 未编译 / not compiled |
| RN iOS native | copy `ios/Package.engines.swift` over `ios/Package.swift`, then `scripts/verify-react-native/run.sh <simulator UDID>` | macOS only | 未编译 / not compiled |
| Flutter iOS native | copy `ios/cyl_curl_networking/Package.engines.swift` over `Package.swift`, then `scripts/verify-flutter/run.sh <simulator UDID>` | macOS only | 未编译 / not compiled |
| Mini program in WeChat | open `packages/miniprogram` in WeChat DevTools and call `new CylHttpClient().newCall(...)` | same | 未跑 / not run |

`<ver>`: the engine artifacts are not in release 0.3.0; publish them from `android/` to `mavenLocal` first (see [Network-Engines-Android.md](Network-Engines-Android.md)). 同样 iOS 要提交固定的 revision。 / iOS pins a commit.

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
