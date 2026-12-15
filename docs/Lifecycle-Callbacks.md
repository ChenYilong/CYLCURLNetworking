# Lifecycle and callbacks / 生命周期与回调

## 引擎 / Engine

- 进程内启动一次。 / Start once.
- iOS 没有关闭接口。 / iOS has no shutdown call.
- Android 的 `setHostMappings` 建新引擎；旧引擎无进行中请求时关闭，否则让请求跑完。
  Android builds a new engine; the old one is shut down, or left to finish its running requests.
- iOS 的 `setHostMappings` 同样建新引擎，`start` 之前调用无效。 / iOS also builds a new engine; before `start` it does nothing.
