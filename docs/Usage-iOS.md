# iOS usage, legacy libcurl layer / iOS 使用说明（旧 libcurl 层）

Cronet 用法见 [cronet-ios.md](cronet-ios.md)。 / For Cronet see that page.

旧层目前没有工程可编译；新代码请用 [CYLCURLNetworking.md](CYLCURLNetworking.md)，示例见 `CYLCURLNetworkingDemo/`。
No project builds the legacy layer; new code uses the Swift module, see the demo.

中英文对照：每段先中文，后英文。 / Chinese first, English second.

接口以 `CYLCURLNetworking/CYLCURLNetworking.h` 为准。以下内容来自阅读代码，尚未在设备上验证（见 [Issues.md](Issues.md)）。
The header is the reference. This page comes from reading the code; it is not verified on a device.

## 请求 / Requests

```objc
CYLCURLNetworking *client = [CYLCURLNetworking new];
client.timeoutInterval = 15; // 必须设置，默认 0 = 不超时 / set it: the default 0 means no timeout

[client getObject:@"https://example.com/items" withParameters:@{@"page": @1}
            block:^(id object, NSError *error) { }];
[client postObject:@"https://example.com/items" withParameters:@{@"name": @"a"}
             block:^(id object, NSError *error) { }];
[client putObject:@"https://example.com/items/1" withParameters:@{@"name": @"b"} sessionToken:nil
            block:^(id object, NSError *error) { }];
[client deleteObject:@"https://example.com/items/1" withParameters:nil
               block:^(id object, NSError *error) { }];
```

- `block` 不能传 `nil`：失败路径直接调用它。 / Never pass `nil`: the failure path calls it unchecked.
- 相对路径拼到写死的 `https://maps.google.com`，请传完整 URL。 / Relative paths resolve against a hard-coded base URL;
  pass full URLs.
- POST / PUT 的参数编码为 JSON。 / POST and PUT bodies are JSON.
- 仅 200–203 算成功。 / Only 200–203 succeed.
- 网络回调在后台队列，读缓存回调在主队列；更新 UI 前切回主队列。 / Network callbacks run on a background queue,
  cache callbacks on the main queue.

## 缓存策略 / Cache policies

```objc
[client getObject:url withParameters:nil policy:kALNCachePolicyNetworkElseCache maxCacheAge:3600
            block:^(id object, NSError *error) { }];
```

| Policy (`kALNCachePolicy…`) | 中文 | English |
|:---|:---|:---|
| `IgnoreCache` | 只走网络，不保存 | Network only, not saved |
| `CacheOnly` | 只读缓存 | Cache only |
| `NetworkOnly` | 走网络并保存 | Network, saved |
| `CacheElseNetwork` | 缓存失败再走网络 | Cache, then network on miss |
| `NetworkElseCache` | 网络失败再读缓存 | Network, then cache on error |
| `CacheThenNetwork` | 回调两次：缓存、网络 | Block called twice |

`maxCacheAge <= 0` 视为缓存未命中。 / `maxCacheAge <= 0` is always a cache miss.

## Last-Modified

`client.isLastModifyEnabled = YES;`：GET 带 `If-Modified-Since`，304 时返回缓存。记录只在内存中。
GET sends `If-Modified-Since` and a 304 returns the cached body. The record is kept in memory only.

## 底层请求 / Low level

`curlWithPath:parameters:method:` 构造 `LCCurlObject`，再用 `performCurl:success:failure:` 执行。
Build an `LCCurlObject`, then run it with `performCurl:success:failure:` (`wait:YES` blocks the caller).

## HTTPDNS

创建请求时向阿里云 HTTPDNS 取缓存 IP，并通过 `CURLOPT_RESOLVE` 使用；账号 ID 写在 `+initialize` 中。
Cached IPs from Aliyun HTTPDNS are applied with `CURLOPT_RESOLVE`; the account ID is set in `+initialize`.
