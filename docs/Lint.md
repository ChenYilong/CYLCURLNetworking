# 静态检查 / Lint

[CN] 读取日期 2026-12-26。SonarCloud 使用自动分析（配置在 `.sonarcloud.properties`，没有扫描步骤、没有令牌）。质量配置为内置的 “Sonar way comprehensive”，质量门为内置的 “Sonar way”。免费套餐下不建自定义配置或质量门（[调研](https://github.com/ChenYilong/CYLDeallocBlockExecutor/blob/master/docs/Lint-Rules-Research.md)结论 6）。

[EN] Read on 2026-12-26. SonarCloud uses Automatic Analysis (settings in `.sonarcloud.properties`; no scanner step, no token). The quality profile is the built-in "Sonar way comprehensive", the quality gate the built-in "Sonar way". No custom profile or gate on the free plan ([research](https://github.com/ChenYilong/CYLDeallocBlockExecutor/blob/master/docs/Lint-Rules-Research.md), conclusion 6).

| 语言 / Language | 检查工具 / Linter | CI job |
|:--|:--|:--|
| Swift, Kotlin, C, C++, TypeScript, JavaScript, Python, YAML, XML, JSON | SonarCloud | `SonarCloud Code Analysis` |
| Shell | SonarCloud; ShellCheck (`scripts/`) | `SonarCloud Code Analysis`, `scripts` |
| Android (`:cyllocalproxy`) | Android Lint | `android` |
| Dart (`packages/flutter/cyl_cronet`) | `flutter analyze` | `packages` |
| Dart (`scripts/`) | `scripts/verify-flutter/analyze.sh` | `packages` |
| ArkTS (`.ets`) | `verify-harmonyos/host-check.sh`: 类型检查与规则 grep，不是完整的 lint / type check and rule grep, not a full linter | `scripts` |

## 没有检查的部分 / Not covered

- [CN] **测试源码**：SonarCloud 没有索引任何测试文件（`ios/Tests`、`android/**/src/test`、`packages/**/test` 等；API 返回的测试文件数为 0）。原因未确认；`.sonarcloud.properties` 设了 `sonar.test.inclusions` 而没有 `sonar.tests`。
- [EN] **Test sources:** SonarCloud indexes no test file (`ios/Tests`, `android/**/src/test`, `packages/**/test` and so on; the API reports 0 test files). The cause is not confirmed; `.sonarcloud.properties` sets `sonar.test.inclusions` and no `sonar.tests`.
- [CN] **Objective-C**（三个桥接与测试 `.m` 文件）：自动分析不支持；调研认为不值得为此引入 clang-tidy。
- [EN] **Objective-C** (three bridge and test `.m` files): Automatic Analysis does not analyze it; the research gives little reason to add clang-tidy.
- [CN] **ArkTS 规则**：DevEco 的 `codelinter` 不能在 CI 中安装。2026-12-26 在本机对包的副本运行，它漏掉了故意写入的 `any` 与 `var`（并打印 “Some error occurred during linting”），因此其结果不作为证据。
- [EN] **ArkTS rules:** DevEco's `codelinter` cannot be installed in CI. Run on a copy of the package on this Mac on 2026-12-26, it missed a planted `any` and `var` (and printed "Some error occurred during linting"), so its result is no evidence.
- [CN] `.sonarcloud.properties` 排除的文件（`Binaries/**` 与几个清单文件）以及 `.podspec`。
- [EN] The files `.sonarcloud.properties` excludes (`Binaries/**` and a few manifests), and the `.podspec`.
