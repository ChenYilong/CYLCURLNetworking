# cyl-curl-networking (HarmonyOS NEXT)

[EN] The CYLCronet API (`start` / `setHostMappings` / `request`) on HarmonyOS NEXT, built on Remote Communication Kit (RCP), not Cronet. Cronet has no HarmonyOS build. IP direct connection uses RCP static DNS rules, which leave the URL's host name in place for SNI and certificate checks.

**Status: ran on a HarmonyOS emulator (2026-12-15) with the released 0.3.0 `.har`; not on a real device** ([Usage-HarmonyOS.md](../../../docs/Usage-HarmonyOS.md)). `old?.close()` closes the previous session immediately, which may cancel requests that are still running on it.

[CN] 鸿蒙 NEXT 版 CYLCronet API，基于系统 RCP（Remote Communication Kit），不是 Cronet（Cronet 没有鸿蒙版本）。IP 直连用 RCP 静态 DNS 规则，URL 的域名不变，SNI 与证书校验照常。**2026-12-15 已在鸿蒙模拟器上用发布的 0.3.0 `.har` 验证；真机未验证**。
