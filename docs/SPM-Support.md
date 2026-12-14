# Swift Package Manager

**Cronet 层支持：`Package.swift` 提供 `Cronet`、`CYLCronet`、`CYLLocalProxy`（见 [README.md](../README.md)）。**
**Supported for Cronet: `Package.swift` provides those products.**

**旧 libcurl 层不支持。 / The legacy libcurl layer is not in the package.**

| 中文 | English |
|:---|:---|
| `libcurl.a` 和三个 `.framework` 是胖二进制，需改为 XCFramework | The fat binaries must become XCFrameworks |
| 缺 arm64 模拟器切片，需要重新编译或替换来源 | An arm64 simulator slice must be built or sourced |
| 头文件用引号互相引用，需整理公开头文件目录 | Public headers need their own layout |
| 阿里云 SDK 能否重新分发待确认 | Redistribution of the Aliyun SDKs must be checked |

前置：先解决 [Issues.md](Issues.md) 的编译阻塞项。 / Fix the build blockers first.
