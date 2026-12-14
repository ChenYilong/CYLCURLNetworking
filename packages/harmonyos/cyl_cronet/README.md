# @chenyilong/cyl_cronet (HarmonyOS NEXT)

[EN] The CYLCronet API (`start` / `setHostMappings` / `request`) on HarmonyOS NEXT, built on Remote Communication Kit (RCP), not Cronet. Cronet has no HarmonyOS build. IP direct connection uses RCP static DNS rules, which leave the URL's host name in place for SNI and certificate checks.

**Status: not compiled.** No HarmonyOS SDK or DevEco Studio was available. Check the RCP names in `src/main/ets/CylCronet.ets` against the SDK before use. `old?.close()` closes the previous session immediately, which may cancel requests that are still running on it.

[CN] 鸿蒙 NEXT 版 CYLCronet API，基于系统 RCP（Remote Communication Kit），不是 Cronet（Cronet 没有鸿蒙版本）。IP 直连用 RCP 静态 DNS 规则，URL 的域名不变，SNI 与证书校验照常。**未编译**：本环境没有鸿蒙 SDK，使用前请用 DevEco Studio 核对 RCP 接口名。
