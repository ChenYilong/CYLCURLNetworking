# cyl-curl-networking (HarmonyOS NEXT)

[EN] The CYLCronet API (`start` / `setHostMappings` / `request`) on HarmonyOS NEXT, built on Remote Communication Kit (RCP), not Cronet. Cronet has no HarmonyOS build. IP direct connection uses RCP static DNS rules, which leave the URL's host name in place for SNI and certificate checks.

**Status: the RCP tests passed 28/28 on a HarmonyOS emulator (API 21) on 2026-12-24, and a request with host mapping ran on an emulator on 2026-12-15; not on a real device** ([Usage-HarmonyOS.md](https://github.com/ChenYilong/CYLCURLNetworking/blob/master/docs/Usage-HarmonyOS.md)). `old?.close()` closes the previous session immediately, which may cancel requests that are still running on it.

[CN] 鸿蒙 NEXT 版 CYLCronet API，基于系统 RCP（Remote Communication Kit），不是 Cronet（Cronet 没有鸿蒙版本）。IP 直连用 RCP 静态 DNS 规则，URL 的域名不变，SNI 与证书校验照常。**2026-12-24 在鸿蒙模拟器（API 21）上 RCP 测试 28/28 通过；2026-12-15 在模拟器上验证过请求与域名映射；真机未验证**（[Usage-HarmonyOS.md](https://github.com/ChenYilong/CYLCURLNetworking/blob/master/docs/Usage-HarmonyOS.md)）。
