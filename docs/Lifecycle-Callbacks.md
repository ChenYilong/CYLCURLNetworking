# Lifecycle and callbacks / 生命周期与回调

## 引擎 / Engine

- 进程内启动一次。iOS 在主线程调用 `startWithOptions:`。 / Start once; on iOS call it on the main thread.
- iOS 没有关闭接口。 / iOS has no shutdown call.
- Android 的 `setHostMappings` 建新引擎；旧引擎无进行中请求时关闭，否则让请求跑完。
  Android builds a new engine; the old one is shut down, or left to finish its running requests.
- iOS 的 `setHostMappings` 用 `setHostResolverRulesForTesting:`（非稳定接口），`start` 之前调用无效。
  iOS uses that unstable Cronet call; before `start` it does nothing.
- iOS 改映射只影响新连接。 / On iOS a new mapping applies to new connections only.

## 回调线程 / Callback threads

| | 线程 / Thread |
|:---|:---|
| iOS `CYLCronet` | 后台队列 / background queue |
| Android `CYLCronet` | 缓存线程池 / cached thread pool |
| Flutter | 回到主线程后回复 / answered on the main thread |

## 本地代理 / Local proxy

- iOS：回到前台时重建监听，优先原端口；端口变化时在主队列回调 `portDidChange`，需再次 `apply(to:)`。
  iOS restarts the listener in the foreground; on a new port, call `apply(to:)` again from `portDidChange`.
- iOS：`start` 的完成回调在主队列，`connectionLogger` 在代理队列。 / Completion on main, logger on the proxy queue.
- `stop` 不会立即断开已建立的隧道（iOS）。 / On iOS `stop` leaves open tunnels running.
