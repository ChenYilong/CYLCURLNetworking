# cyl-curl-networking-miniprogram

[EN] The CYLCronet API for WeChat mini programs, from the CYLCURLNetworking project, so that code shared with the other platforms runs. A mini program cannot load native code: there is no Cronet and no IP direct connection; requests go through `wx.request`, DNS is resolved by WeChat, and `setHostMappings` only warns. It also has the OkHttp-style client (`CylHttpClient`) with the `wx.request` engine only. The package is a GitHub release file: install the `cyl-curl-networking-miniprogram-<version>.tgz` of the version you want from <https://github.com/ChenYilong/CYLCURLNetworking/releases>, with `npm install <the file's address>`, then use Tools → Build npm in WeChat DevTools.

[CN] 微信小程序版 CYLCronet API，来自 CYLCURLNetworking 项目，让与其他平台共用的代码能运行。小程序不能加载原生代码：没有 Cronet，也没有 IP 直连；请求走 `wx.request`，域名由微信解析，`setHostMappings` 只会警告。也有 OkHttp 风格客户端（`CylHttpClient`），只有 `wx.request` 引擎。安装：到 <https://github.com/ChenYilong/CYLCURLNetworking/releases> 取所需版本的 `cyl-curl-networking-miniprogram-<版本>.tgz`，执行 `npm install <该文件的地址>`，再在微信开发者工具里选“工具 → 构建 npm”。

Usage / 使用说明: <https://github.com/ChenYilong/CYLCURLNetworking/blob/master/docs/Usage-MiniProgram.md>

License / 许可: MIT, see `LICENSE`.
