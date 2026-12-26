# 静态检查 / Lint

[CN] 读取日期 2026-12-26。SonarCloud 使用自动分析（配置在 `.sonarcloud.properties`，没有扫描步骤、没有令牌）。质量配置为内置的 “Sonar way comprehensive”，质量门为内置的 “Sonar way”。免费套餐下不建自定义配置或质量门（[调研](https://github.com/ChenYilong/CYLDeallocBlockExecutor/blob/master/docs/Lint-Rules-Research.md)结论 6）。

[EN] Read on 2026-12-26. SonarCloud uses Automatic Analysis (settings in `.sonarcloud.properties`; no scanner step, no token). The quality profile is the built-in "Sonar way comprehensive", the quality gate the built-in "Sonar way". No custom profile or gate on the free plan ([research](https://github.com/ChenYilong/CYLDeallocBlockExecutor/blob/master/docs/Lint-Rules-Research.md), conclusion 6).

| 语言 / Language | 检查工具 / Linter | CI job |
|:--|:--|:--|
| Swift | SonarCloud; SwiftLint (`scripts/lint/swiftlint.sh`) | `SonarCloud Code Analysis`, `ios` |
| Kotlin | SonarCloud; detekt (`scripts/lint/detekt.sh`) | `SonarCloud Code Analysis`, `android` |
| JavaScript (`.js`, `.mjs`) | SonarCloud; ESLint (`scripts/lint/eslint.sh`) | `SonarCloud Code Analysis`, `packages` |
| TypeScript | SonarCloud (ESLint 不覆盖 / not covered by ESLint) | `SonarCloud Code Analysis` |
| C, C++, Python, YAML, XML, JSON | SonarCloud | `SonarCloud Code Analysis` |
| Shell | SonarCloud; ShellCheck (`scripts/`) | `SonarCloud Code Analysis`, `scripts` |
| Android (`:cyllocalproxy`) | Android Lint | `android` |
| Dart (`packages/flutter/cyl_cronet`) | `flutter analyze` | `packages` |
| Dart (`scripts/`) | `scripts/verify-flutter/analyze.sh` | `packages` |
| ArkTS (`.ets`) | `verify-harmonyos/host-check.sh`: 类型检查与规则 grep，不是完整的 lint / type check and rule grep, not a full linter | `scripts` |

## 规则 / Rules

[CN] SwiftLint、detekt、ESLint 检查整个仓库（`Binaries/` 除外，含测试源码），任何发现都使 job 失败。没有 baseline 文件，也没有行内屏蔽。SwiftLint 与 detekt 使用默认规则，但关闭了 2026-12-27 时已有发现的规则；修掉某条规则的发现后应在同一个 PR 打开它。ESLint 使用 `recommended`，没有关闭任何规则。

[EN] SwiftLint, detekt and ESLint check the whole repository (not `Binaries/`, test sources included), and any finding fails the job. No baseline file and no inline disables. SwiftLint and detekt run their default rules without those that already reported on 2026-12-27; the pull request that fixes a rule's findings turns it on. ESLint runs `recommended` with no rule off.

| 工具 / Tool | 关闭的规则（发现数） / Rules off (findings) |
|:--|:--|
| SwiftLint | `line_length` 495, `identifier_name` 72, `trailing_comma` 29, `optional_data_string_conversion` 15, `large_tuple` 12, `inclusive_language` 12, `cyclomatic_complexity` 10, `type_body_length` 8, `file_length` 8, `function_body_length` 8, `function_parameter_count` 6, `force_cast` 5, `vertical_parameter_alignment` 4, `static_over_final_class` 2, `unneeded_override` 1, `vertical_whitespace` 1, `duplicate_imports` 1 |
| detekt | `MagicNumber` 139, `MaxLineLength` 97, `TooGenericExceptionCaught` 10, `InvalidPackageDeclaration` 7, `SwallowedException` 4, `ReturnCount` 4, `UseCheckOrError` 3, `TooManyFunctions` 3, `PackageNaming` 3, `LongParameterList` 3, `InstanceOfCheckForException` 3, `NestedBlockDepth` 2, `ForbiddenComment` 2, `LoopWithTooManyJumpStatements` 1, `LargeClass` 1, `CyclomaticComplexMethod` 1 |

## 没有检查的部分 / Not covered

- [CN] **TypeScript（ESLint）**：ESLint 解析 TypeScript 需要 `typescript-eslint`，目前没有添加（待所有者决定）。
- [EN] **TypeScript (ESLint):** ESLint needs `typescript-eslint` to parse TypeScript; it is not added (the owner has not decided).
- [CN] **测试源码（SonarCloud）**：SonarCloud 没有索引任何测试文件（`ios/Tests`、`android/**/src/test`、`packages/**/test` 等；API 返回的测试文件数为 0）。原因未确认；`.sonarcloud.properties` 设了 `sonar.test.inclusions` 而没有 `sonar.tests`。Swift、Kotlin、JavaScript、Dart 的测试文件仍由上表的工具检查。
- [EN] **Test sources (SonarCloud):** SonarCloud indexes no test file (`ios/Tests`, `android/**/src/test`, `packages/**/test` and so on; the API reports 0 test files). The cause is not confirmed; `.sonarcloud.properties` sets `sonar.test.inclusions` and no `sonar.tests`. The Swift, Kotlin, JavaScript and Dart test files are still checked by the tools above.
- [CN] **Objective-C**（三个桥接与测试 `.m` 文件）：自动分析不支持；调研认为不值得为此引入 clang-tidy。
- [EN] **Objective-C** (three bridge and test `.m` files): Automatic Analysis does not analyze it; the research gives little reason to add clang-tidy.
- [CN] **ArkTS 规则**：DevEco 的 `codelinter` 不能在 CI 中安装。2026-12-26 在本机对包的副本运行，它漏掉了故意写入的 `any` 与 `var`（并打印 “Some error occurred during linting”），因此其结果不作为证据。
- [EN] **ArkTS rules:** DevEco's `codelinter` cannot be installed in CI. Run on a copy of the package on this Mac on 2026-12-26, it missed a planted `any` and `var` (and printed "Some error occurred during linting"), so its result is no evidence.
- [CN] `.sonarcloud.properties` 排除的文件（`Binaries/**` 与几个清单文件）以及 `.podspec`。
- [EN] The files `.sonarcloud.properties` excludes (`Binaries/**` and a few manifests), and the `.podspec`.
