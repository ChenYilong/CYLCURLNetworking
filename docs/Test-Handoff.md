# Verification / 验证

中英文对照。仓库没有 CI。 / There is no CI.

## 步骤 / Steps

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
| 2026-12-15 | Xcode 27.2, simulator and device SDK | 编译失败 / build fails ([Issues.md](Issues.md) B1–B3); tests not run |
