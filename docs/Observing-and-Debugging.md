# Logging and debugging / 日志与调试

中英文对照。 / Chinese and English.

## ALNLogger

- `DEBUG` 编译默认开启全部日志，其它编译默认关闭。 / All logs are on in `DEBUG` builds, off otherwise.
- 级别 / levels: `Info`, `Debug`, `Error`. 域 / domains: `LOG_CURL`, `LOG_NETWORK`, `LOG_STORAGE`, `LOG_IM`,
  `LOG_DEFAULT`.

```objc
[ALNLogger setAllLogsEnabled:YES];
[ALNLogger removeLoggerDomain:ALNLoggerDomainCURL];
[ALNLogger setLoggerLevelMask:ALNLoggerLevelError];
```

## 看到什么 / What you see

- `LOG_CURL`：每个请求的等价 `curl` 命令（`-[LCCurlObject cURLCommand]`）。 / The equivalent `curl` command per request.
- `LOG_NETWORK`：路径、耗时、响应或错误。 / Path, duration, response or error.

**注意 / Warning:** 这些日志含请求头、请求体和响应体，分享前先脱敏。
These logs contain headers, request bodies and responses; redact before sharing.

## 错误 / Errors

错误域 `CYLCURLNetworkingErrorDomain`：传输失败时 `code` 是 `CURLcode`；HTTP 状态码不在 200–203 时是
`NSURLErrorBadServerResponse`。
In that domain, `code` is a `CURLcode` for transport failures and `NSURLErrorBadServerResponse` for other statuses.
