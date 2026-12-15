# Known issues / 已知问题

范围：旧 libcurl 层；Cronet 层的风险见 [cross-platform-feasibility.md](cross-platform-feasibility.md)。
Scope: the legacy libcurl layer only.

2026-12-15。编译项用 Xcode 27.2 验证，其余来自阅读代码。 / Build rows were checked with Xcode 27.2, the rest by reading
code. 状态 / status: `TODO` 全部未修复 / none fixed.

## 编译阻塞 / Build blockers

2026-12-15 起 Demo 改为使用 Swift 包的 Swift 应用，旧 Demo 工程和它那份源码已删除（git 历史里有）。下面三项是旧工程的记录；
现在没有任何工程编译旧层。 / Since 2026-12-15 the demo is a Swift app on the package; the old project and its copy of the
sources are gone (git history has them). B1–B3 describe that project; nothing builds the legacy layer now.

按出现顺序；修掉一个才看得到下一个。 / In order of appearance; each hides the next.

| # | 中文 | English |
|:---|:---|:---|
| B1 | 部署版本 10.3 低于 Xcode 支持范围 | Deployment target 10.3 is below Xcode's supported range |
| B2 | 两个 `Info.plist` 冲突：库的 plist 被当作资源 | `Multiple commands produce … Info.plist` |
| B3 | `AVHTTPClient.m:41` 引用私有头 `netinet6/in6.h` | `AVHTTPClient.m:41` imports a private header |

B1、B2 只在临时副本里绕过（部署版本 15.0、去掉该资源）；B3 之后的错误未知。
B1 and B2 were bypassed in a temporary copy only; what follows B3 is unknown.

另外：`libcurl.a` 没有 arm64 模拟器切片（按架构列表判断，未实测链接）。
Also, `libcurl.a` lists no arm64 simulator slice (judged from `lipo`, linking not reached).

## 代码缺陷 / Defects

| # | 中文 | English |
|:---|:---|:---|
| D1 | `-new` 的超时为 0；`+sharedInstance` 未在头文件声明 | `-new` has no timeout; `+sharedInstance` is not declared |
| D2 | 请求失败且 `block` 为 `nil` 时崩溃 | A `nil` block crashes on failure |
| D3 | 基地址写死为 `maps.google.com` | Base URL hard-coded |
| D4 | `applicationId`、`sessionToken` 不生效 | `applicationId` and `sessionToken` have no effect |
| D5 | SSL Pinning 是空实现 | `pinSSLIfNeeded` does nothing |
| D6 | HTTPDNS 账号 ID 写在源码和测试中 | HTTPDNS account IDs are in the sources and tests |
| D7 | `clearCacheMoreThanDays:` 总是返回 `NO` | Always returns `NO` |
| D8 | Last-Modified 记录未持久化 | Last-Modified record is not persisted |
| D9 | ~~源码有两份~~ 2026-12-15 删除 Demo 副本 | ~~Sources are duplicated~~ Demo copy removed |
| D10 | 仓库没有 `LICENSE` | No `LICENSE` file |
