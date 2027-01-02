# 静态检查 / Lint

[CN] 读取日期 2026-12-26。SonarCloud 使用自动分析（配置在 `.sonarcloud.properties`，没有扫描步骤、没有令牌）。质量配置为内置的 “Sonar way comprehensive”，质量门为内置的 “Sonar way”。免费套餐下不建自定义配置或质量门（[调研](https://github.com/ChenYilong/CYLDeallocBlockExecutor/blob/master/docs/Lint-Rules-Research.md)结论 6）。

[EN] Read on 2026-12-26. SonarCloud uses Automatic Analysis (settings in `.sonarcloud.properties`; no scanner step, no token). The quality profile is the built-in "Sonar way comprehensive", the quality gate the built-in "Sonar way". No custom profile or gate on the free plan ([research](https://github.com/ChenYilong/CYLDeallocBlockExecutor/blob/master/docs/Lint-Rules-Research.md), conclusion 6).

| 语言 / Language | 检查工具 / Linter | CI job |
|:--|:--|:--|
| Swift | SonarCloud; SwiftLint (`scripts/lint/swiftlint.sh`) | `SonarCloud Code Analysis`, `ios` |
| Kotlin | SonarCloud; detekt (`scripts/lint/detekt.sh`) | `SonarCloud Code Analysis`, `android` |
| JavaScript, TypeScript (`.js`, `.mjs`, `.ts`, `.tsx`) | SonarCloud; ESLint (`scripts/lint/eslint.sh`) | `SonarCloud Code Analysis`, `packages` |
| C, C++, Python, YAML, XML, JSON | SonarCloud | `SonarCloud Code Analysis` |
| Shell | SonarCloud; ShellCheck (`scripts/`) | `SonarCloud Code Analysis`, `scripts` |
| Android (`:cyllocalproxy`) | Android Lint | `android` |
| Dart (`packages/flutter/cyl_cronet`) | `flutter analyze` | `packages` |
| Dart (`scripts/`) | `scripts/verify-flutter/analyze.sh` | `packages` |
| Objective-C (`.m`) | Clang static analyzer (`scripts/lint/clang-analyze.sh`) | `ios` |
| ArkTS (`.ets`) | `verify-harmonyos/host-check.sh`: 类型检查与规则 grep，不是完整的 lint / type check and rule grep, not a full linter | `scripts` |

## 规则 / Rules

[CN] SwiftLint、detekt、ESLint 检查整个仓库（`Binaries/` 除外，含测试源码），任何新发现（含警告）都使 job 失败。所有默认规则都开启。没有行内屏蔽。ESLint 使用 `recommended`，对 TypeScript 另加 `typescript-eslint` 的 `recommended`（不使用类型信息），没有 baseline；全局变量按运行环境逐一列出。

[CN] detekt 分两遍运行：`.kt` 使用类型解析，classpath 是 `android/` 解析出的库（`scripts/lint/detekt-classpath.init.gradle`，含 React Native 与 Flutter 嵌入库）；`.kts` 不使用（带 classpath 时 detekt 1.23.8 会崩溃）。它的编译器比 OkHttp 的旧，加 `--debug` 时会打印 “incompatible version of Kotlin”，但类型仍能解析：2026-12-30 故意写入一处只有知道 OkHttp 类型才能发现的 `!!`，带 classpath 时被报告，不带时没有。升级依赖后应重做这一检查。

[EN] SwiftLint, detekt and ESLint check the whole repository (not `Binaries/`, test sources included), and any new finding, warnings included, fails the job. Every default rule is on. No inline disables. ESLint runs `recommended`, and on TypeScript also `typescript-eslint`'s `recommended` (no type information), with no baseline; the globals are listed per runtime.

[EN] detekt runs in two passes: `.kt` with type resolution, on the libraries that `android/` resolves (`scripts/lint/detekt-classpath.init.gradle`, React Native and the Flutter embedding included), and `.kts` without it (detekt 1.23.8 crashes on them with a classpath). Its compiler is older than OkHttp's and prints “incompatible version of Kotlin” with `--debug`, yet the types resolve: on 2026-12-30 a planted `!!` that needs an OkHttp type was reported with the classpath and not without it. Repeat that check after a dependency upgrade.

[CN] Objective-C（三个 `.m` 文件，SonarCloud 自动分析不支持）由 `scripts/lint/clang-analyze.sh` 分两遍检查：Clang 静态分析器（默认检查器），以及 `-fsyntax-only -Wall -Werror` 编译检查（加 `--analyze` 时 clang 会关闭编译器警告）。任何发现或警告都使 job 失败，没有 baseline。React Native 的头文件取自 `react-native` 0.79.2 发行包；该版本升级时要同步修改脚本中的版本与哈希；脚本中的版本与 `packages/react-native/package.json` 不一致时直接失败。

[EN] Objective-C (three `.m` files; SonarCloud's Automatic Analysis does not analyze it) is checked by `scripts/lint/clang-analyze.sh` in two passes: the Clang static analyzer (default checkers), then a compile check with `-fsyntax-only -Wall -Werror` (with `--analyze` clang turns compiler warnings off). Any finding or warning fails the job, and there is no baseline. The React Native headers come from the `react-native` 0.79.2 package; change the version and the hash in the script with that version; the script fails when its version differs from `packages/react-native/package.json`.

### Baseline

[CN] 2026-12-27 已有的发现记录在 `lint/swiftlint-baseline.json`（689 条；2026-12-30 拆分文件后为 672 条，2026-12-31 清理后为 642 条）与 `lint/detekt-baseline.xml`（`.kt`）与 `lint/detekt-baseline-kts.xml`（`.kts`），不再报告。detekt 原有 222 个条目，2026-12-30 减到 147 个，同日开启类型解析后新增 13 个（全部在两个桥接包中），现共 160 个。修复后运行 `scripts/lint/swiftlint.sh --write-baseline` 或 `scripts/lint/detekt.sh --write-baseline` 缩小文件。限制：

- SwiftLint 的 `file_length`、`type_body_length` 等发现带有行数，改动这些超长文件的行数后会再次报告。
- detekt 按“规则、文件名、签名”记录，同一处新增的相同发现（例如同一个类里的同一个魔法数字）不会报告。
- 经由 `/tmp`（即 `/private/tmp`）访问的工作目录中，SwiftLint 匹配不到 baseline，会报告全部发现。

[EN] The findings that existed on 2026-12-27 are recorded in `lint/swiftlint-baseline.json` (689; 672 after the file split of 2026-12-30, 642 after the clean-up of 2026-12-31) and `lint/detekt-baseline.xml` (`.kt`) and `lint/detekt-baseline-kts.xml` (`.kts`) and not reported. detekt had 222 entries, 147 after the clean-up of 2026-12-30, and 160 once type resolution added 13 the same day (all in the two bridge packages). After fixing some, shrink the file with `scripts/lint/swiftlint.sh --write-baseline` or `scripts/lint/detekt.sh --write-baseline`. Limits:

- SwiftLint findings such as `file_length` and `type_body_length` carry a line count: changing the length of such a file reports it again.
- detekt records rule, file name and signature, so one more finding with the same signature (the same magic number in the same class) is not reported.
- In a checkout under `/tmp` (that is, `/private/tmp`) SwiftLint does not match the baseline and reports every finding.

## 没有检查的部分 / Not covered

- [CN] **测试源码（SonarCloud）**：`.sonarcloud.properties` 设了 `sonar.tests=.`（2026-12-27 之前 `master` 上没有索引任何测试文件）。`master` 提交 `2075ab3` 的分析索引了 23 个测试文件（`UTS`），与 `sonar.test.inclusions` 匹配的文件中 Dart 以外的全部一致；匹配到的 Dart 测试文件不被分析。`scripts/verify-*` 中的测试源码不在该模式内，按主代码分析。
- [EN] **Test sources (SonarCloud):** `.sonarcloud.properties` sets `sonar.tests=.` (until 2026-12-27 no test file was indexed on `master`). The analysis of `master` at `2075ab3` indexed 23 test files (`UTS`), exactly the non-Dart files that match `sonar.test.inclusions`; the matching Dart tests are not analyzed. The test sources under `scripts/verify-*` are outside the pattern and analyzed as main code.
- [CN] **ESLint 的依赖**：`uri-js` 4.4.1（eslint > ajv 6）与 `picomatch` 4.0.7（typescript-eslint > tinyglobby）有已公开的漏洞，且还没有修复的发行版；有修复版本时重新检查。`lint/eslint` 是私有包，只在临时目录中安装，从不发布。
- [EN] **ESLint's dependencies:** `uri-js` 4.4.1 (eslint > ajv 6) and `picomatch` 4.0.7 (typescript-eslint > tinyglobby) have published advisories and no fixed release; re-check when a fixed release exists. `lint/eslint` is private, installed only into a temporary folder and never shipped.
- [CN] **ArkTS 规则**：DevEco 的 `codelinter` 不能在 CI 中安装。2026-12-26 在本机对包的副本运行，它漏掉了故意写入的 `any` 与 `var`（并打印 “Some error occurred during linting”），因此其结果不作为证据。2026-12-30 在 Windows 上（DevEco 6.0.1）给每个模块补齐 `build-profile.json5` 与 `hvigorfile.ts` 后运行完整结束：`@typescript-eslint/no-explicit-any` 报告了 `.ts` 文件中的 `any`，对 `.ets` 中故意写入的 `any` 与 `var` 没有任何报告，所以它仍不能检查 ArkTS。`.ts` 文件中的 `var` 同样未被报告，说明该规则可能根本没有启用。
- [EN] **ArkTS rules:** DevEco's `codelinter` cannot be installed in CI. Run on a copy of the package on this Mac on 2026-12-26, it missed a planted `any` and `var` (and printed "Some error occurred during linting"), so its result is no evidence. On 2026-12-30 on Windows (DevEco 6.0.1), with a `build-profile.json5` and a `hvigorfile.ts` in every module, the run completed: `@typescript-eslint/no-explicit-any` reported an `any` in a `.ts` file, and nothing was reported for the `any` and `var` planted in an `.ets` file, so it still cannot lint ArkTS. The `var` in the `.ts` file was not reported either, so that rule may not be active at all.
- [CN] `.sonarcloud.properties` 排除的文件（`Binaries/**` 与几个清单文件）以及 `.podspec`。
- [EN] The files `.sonarcloud.properties` excludes (`Binaries/**` and a few manifests), and the `.podspec`.
