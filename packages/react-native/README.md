# cyl-curl-networking-react-native

[EN] Native HTTP requests for React Native on Android and iOS from the CYLCURLNetworking project: IP direct connection (HTTPDNS) with the host name kept in the URL, so SNI and certificate checks stay correct, and an OkHttp-style client (`createClient`) with a switchable engine. Android needs `cylEnginesVersion` for the engines, iOS the environment variable `CYL_NETWORKING_ENGINES`; iOS is Swift Package Manager only. The package is a GitHub release file: install the `cyl-curl-networking-react-native-<version>.tgz` of the version you want from <https://github.com/ChenYilong/CYLCURLNetworking/releases>, with `npm install <the file's address>`.

[CN] React Native（Android、iOS）的原生 HTTP 请求，来自 CYLCURLNetworking 项目：IP 直连（HTTPDNS），URL 保留域名，SNI 与证书校验照常；另有可切换引擎的 OkHttp 风格客户端（`createClient`）。Android 用 `cylEnginesVersion` 开启引擎，iOS 用环境变量 `CYL_NETWORKING_ENGINES`；iOS 只支持 Swift Package Manager。安装：到 <https://github.com/ChenYilong/CYLCURLNetworking/releases> 取所需版本的 `cyl-curl-networking-react-native-<版本>.tgz`，执行 `npm install <该文件的地址>`。

Usage / 使用说明: <https://github.com/ChenYilong/CYLCURLNetworking/blob/master/docs/Usage-ReactNative.md>

License / 许可: MIT, see `LICENSE`.
