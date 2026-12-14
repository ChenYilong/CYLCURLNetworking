# Verification / 验证

中英文对照。仓库没有 CI workflow，PR 由 SonarCloud 分析。 / No CI workflow; SonarCloud analyzes pull requests.

Cronet 各平台状态见 [README.md](../README.md) 的平台表。 / Cronet platform state: the table in the README.

## Cronet 层步骤 / Cronet steps

```sh
scripts/verify-ios/run.sh <your booted simulator UDID>   # 模拟器会装入测试根证书 / gets a test root certificate
ANDROID_HOME=... JAVA_HOME=<JDK 17> GRADLE=<gradle 8.14> scripts/verify-android/run.sh <emulator serial>
scripts/verify-flutter/run.sh <your booted simulator UDID>
scripts/verify-react-native/run.sh <your booted simulator UDID>
scripts/verify-harmonyos/run.sh                          # DevEco Studio
```

## 旧 libcurl 层步骤 / Legacy libcurl steps

```sh
rsync -a --exclude '._*' --exclude .git ./ /tmp/xpr/cylcurl/
cd /tmp/xpr/cylcurl/CYLCURLNetworkingDemo
xcodebuild -project CYLCURLNetworkingDemo.xcodeproj -target CYLCURLNetworkingDemo \
  -sdk iphonesimulator CODE_SIGNING_ALLOWED=NO SYMROOT="$PWD/../build" build
```

单元测试目标 `CYLCURLNetworkingDemoTests` 访问在线站点 `dou.bz` 并固定等待。
The unit test target calls the live host `dou.bz` and sleeps.

## 记录 / Record

| Date | Environment | Result |
|:---|:---|:---|
| 2026-12-15 | Xcode 27.2, iOS 27.2 simulator | Cronet + proxy: 通过 / 3 verification + 8 parser tests pass |
| 2026-12-15 | Android 15 arm64 emulator, JDK 17, Gradle 8.14.3 | 通过 / 16 unit + 2 device tests pass |
| 2026-12-15 | Flutter 3.47.9, iOS 27.2 simulator | 插件通过 / plugin passes (sdk constraint relaxed in the copy) |
| 2026-12-15 | React Native 0.89.0, iOS 27.2 simulator | 模块通过 / module passes (Swift) |
| 2026-12-15 | DevEco Studio 6.0.1 | HAR 编译通过 / compiles; not run |
| 2026-12-15 | Xcode 27.2, simulator and device SDK | 编译失败 / build fails ([Issues.md](Issues.md) B1–B3); tests not run |
