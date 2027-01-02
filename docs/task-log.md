# Task log

## TODO (2026-12-31): one tracker for what is left after pull requests 38 and 45 (Orca task `task_492b840ada8b`)

- **Context:** branch `chore/leftover-todo-tracker-1.120.0` from `master` (`053c0c6`), pull request 53.
- **Prompt (summary) / 摘要:** open one draft tracker pull request (title `chore`, `1.120.0`) for the points still open after pull requests 38 and 45, verified against `master`; do the points that need no device, owner decision, Windows, upstream release or runner, one commit each, and tick a box only after its commit is pushed; merge nothing; push nothing under `ios/Sources` (TODO-37). / 为 PR 38 与 45 之后仍未完成的项开一个草稿清单 PR（标题 `chore`、`1.120.0`），逐项对照 `master`；完成不需要真机、所有者决定、Windows、上游发布或 runner 的项，每项一个提交，推送后才打勾；不合并；不推送 `ios/Sources` 下的改动（TODO-37）。
- **Rubric:** 100 = every open point is in the pull request with its state; each ticked point has a pushed commit and a check that was seen to pass. 60 = the list is complete, a startable point is left without a reason.
- **Status / 状态:** pull request 53. TODO-26 done (9bbaf1d): `lint/clang-analyze.sh` passes on the three `.m` files and fails on a planted defect in each. CI run 53256291740 on `cef5833` reached the clang step and failed with `Permission denied` (the script was not executable); `2194809` made it executable; run 53268662856 on `2194809` is the re-run: its `ios` job stayed queued and was cancelled at 2027-01-02 13:39 UTC with no step run, so it gives no clang result. The script now also compiles each file with `-Wall -Werror`, which `--analyze` had turned off. TODO-28 partly done (9ceb082): SwiftLint baseline 30 entries fewer (642 after the merge of `master` at `fd02d7c`: 342 in `ios/Sources`, held by TODO-37, and 300 outside it); 160 detekt entries are left. 2027-01-02, `master` at `4380f82` merged: TODO-06 met (the `ios` job passed on `macos-26`, run 53238474669); pull requests 54 to 61 close no other point. The other points wait for a device, the owner, upstream, a runner, a Linux host or TODO-37. / PR 53。TODO-26 已完成（`cef5833` 上的 CI 运行 53256291740 执行到 clang 步骤，因 `Permission denied` 失败（脚本没有可执行位）；`2194809` 使脚本可执行；`2194809` 上的重跑为 53268662856：其 `ios` 任务排队后于 2027-01-02 13:39 UTC 被取消，未执行任何步骤，因此没有 clang 结果）；TODO-28 部分完成；其余各项受阻。

## TODO (2027-01-01): `ios` job failure on pull request 54 (Orca task `task_37165135529c`) / PR 54 的 `ios` 任务失败

- **Context:** branch `fix/curl-bridge-verify-sonar`, run 52881644491, job 163711872536. Only failure: `testAConnectionThatDiesInABodyIsNotReused`, `("0") is not equal to ("200")`, error -1001. / 仅此一项失败。
- **Prompt (verbatim, coordinator, excerpt) / 原文:** "Fix the ios CI failure on PR 54 ... find out whether the PR 54 CI merge ref contains that fix, and whether this is still a real bug or a flaky timing test ... If the test is flaky or the fix is incomplete, fix it narrowly." / 修复 PR 54 的 iOS CI 失败：确认合并引用是否含已有修复，判断是真缺陷还是时序不稳定；若不稳定或修复不完整，做最小修复。
- **Rubric:** 100 = the CI cause is reproduced and fixed, fail before and pass after. 60 = the cause is narrowed with evidence, no fix.
- **Not this branch / 与本分支无关:** `git diff fd02d7c cfbbfbe` changes no file under `ios/`; the same test failed on run 52643261453. The merge ref already had the late-start fix `e1a0be4`. / 本分支未改 `ios/`，合并基线已含修复 `e1a0be4`。
- **Local:** SwiftLint 0 violations; `unit.sh` 194 passed, 1 skipped, 0 failed; 140 cold relaunches of the one test (instrumented build, under CPU load), 0 failures. A 0.5 s sleep in `stopLoading` of `/half` passes: the next `startLoading` waited for it. / 本地无法自然复现；迟到取消的假设已排除。
- **Forced, not proven for CI / 人为构造，未证明 CI 即此原因:** a 1 s sleep in `startLoading` before `loadingStarted`, with `/half` answering after 5 s, gives the same assertion: no byte was heard, `finish()` counts less silence than the loader's timer did, and the dead connection stays in the pool. / 复现出相同断言。
- **Diagnostic (coordinator choice A) / 诊断:** branch `ChenYilong/dead-connection-diagnostic`, stacked on pull request 54. The failing assertion now lists the library's log lines with times; no `Received response: 200` before `end /half` means no byte arrived. Forced failures show both states. / 失败信息附带库日志时间线：`end /half` 之前没有 `Received response: 200` 即未收到任何字节。
- **Status / 状态:** TODO. Root cause in CI not established; no library change. / CI 根因未确定，未改库代码。

## DONE (2026-12-31): Sonar findings in `CurlBridgeVerifyTest.kt` (Orca task `task_e9518563f034`)

- **Context:** branch `fix/curl-bridge-verify-sonar` from `master` (`053c0c6`), one draft pull request. Android only.
- **Prompt (summary) / 摘要:** fix the open SonarCloud findings of `scripts/verify-android/CurlBridgeVerifyTest.kt` (two S5332, four duplicated string literals) without suppressions; open a draft pull request. / 不使用任何屏蔽，修复该测试文件的 SonarCloud 发现（两个 S5332、四个重复字面量），并开草稿 PR。
- **Rubric:** 100 = all six findings fixed in code, detekt and the emulator run pass, draft pull request open. 60 = fixed but not run on an emulator.
- **Proof / 证明:** [pull request 54](https://github.com/ChenYilong/CYLCURLNetworking/pull/54) (draft); detekt passes; `verify-android/run.sh` on an API 34 emulator passes, `CurlBridgeVerifyTest` 40 tests, 0 failures, 3 opt-in skipped. SonarCloud confirmation comes with its analysis. / detekt 与模拟器验证通过；SonarCloud 以其分析结果为准。
- **Status / 状态:** DONE.

## TODO (2026-12-30): move the iOS CI job off the stuck `macos-26-intel` queue (Orca task `task_ebeb390a6caf`)

- Branch `ChenYilong/ios-runner-label`, [pull request 51](https://github.com/ChenYilong/CYLCURLNetworking/pull/51). Prompt (verbatim) / 原文: "Switch iOS jobs to another macOS label via PR." / 通过 PR 把 iOS 任务换到另一个 macOS 标签。 Rubric: 100 = the `ios` check gets a runner and passes on `macos-26`; 60 = label changed, check still queued. Status / 状态: TODO.

## DONE (2026-12-30): split the three files that failed SwiftLint on PR 50 (Orca task `task_eeb725c177fb`) / 拆分 PR 50 中超过 SwiftLint 长度限制的三个文件

- `CYLCurlProtocol.swift`, `CYLCurlManager.swift` and `CYLCurlHTTP2Tests.swift` split into extensions; baseline entries re-keyed to the new paths, none added (689 → 672). Proof: `scripts/lint/swiftlint.sh` 0 violations; `unit.sh` 195 run, 194 passed, 1 skipped, 0 failed (iOS 27.2 simulator). / 三个文件按扩展拆分；baseline 条目只改路径，未新增。

## TODO (2026-12-30): iOS dead connection reused after a late start (Orca task `task_694b5f03a713`)

- **Context:** local branch `ChenYilong/dead-connection-late-enqueue` from `master` (`5d0c848`). CI run 52643261453, job 162910155625: `testAConnectionThatDiesInABodyIsNotReused` failed with -1001.
- **Prompt (verbatim, coordinator):** "Scope: ios/Sources only (CYLCurlManager.finish(): the gaveUp silence measurement and the dropPooledConnections() skip). Smallest change that makes finish() drop the pooled connections when a request has been silent since it was started, not since it was enqueued. Keep the public API unchanged." Later: "Owner decides this, not us. Do not push to ios/Sources yet. Prepare the ios/Sources fix and the regression test on a local branch from master, and run the local unit check with TSan if it supports it."
- **Prompt (中文):** 只改 ios/Sources，让 finish() 按请求开始时间而非入队时间判断静默并丢弃连接池；公共 API 不变。所有者决定前不推送：在本地分支准备修复与回归测试，运行本地单测（含 TSan）。
- **Rubric:** 100 = the new test fails without the fix and passes with it, 3 full `unit.sh` runs pass, the TSan result is reported. 60 = fix and test written, runs incomplete.
- **Evidence / 证据:** without the fix the new test fails with -1001. With it, 3 plain full `unit.sh` runs: 195 run, 194 passed, 1 skipped, 0 failed. Thread Sanitizer run: same counts, 2 resolver-thread `thread leak` warnings (TODO-37) and the documented `followedHop` report. / 无修复时新测试以 -1001 失败；有修复时 3 次完整运行均通过；TSan 仍报 2 条解析线程泄漏警告（TODO-37）。
- **Status / 状态:** TODO. Owner decision of 2026-12-30 (item 251): push now, the resolver-thread leak warnings are an accepted exception to TODO-37 (`docs/instructions/ci-cd.md`); the curl patch and libcurl rebuild are a separate pull request, TODO-37 stays open. / 所有者 2026-12-30 决定现在推送：解析线程泄漏警告是 TODO-37 的已接受例外；curl 补丁与 libcurl 重新编译另开 PR，TODO-37 保持打开。

## TODO (2026-12-30): iOS demo screenshot in the pull request comment (Orca task `task_4dfab7042d3f`)

- **Context:** branch `ChenYilong/ios-screenshots`, stacked on `ci/android-pr-screenshots` (pull request 48).
- **Prompt (summary of the dispatch) / 摘要:** learn how CYLTableViewPlaceHolder appends screenshots to a pull request as comments and add the same here, a git bot and a GitHub action; later: add only the iOS job `ios-screenshots` on the Windows branch and reuse its publish script. / 学习 CYLTableViewPlaceHolder 如何把截图作为评论追加到 PR 并在本仓库加入同样的机器人与 action；后续：在 Windows 分支上只加 iOS 任务，复用其发布脚本。
- **Rubric:** 100 = the iOS screenshot is seen on GitHub next to the Android one; 60 = the capture works locally but the run on GitHub is not seen.
- **Publish (task `task_ae8bbc64537d`) / 发布:** owner-confirmed: a second publish step in `example-screenshots` runs the same script with `CYL_PLATFORM=ios`, to `ChenYilong/ChenYilong`. / 经所有者确认：`example-screenshots` 中增加一步，用 `CYL_PLATFORM=ios` 运行同一脚本，发布到 `ChenYilong/ChenYilong`。
- **Status / 状态:** TODO.

## TODO (2026-12-30): Android example screenshots committed to pull requests (Orca task `task_19cf6e784801`)

- **Context:** branch `ci/android-pr-screenshots` from `chore/tracker-1.120.0` (pull request 45), one draft pull request.
- **Prompt (summary) / 摘要:** learn from CYLTableViewPlaceHolder how screenshots are appended to a pull request as a comment, then add a git bot and a GitHub Action here, so that a pull request which needs screenshots gets them committed and commented; Android only. / 学习 CYLTableViewPlaceHolder 把截图以评论形式追加到 PR 的做法，在本仓库添加 git bot 和 GitHub Action：需要截图的 PR 自动提交截图并评论；本任务只做 Android。
- **Rubric:** 100 = capture and publish jobs, both scripts, the documents, local tests with output, a draft pull request, and one real CI run that posted the comment. 60 = written and not tested.
- **Done so far / 已完成:** [pull request 48](https://github.com/ChenYilong/CYLCURLNetworking/pull/48) (draft). Windows: shellcheck clean; publish script 9 of 9 against a local bare repository; the capture script on an API 34 x86_64 emulator shows `HTTP 200`. / 草稿 PR 48；本机 shellcheck 通过，发布脚本 9/9，API 34 模拟器截图成功。
- **Publish rules (task `task_87ff0cd3db6c`) / 发布规则:** path `pr-<n>/<name>.png`, replaced by each publish, URLs pinned to the pushed `ci-screenshots` commit (task `task_c4dba88879ae`), every image URL checked before the comment, the comment looked up among `github-actions[bot]` only; 16 of 16 local cases pass. / 目录按 PR 替换、链接固定到推送的提交、发评论前校验图片链接、只查找 bot 的评论；本机 15/15 通过。
- **Push token (task `task_72713e86fb37`) / 推送令牌:** owner's request: the screenshots are pushed with `SWIFT_MIRROR_TOKEN`, the comment stays with `github.token`; a refused push fails the job except without secrets. / 按所有者要求用 `SWIFT_MIRROR_TOKEN` 推送截图，评论仍用 `github.token`；无密钥的运行除外，推送被拒则任务失败。
- **Screenshot repository / 截图仓库:** owner decision: branch `ci-screenshots` of `ChenYilong/ChenYilong`, folder `CYLCURLNetworking/pr-<n>/<platform>/`, one comment with a section per platform. / 所有者决定：截图放在 `ChenYilong/ChenYilong` 的 `ci-screenshots` 分支，按平台分目录，一条评论分平台小节。
- **Left / 未完成:** the real CI run, the push to `ci-screenshots` and the comment (needs the pull request to leave draft: the owner). / 真实 CI 运行、推送与评论尚未发生（需所有者将 PR 转为 ready）。
- **Status / 状态:** TODO.

## DONE (2026-12-30): SonarCloud duplicated literal "api.cyl.test" after pull request 45 (Orca task `task_79b243d9c19c`)

- **Context:** branch `fix/sonar-test-host-constant` from `master` (`053c0c6`), one draft pull request.
- **Prompt (summary) / 摘要:** fix `kotlin:S1192` on `scripts/verify-android/CronetVerifyTest.kt` (issue `AaLCAHeQvxfFRG8LhxVR`) with one constant, also in the other device tests that use the host; no `NOSONAR`, no change in Sonar. / 用一个常量修复该重复字面量问题，同一主机名在其他设备测试中也改用常量；不加 NOSONAR，不改 Sonar。
- **Rubric:** 100 = the literal is written once per module that needs it, the device tests compile, host unit tests and detekt pass. 60 = changed, not built.
- **Proof / 证明:** `run.sh --compile-only` built the five instrumented test APKs, 79 unit tests, 0 failures, 17 skipped; `lint/detekt.sh` passed. Nothing ran on a device. / 五个测试 APK 编译通过，79 个单元测试 0 失败、17 跳过，detekt 通过；未在设备上运行。

## TODO (2026-12-30): one tracker for what is left after pull requests 34, 35, 36 and 38 (Orca task `task_c6bf8b11a437`)

- **Context:** branch `chore/tracker-1.120.0` from `master` (`5d0c848`), one draft pull request.
- **Prompt (summary) / 摘要:** carry every open point of pull request 38 into one new draft tracker, with the list in one comment under `## TODO`; finish the Android, HarmonyOS, shared, documentation, script and CI points that can be done here; leave iOS points to the Mac side; mark the ones that need a device or the owner as blocked. / 把 PR 38 的所有未完成项带到一个新的草稿清单 PR（清单写在一条评论的 `## TODO` 下）；完成本机能做的 Android、鸿蒙、通用、文档、脚本和 CI 项；iOS 项留给 Mac 端；需真机或所有者决定的项标为受阻。
- **Rubric:** 100 = every open point listed once with its source and state; every point that can be done on this computer is closed with proof or says what remains. 60 = listed, some of those points not tried.
- **Done so far / 已完成:** [pull request 45](https://github.com/ChenYilong/CYLCURLNetworking/pull/45), 30 open points, 4 closed with proof at first (5 with TODO-31): TODO-16 (16 KB pages, API 35 x86_64), TODO-22 (reload and hot restart on an API 34 emulator), TODO-39 (HarmonyOS x86_64, 47 of 47), TODO-42 (the ruleset requires `merge-conflict`). TODO-15 ran under ARM translation only and stays open. / PR 45 共 30 项，已带证据关闭 4 项；TODO-15 仅在指令翻译下运行，保持未完成。
- **Left / 未完成:** 26 points: Mac side, a real device, the owner, a fixed release or a tag, a Linux host; the lint points are followed up below. / 其余 26 项需 Mac 端、真机、所有者、上游版本或 Linux 主机；静态检查项见下一条。
- **Lint follow-up (task `task_5a7eef0b6743`) / 静态检查后续：** TODO-28: the detekt baseline went from 222 to 147 entries, only removals. TODO-31 done: detekt runs with type resolution on the `.kt` files, which added 13 entries (160). TODO-27 blocked: DevEco `codelinter` reports nothing planted in `.ets` files. / detekt baseline 由 222 减到 147（只删除）；TODO-31 完成（类型解析，新增 13 个条目，共 160）；TODO-27 受阻。
- **Status / 状态:** TODO.

## TODO (2026-12-27): one tracker for what is left after pull requests 34, 35 and 36 (Orca task `task_28f795b4f402`)

- **Context:** branch `ChenYilong/open-items-after-36` from `master` (`2075ab3`), one draft pull request.
- **Prompt (summary) / 摘要:** collect every unchecked box, every "not proven" line and every review thread resolved without a code change of pull requests 34, 35 and 36 into one numbered TODO list on a draft pull request; then work on the points that need no device and no other party, one commit per point. / 把 34、35、36 三个 PR 的未勾选项、“未证实”项与无代码改动即关闭的评审意见汇总成一个带编号的清单；再处理无需真机与他人配合的项，每项一个提交。
- **Rubric:** 100 = every missing point is listed once with its source, why it is open and its proof of done; every point that needs no device and no other party is closed with proof. 60 = listed, some of those points still open.
- **Done so far / 已完成:** the tracker is [pull request 38](https://github.com/ChenYilong/CYLCURLNetworking/pull/38), 44 points (37 and 38 were found on this branch, 39 to 43 come from pull requests 42 and 43, 44 from the coordinator). Closed with proof (in its first comment): TODO-07, 11, 12, 17, 18, 19, 21, 25, 33, 34, 38, 41, 43, 44. TODO-37 is open again: the owner does not accept the resolver-thread `thread leak` warnings. / 清单见 PR 38，共 44 项，已带证据关闭 14 项，未完成 30 项；TODO-37 重新打开（所有者不接受这些线程泄漏警告）。
- **Still open without a device or another party / 仍可独立完成但未做:** TODO-16 (needs a 16 KB system image), 26, 27, 28, 31, 37 (accepted exception since 2026-12-30, still to fix), 39 (needs a HarmonyOS emulator instance); TODO-30 needs a Linux host. / 这些项无需真机与他人，但尚未完成。
- **Status / 状态:** TODO.

## DONE (2026-12-27): owner's instruction set, non-iOS part (Orca task `task_ceffd280b8e3`)

- **Context:** branch `ChenYilong/cross-platform-owner-instructions` from `master` (`2075ab3`). Android, Flutter, React Native, HarmonyOS and mini program only; `ios/`, Xcode files and Podfiles belong to the Mac side.
- **Prompt (verbatim, the part for this task) / 原文:** "Locate the files related to the instructions for this project ... If any agent file exceeds the 200-line limit per file, prioritize placing the appropriate files in the instructions folder under docs ... Before performing any Git operations, you must thoroughly read the corresponding Git tag file ... Include platform information (such as iOS, Android, etc.) whenever possible ... Before performing any example operations, you must thoroughly read the corresponding example tag file and then proceed."
- **Prompt (中文):** 找到本项目的指令文件；单个 agent 文件超过 200 行时移入 docs/instructions；任何 Git 操作前通读 git 规则文件；尽量标注平台；任何示例操作前通读 example 规则文件。
- **Rubric:** 100 = line counts of every agent file checked, both read-first rules present once, every non-iOS example compared with `example.md` and any wrong statement fixed. 60 = one of the three missing.
- **Proof / 证明:**
  - Line limit: the largest agent file is `docs/instructions/skills/cylcurlnetworking/references/ios.md` (187 lines), so nothing moved. / 最大 187 行，无需移动。
  - Rules: `AGENTS.md` (Git and Examples sections) already holds both read-first rules. / 两条规则已存在。
  - Examples (Android, Flutter, React Native): the React Native row of `example.md` named only an iOS script for Android and iOS; both rows now say which script runs on which platform, from a reading of the scripts and `ci.yml`. No build or device run: documents only. / 修正 example.md 两行的平台说明；仅改文档，未构建、未上设备。
- **Status / 状态:** not scored (the owner scores).

## TODO (2026-12-28): stop CI when a pull request has a merge conflict (Orca task `task_47d9f595c235`)

- **Context:** branch `ChenYilong/ci-conflict-gate` from `master` (2075ab3).
- **Prompt (verbatim) / 原文:** "Task: stop CI when the pull request has a merge conflict." A first job in `ci.yml` reads the merge state and fails on a conflict, every job needs it, required check names and the draft rule stay; prove both outcomes; open one ready pull request.
- **Prompt (中文):** PR 有合并冲突时停止 CI：`ci.yml` 第一个任务读取合并状态，冲突即失败，其他任务都依赖它；必需检查名与草稿跳过规则不变；证明两种结果；提一个非草稿 PR。
- **Rubric:** 100 = the job fails on a conflicting PR with every other job skipped, passes on a clean PR, and every check of that PR is green. 60 = both outcomes of the job are shown.
- **Proof / 证明:** fails on a conflicting PR, other jobs skipped: run 52232389049 (throwaway #44). Passes on #43 without a conflict: run 52232344870. / 冲突 PR 上任务失败且其他任务跳过；无冲突时通过。
- **Status:** DONE, not scored (the owner scores). Every check of #43 passed (run 52235798113: `merge-conflict`, `scripts`, `packages`, `android`, both `android-emulator` jobs, `ios`; SonarCloud passed too), and #43 is merged as `6b9c4ea`. / #43 的全部检查通过并已合并。

## DONE (2026-12-27): CodeGraph full-rebuild script (Orca task `task_28af3d9e9d3d`)

- **Context:** branch `ChenYilong/codegraph-reindex-script` from `master` (`2075ab3`), one draft pull request, Windows with Git Bash, CodeGraph 1.6.7.
- **Prompt (verbatim) / 原文:** "create script and save in script folder for Fix: codegraph index for a full rebuild for all platforms, not only root path but also sub folder. Run it now"
- **Prompt (中文):** 写一个脚本存到 scripts 目录：为所有平台完整重建 CodeGraph 索引，不只根目录，还包括子目录；现在就运行。
- **Rubric:** 100 = the script is in `scripts/` with its catalog row, and a run on the main clone on Windows exits 0 with an index for the root and every listed folder and no change in `git status`. 60 = the script and catalog row exist, the run is incomplete.
- **Proof / 证明:** `scripts/codegraph-reindex.sh` on the main clone (`master` at `2075ab3`), Windows: exit 0, `git status --porcelain --untracked-files=all` empty before and after, every index `complete`. Files / nodes: root 263 / 10619, `ios` 52 / 1928, `android` 32 / 745, `packages/flutter` 32 / 226, `packages/harmonyos` 13 / 367, `packages/miniprogram` 5 / 108, `packages/react-native` 13 / 226, `scripts` 37 / 803, `CYLCURLNetworkingDemo` 1 / 12. In a temporary clone: first run and rebuild exit 0; with one folder removed and one index broken, the first is skipped, the second fails, the rest run, exit 1. That run had 72 files of `Binaries/` in the root index; the script now excludes `Binaries/` and `docs/` through `codegraph.json`, and a second run on the main clone gave root 191 / 4427, other folders unchanged, exit 0, `git status` still empty. `status --strict` warnings are not counted as failures (`packages/flutter` warns about an empty bridging header). Not run on macOS. / 主仓库运行退出码 0，git 状态前后一致；根索引现已排除 `Binaries/` 与 `docs/`；`--strict` 警告不算失败；未在 macOS 上运行。
- **Status / 状态:** DONE, 100.

## TODO (2026-12-26): lint for every platform and language (Orca task `task_d7f927ba3ca5`, item 94)

- **Context:** branch `ChenYilong/sonar-lint-all-languages` from `master` (`b682620`).
- **Prompt (verbatim) / 原文:** "Task (item 94): add lint for every platform and language in CYLCURLNetworking, the way SonarCloud quality profiles and quality gates do it." Follow [Lint-Rules-Research.md](https://github.com/ChenYilong/CYLDeallocBlockExecutor/blob/master/docs/Lint-Rules-Research.md); confirm SonarCloud analyzes each language, set a profile and have the gate cover it; where SonarCloud cannot, add the recommended linter and wire it into CI; one draft pull request.
- **Prompt (中文):** 按 SonarCloud 质量配置与质量门的方式，为每个平台和语言加静态检查；遵循调研文档；SonarCloud 不能分析的语言接入推荐的检查工具；提一个草稿 PR。
- **Rubric:** 100 = every language is linted on each pull request and covered by the gate. 60 = every language is inventoried, each gap is named, and each gap that has a tool able to run in CI is closed.
- **Status:** TODO. Inventory and gaps: [Lint.md](Lint.md). Owner decisions (2026-12-27): keep the built-in profile and gate; add SwiftLint, detekt and ESLint with typescript-eslint (done, `scripts/lint/`). All default rules are on; old findings are in two baseline files. Missing for 100: the baselined findings, ArkTS lint rules (only type check and grep), test sources in SonarCloud on `master` (confirmed on 2026-12-27: the analysis of `2075ab3` indexed the 23 non-Dart files of `sonar.test.inclusions`; see [Lint.md](Lint.md)). Objective-C has had the Clang static analyzer since 2026-12-31 (9bbaf1d).

## DONE (2026-12-26): TEST-RACE, FROZEN-SHALLOW, RELOAD-SENT, open review threads of pull request 33 (Orca task `task_2825c4eb6798`)

- **Context:** branch `ChenYilong/open-items-after-33` from b682620, one draft pull request that tracks what is left after #33.
- **Prompt (verbatim) / 原文:** "Fix TEST-RACE, FROZEN-SHALLOW and RELOAD-SENT as written in the description file below; add one task-log entry. Prove each: unit.sh with and without Thread Sanitizer for the Swift test; a full temporary clone that lacks a tag stays full after check-frozen; the reload server logs CLIENT LEFT for a client that leaves at once."
- **Prompt (中文):** 按描述修复三点并逐一验证：Swift 测试带与不带 Thread Sanitizer 跑 unit.sh；缺少某个标签的完整临时克隆在 check-frozen 后仍是完整克隆；客户端立即断开时 reload 服务器仍打印 CLIENT LEFT。
- **Rubric:** 100 = each of the three fixed and proven as above, with a control that fails without the fix for the two scripts. 60 = fixed, one proof missing.
- **Proof (at eb451c8) / 证明:**
  - TEST-RACE (94489f6): `scripts/verify-ios/unit.sh` on an iOS 26.5 simulator, Xcode 27.2: 194 run, 193 passed, 1 skipped, 0 failed; the same counts with `-enableThreadSanitizer YES` (`halt_on_error=0`). That run printed 2 `thread leak` warnings (a finished libcurl thread created at `CYLCurlManager.swift:337`), no data race; `ios/Sources` is unchanged, and no run on master shows whether they were there before. / 两次均 193 通过、1 跳过、0 失败；TSan 有 2 条线程泄漏警告（非数据竞争），`ios/Sources` 未改，未在 master 上对照。
  - FROZEN-SHALLOW (c1cdc9d): two full clones without tags, `file://` origin. The b682620 script left its clone shallow (392 commits); the fixed one stayed full (484). Both fetched 3 tags, and `0.3.0` and `1.101.2` matched. In both, `--filter=blob:none` (unchanged) left `remote.origin.promisor=true` and `partialclonefilter=blob:none`; not tried against GitHub. / 旧脚本使克隆变浅，新脚本保持完整；两者都留下部分克隆配置（本次未改）。
  - RELOAD-SENT (41a7c47): 20 connections reset at once. Before: `UnboundLocalError` 20 times, no CLIENT LEFT line; after: `CLIENT LEFT after 0 s` 20 times. / 修复前 20 次异常，修复后 20 次正确记录。
- **Status / 状态:** not scored (the owner scores).

## DONE (2026-12-25): RN-RELOAD-ANDROID, pull request 33 (Orca task `task_194345ee79c0`)

- **Context:** branch `ChenYilong/open-items-after-1.101.2` (draft pull request 33), Windows, API 34 emulator. The point is in the description of pull request 32 and 33.
- **Prompt (summary) / 摘要:** test a React Native reload and a Flutter hot restart on Android with a slow request running, and cancel all calls there if the old request goes on or answers into the new run. 在 Android 上带慢请求测试 reload 与 hot restart；旧请求继续或回到新一轮时取消全部请求。
- **Rubric:** 100 = both frameworks seen without the fix and with it, on all three engines. 80 = fix verified, one "without" run missing.
- **Status:** DONE, ticked in pull request 33; one case not reached: React Native without the fix on Cronet. With the fix `run.sh` exits 0 for React Native and Flutter. Without it: Flutter shows the fault on all three engines (exit 1), React Native on okhttp and libcurl; its Cronet case was not reached because the app stalled downloading the JavaScript bundle after a reload.

## TODO (2026-12-24): iOS points of pull request 32

- **Context:** branch `ChenYilong/open-items-2026-12-24` (draft pull request 32), Orca task `task_870977050293`. The points, with "to do" and "done when", are its description.
- **Prompt (verbatim) / 原文:** "start now with the iOS points" (batch 1 IOS-DEADH2-SESSION, IOS-RESET, IOS-BODYSTREAM; batches 2 and 3 as listed there, then R32-RUN). "Each needs a test that is red without the fix."
- **Prompt (中文):** 现在开始做 iOS 各点；每点需要一个不修复就失败的测试；分三批推送。
- **Rubric:** 100 = every iOS point fixed with a failing and passing test, or left open with the reason, and R32-RUN on the final commit. 60 = batch 1.
- **Status:** TODO. Batch 1 done: 157 tests, 156 passed, 1 skipped, 0 failed, also under Thread Sanitizer.

## TODO (2026-12-24): Android CYLLocalProxy crashes the app on a closed socket
## TODO (2026-12-21): OkHttp-style client for React Native, Flutter and the mini program (static code, owner verifies)

- **Context:** branch `feat/rn-flutter-mp-engines` from `master` (576267b; #24 merged as 9fbfd66, #25 as 576267b). macOS 12 Intel: no Flutter or Dart, no RN Gradle plugin, no Xcode 26, no WeChat DevTools.
- **Prompt (verbatim) / 原文:** "静态编写代码，等符合测试条件时一次性测试。一次性交付合适session进行测试任务。无须等待ci结果，无须等待其他session处理。代码编写优先，测试 CI放最后统一 dry-run the release script for 处理。请advisor制定测试条件满足的标准，并请sonnet执行代码编写与测试任务。继续:能做的是把这些平台的代码也静态写出来,但全是标记未验证 静态编写代码完成我手动验证" (platforms chosen: React Native, Flutter, WeChat mini program, "Windows / other (new)"; test hand-off: handoff doc plus compile checks)
- **Prompt (English):** Write the code statically, test once at the end, hand the test to a suitable session, do not wait for CI or other sessions, code first and tests and CI last, dry-run the release script, the advisor sets the readiness criteria and Sonnet writes and tests. Write the code for the other platforms too, all marked unverified; the owner verifies by hand.
- **Rubric:** 100 = every command in the hand-off table of [Test-Handoff.md](Test-Handoff.md) passes on the owner's machines. 90 = API from the Android public source, additive only, complete code with no silent stubs, the checks that run here pass, every unverified item marked in the docs and CHANGELOG, exact commands in Test-Handoff.md. 60 = the JS and Dart clients written.
- **Done:** React Native `createClient`, mini program `CylHttpClient` and Flutter `CylHttpClient`, with the Android and iOS bridges, docs, CHANGELOG and Test-Handoff.md. Host-mapping rules and request checks are those of Android.
- **Evidence (2026-12-23, owner's order):** RN 17, mini program 12 and Dart 14 tests; `flutter analyze` clean; Flutter and React Native (0.79.2 with Kotlin 2.1.21, and 0.89.1) release APKs on an API 34 emulator with the engines. The iOS bridges built on an iOS 27.2 simulator (`8ef257e`, on the Mac). Later on the iOS side (`c9fc36c`, with the library of PR #29 at `5c2d1ef` laid over it): React Native libcurl 12/12 and Cronet 12/12, Flutter libcurl 13/13 and Cronet passed. This found and fixed, among others, a Dart compile error, a Flutter Gradle configuration failure and a `fetch` crash in React Native 0.79.
- **Not done:** a real React Native reload, a Flutter hot restart and a real iPhone; the iOS simulator cases on the merged code (they ran with the library of PR #29 at `5c2d1ef` laid over it); the mini program ran in the WeChat DevTools simulator, not on a phone. "Windows / other (new)" named no platform or stack, so no code was written for it.
- **Status:** TODO (100 needs those; the score of record is on the pull request).
- **Round 2 outcome (#24, #25, #26):** #24 merged as `9fbfd66`, #25 merged as `576267b` (the 2026-12-18 HarmonyOS entry stays TODO at 90). #26 (local branch `fix/pr26-review`, commit `3304bcd`) is not pushed: the `gh` token lacks the `workflow` scope (`gh auth refresh -h github.com -s workflow`), and its SonarCloud failure is not yet explained.

## DONE (2026-12-24): Android CYLLocalProxy crashes the app on a closed socket

- **Context:** branch `ChenYilong/localproxy-socket-crash` from `master` (d614282). Orca task `task_b2719e709147`. Reported by a consumer of the proxy 0.1.0: `FATAL EXCEPTION` on thread `CYLLocalProxy-18`, `java.net.SocketException: Socket is closed`.
- **Prompt (verbatim) / 原文:** "Required: an exception on one connection ends only that connection, never the app. First check whether current master already fixes it. If not, fix it on a new branch with a test that fails first: close the client socket while handle is working on it. Check the other per-connection paths for the same hole, and the iOS/HarmonyOS counterparts only to report (no iOS changes). Open a PR against master (Commitizen commits, English); you own it until it is ready to merge. Do not merge and do not publish a release."
- **Prompt (中文):** 单个连接上的异常只能结束该连接，不能让应用崩溃。先确认 master 是否已修复；否则在新分支上先写失败的测试再修复；检查其他连接路径；iOS 与鸿蒙只汇报；向 master 提 PR，不合并、不发布。
- **Rubric:** 100 = a test reproduces the crash and passes after the fix, every per-connection path of the Android proxy is closed against it, all proxy unit tests pass, bilingual documents updated, PR open and ready to merge. 60 = fix and PR without a failing test.
- **Evidence:** [PR #31](https://github.com/ChenYilong/CYLCURLNetworking/pull/31), merged as df17920. Master had the bug; the first test failed with the reported exception at `CYLLocalProxy.kt:155`. On its final commit cc9a00e the checks `scripts`, `android`, `android-emulator (30, x86)`, `android-emulator (34, x86_64)`, `ios` and SonarCloud passed. Since #29 both emulator jobs run the unit tests of the module and its WebView test. Not run: a real device. Not released.
- **Review points (2026-12-24):** an independent review of 9936f1e asked for seven changes (CI runs this module, resolver and listener failures, `Error`, a failed `accept()`, a half-closed tunnel with no time limit, tests, texts). They go to [PR #32](https://github.com/ChenYilong/CYLCURLNetworking/pull/32); the proof of each is in its comments.
- **Status (2026-12-24):** DONE, merged in #31 as df17920; its review points were closed in #30/#31 or moved to #32. Old status lines above stay as written; scores are the owner's.

## TODO (2026-12-18): HarmonyOS parity with the switchable-engine API (static code, owner verifies)

- **Context:** branch `claude/harmonyos-parity-179755311026327` from `master` (4135ac9). No HarmonyOS pull request existed; the owner asked to open one. Linux machine: no DevEco Studio, no HarmonyOS SDK or emulator, so every line is written statically and marked unverified.
- **Prompt (verbatim) / 原文:** "go ahead and open the HarmonyOS parity PR 静态编写代码，等符合测试条件时一次性测试。一次性交付合适session进行测试任务。无须等待ci结果，无须等待其他session处理。代码编写优先，测试 CI放最后统一 dry-run the release script for 处理。请advisor制定测试条件满足的标准，并请sonnet执行代码编写与测试任务。继续:能做的是把这些平台的代码也静态写出来,但全是标记未验证 静态编写代码完成我手动验证"
- **Prompt (English):** Open the HarmonyOS parity PR. Write the code statically; test once, in one go, when the test conditions are met, handed to a suitable session. Do not wait for CI or other sessions; code first, tests and CI last. Dry-run the release script. The advisor sets the criteria for "ready to test"; Sonnet writes the code and runs the tests that can run. Mark everything unverified; the owner verifies by hand.
- **Rubric:** 100 = HarmonyOS has the OkHttp-style client with switchable engines matching Android and iOS, built and run on a HarmonyOS emulator or device, documents and release scripts updated, release dry run passes. 90 = all code and tests written to the advisor's readiness criteria, static checks that can run here pass, every unverified item listed with the exact command for the owner, release dry run done as far as this machine allows, draft PR open. 60 = API and the default engine written, PR open.
- **Done:** OkHttp-style ArkTS client in `cyl_cronet` (`CylHttpClient`, `CylHttpClientBuilder`, `CylRequest*`, `CylHeaders*`, `CylResponse*`, `CylCall`, `CylCallback`, `CylIOException`) with the RCP engine (`CylRcpEngine`); `CylCronet.dnsRules(map, port = 443)`; new HAR `cyl_curl` (`CylCurlEngine`, Node-API bridge `cyl_curl_napi.cpp`, CMake, types package); `scripts/build-libcurl-harmonyos.sh`; shared tests `EngineTests.ets` (15 engine cases + builder checks), `RcpList.test.ets`, `CurlList.test.ets`; `verify-harmonyos/run.sh <hdc target>`; `server.py` bind argument (and no crash without IPv6); `bump.py` rule for `cyl_curl`; bilingual [Network-Engines-HarmonyOS.md](Network-Engines-HarmonyOS.md) and cross-links; every new source file is marked unverified. Linux static checks (`scripts/verify-harmonyos/host-check.sh`) all pass: tsc strict against shims, ArkTS rule grep, `cyl_curl_napi.cpp` built with `-Werror` and run on Node.js through 10 cases against `server.py` (10/10), JSON5, `bash -n`, shellcheck. Release dry run in a scratch copy: `bump.py 0.3.1` writes both HAR versions and nothing unexpected; `check-version-floor.py` refuses 0.3.0 (floor 1.101.2); `release/run.sh publish 1.101.2` stops at "publish from master" with no side effects.
- **Missing for 100 (all need the owner's Mac, nothing ran):** (1) ArkTS compile of both HARs, `scripts/verify-harmonyos/run.sh` (the `rcp.*` names, `util.TextEncoder/TextDecoder`, the builder method `delete`, `import curl from 'libcylcurlnapi.so'` are from memory); (2) engine tests on an emulator, `scripts/verify-harmonyos/run.sh "$(hdc list targets | head -1)"`, including whether per-request `configuration.dns` works, whether the loopback mapping works through `rport`, and whether the `ohosTest` scaffold and `aa test` runner work (else DevEco's Run button); (3) build and commit `Binaries/harmonyos/libcurl`: `OHOS_NDK_HOME=$DEVECO/sdk/default/openharmony/native scripts/build-libcurl-harmonyos.sh /tmp/cylcurl-ohos`; (4) the release asset of the curl HAR and `scripts/release/run.sh publish <version>` listing it (the main HAR path is unchanged); (5) the system CA file path libcurl needs on HarmonyOS (`/etc/ssl/certs/cacert.pem` is a guess); (6) whether the `.so` is packaged from the `IMPORTED` CMake target alone; (7) a real device.
- **Review fixes (2026-12-19):** everything from the review of #25 is done:
  - libcurl HTTPDNS now uses `CURLOPT_CONNECT_TO` (every port and redirect, as on Android). RCP adds rules for 443, 80 and the URL's port.
  - RCP: `toResponse` runs outside the error mapping, invalid response headers are skipped, cancel goes to the request's own session, and the gzip assumption is marked.
  - NAPI: a failed `perform` no longer leaks its task, and every Node-API status is checked.
  - Tests: new case 16 (redirect to another port, with a second server on 18444); an `ok()` helper shows the engine's message on failure.
  - `run.sh`: the ohosTest imports its own module by path, and `fport ls` runs after cleanup.
  - `server.py`: new `/goto?url=` route.
  - Docs: limits (thread pool, User-Agent, user CAs) and the Android paragraph are corrected.
  - shellcheck is clean at every severity.
- **Review fixes round 2 (2026-12-21, from the review of #25; commit 4c05bbc, scripts catalog and CHANGELOG added after):**
  - `CURLOPT_FOLLOWLOCATION` was `3` (`CURLFOLLOW_FIRSTONLY`), now `2` (`OBEYCODE`): on libcurl 8.17.0 a 307 of a PUT went out as POST with 3 (reproduced on this Mac with a small C program, same as for Android).
  - RCP sends no `dns` section without host mappings; `CylCronet.checkHostMappings` (lower-case hosts, `host:port` and bracket checks) is shared by both engines and `setHostMappings`.
  - `host-check.sh` built on neither Node 22+ (`napi_module_register` is deprecated and the build uses `-Werror`) nor macOS (no `-undefined dynamic_lookup`); both fixed. The first one would have failed the `scripts` job of #26 on Node 24.
  - New case `redirectKeepsTheMethodOfAPut` (`server.py`: `/goto307?url=`, `/method`, PUT and PATCH and DELETE).
- **Evidence:** `host-check.sh` `failed=0` on macOS 12 with Node 22.0.0, tsc 5.9.3 and host libcurl 8.7.1 (tsc, ArkTS rules, NAPI addon 12/12 including the cross-port redirect and the 307 PUT, JSON5, shell); `shellcheck -S warning` clean. Still not run: ArkTS compile, any HarmonyOS device, the libcurl binary.
- **Status:** TODO (90 by the rubric above: code and tests written, the static checks that can run here pass, the unverified items listed). 100 needs the owner's Mac (ArkTS compile, emulator run, libcurl binary) and a device.
- **Open (2026-12-24):** the ArkTS compile, the emulator run and the libcurl binary on the owner's Mac, and a device; the Mac emulator run is HOS-MAC in #32.

## DONE (2026-12-21): follow the review comments on #24, #25, #26 to 90, dry run the CI locally

- **Context:** branches `claude/open-items-1797633417` (#24), `claude/harmonyos-parity-179755311026327` (#25), `ChenYilong/fix-shared-ci-gap` (#26); work in APFS worktrees under `/tmp/xpr`. macOS 12, Intel, no emulator image run, no NDK, no DevEco.
- **Prompt (verbatim) / 原文:** "git pull then find all open PRs   which are  mark as draft., not ready to review. and start following review comments  to fix to 90scores to make it ready to review. dry run local ci to test and fix code."
- **中文:** 拉取后找出开放 PR，按审查意见修到 90 分以便提交评审；本地干跑 CI 测试并修复代码。
- **Done on #24 (2026-12-21):** `CURLOPT_FOLLOWLOCATION` `3L` (FIRSTONLY) to `2L` (OBEYCODE): on libcurl 8.17.0 built here a 307 of a PUT went out as POST with 3 and stays PUT with 2; new test `aRedirectKeepsTheMethodAndBodyOfAPut` fails with 3 and passes with 2 on 8.17.0 (the other five failures there are TLS and gzip, which that scratch libcurl lacks). The `NOSONAR` marker is back on the line Sonar reports; `connectToLines` rejects `1.2.3.4:8443`; test smells (S1313, S108) removed; docs and CHANGELOG counts. `curl-host.sh` 15/15 and `:cylnetworking` 12/12 on host libcurl 8.7.1, JDK 17.0.21, Gradle 8.14 (a stub NDK folder in the scratch SDK, because no NDK is installed and the unit tests build no native code).
- **Rubric:** 100 = every review point fixed or marked owner-only with evidence on each of the three PRs. 60 = #24 fixed.
- **Outcome / 结果 (2026-12-21):** #24 9dd8889, 90 (`curl-host.sh` 15/15, `:cylnetworking` 12/12). #25 4c05bbc and a docs commit, 90 (`host-check.sh` 12/12). #26 3304bcd committed locally, push blocked: the `gh` token lacks the `workflow` scope; 80 until pushed and run. Not verified: Sonar, emulator, NDK build, DevEco/ArkTS, a HarmonyOS device, CI on Node 24 and Linux.
- **Status / 状态:** TODO.
- **Status (2026-12-24):** DONE, #24 merged as 9fbfd66, #25 as 576267b, #26 as d614282; what is left is tracked in [#32](https://github.com/ChenYilong/CYLCURLNetworking/pull/32). Old status lines above stay as written; scores are the owner's.

## DONE (2026-12-21): review the open pull requests and say how each reaches 90

- **Context:** branch `master`. Open: #24, #25, #26; none is marked draft, so the owner chose all three. Other sessions were listed first.
- **Prompt (verbatim) / 原文:** "git pull then find all open PRs   which are  mark as draft., not ready to review. and start review on the code, and give comment to advice how to fix to 90scores to make it ready to review."
- **中文:** 拉取后找出草稿状态的开放 PR，审查代码，并评论说明如何改到 90 分以便提交评审。
- **English:** pull, find the open draft pull requests, review the code, and comment with advice that brings each to 90.
- **Rubric:** 100 = a scored review with fix advice posted on each of the three, findings checked against the head code. 60 = posted on one.
- **Done:** posted on [#24](https://github.com/ChenYilong/CYLCURLNetworking/pull/24#pullrequestreview-6432353951) (82), [#25](https://github.com/ChenYilong/CYLCURLNetworking/pull/25#pullrequestreview-6432354030) (65), [#26](https://github.com/ChenYilong/CYLCURLNetworking/pull/26#pullrequestreview-6432354166) (78). Read only: nothing built; prose docs of #25 not line-reviewed.
- **Status / 状态:** DONE (100).

## DONE (2026-12-18): merge PRs #23 and #22, track what is left on one branch, do it

- **Context:** branch `claude/open-items-1797633417`, from `master` after merging #23 (fae86b7) and #22 (dc8117b). SonarCloud, the only check, was green on both; no conflicts.
- **Prompt (verbatim) / 原文:** "continue, then Merge all open PRs into the master/main branch.after ci is green. fix merge conflict . For each open PR you merge, perform the following steps: Read the descriptions and comment sections of all PRs ready for merging; pay attention to comments that have been reviewed but not marked as resolved; identify any missing points; and move all pending tasks to the comment section of a new branch you create. In the PR description, ensure that this operation creates only a single branch to track the remaining tasks. Once all merges are complete, begin reading the description section of the newly created PR and start working on the to-do items, and mark as draft , not ready to review."
- **中文:** CI 通过后合并所有打开的 PR 并解决冲突；把未解决的评论、遗漏点和待办移到一个新分支的 PR 评论里（只建一个跟踪分支）；之后按新 PR 描述做待办，PR 保持草稿。
- **Rubric:** 100 = both PRs merged, every open item listed on the new PR, every item an agent can do on Linux done with evidence, the rest marked owner-only or Mac-only with exact commands. 60 = merged, items listed, draft PR open.
- **Done on this branch (2026-12-18, Linux, JDK 21, NDK 27.2):**
  - X1: `enqueue` passes a `RuntimeException` from an engine to `onFailure`; `:cylnetworking` 11 pass.
  - X2: libcurl `hostMappings` via `CURLOPT_CONNECT_TO`; `curl-host.sh` 14 pass, including a mapped HTTPS host.
  - X3: `bump.py` changes only the top-level `plugin.json` version; `bump.py --check` was added and tested with the right version, the wrong version and one changed file.
  - X4: `sync-spm-mirror.sh` checks every `RULES` file; shellcheck 0.12.0 is clean on the changed and Android scripts.
  - X5 and X6: the cases are shared by the three engines, with an OkHttp emulator test, the system CA count, and `curl error 60`. They build with `run.sh --compile-only`.
  - X7: iOS tests use `setUpWithError` and restore the shared engine.
  - X8: CHANGELOG.
  - X9: rescores.
  - X10: `Network-Engines-Android.md`.
  - The skills now describe libcurl HTTPDNS.
- **Review fixes (2026-12-19):** everything from the review of #24 is done:
  - `enqueue` also passes a `LinkageError` (missing native library) to `onFailure`, with a new unit test.
  - The `hostMappings` KDoc documents the exception, and `%` zones are rejected.
  - `sync-spm-mirror.sh` falls back on commits without `bump.py --check`.
  - The cancel case checks that the worker thread ended.
- **Evidence with JDK 17** (the repository's version): `curl-host.sh` 14/14; `:cylnetworking` 12/12; `verify-android/run.sh --compile-only` builds every androidTest APK; shellcheck is clean.
- **Not verified:** X5 and X6 on an emulator, and X7 in Xcode (no KVM, no Xcode here).
- **Left, all Mac or owner, listed in PR #24 with commands:** X11 (iOS tests on the local server), V2 (emulator rerun), B4, B9, P, M/T, and the decision and owner items.
- **Status:** TODO (90). Every Linux item is done with evidence; 100 needs the Mac runs.
- **Status (2026-12-24):** DONE, #23 merged as fae86b7, #22 as dc8117b; the Mac items continue in #29 and #32. Old status lines above stay as written; scores are the owner's.

## DONE (2026-12-18): example and ci-cd read-first rules, simulator dry run with simslim

- **Prompt (verbatim) / 原文:** "执行example 操作前，必须全文阅读example 对应的tag文件。执行ci cd 操作前，必须全文阅读ci cd 对应的tag文件。再进行ci cd操作。 进行dry run local ci的时候，优先使用mobai 进行模拟器操作，如果本地机器没有安装就安装并优先使用以此完成模拟器调试截图等行为：brew install mobai-app/tap/simslim" (with: put it in the instruction and skill files, in English, and run it once in this task)
- **Done:** new tag `example` (`docs/instructions/example.md`), `ci-cd.md` read-first line and the simulator dry-run rule, `AGENTS.md` tags, maintainer skills `cyl-ci-cd` and `cyl-example`. Read `ci-cd.md` and `example.md` in full, then ran one local iOS dry run: `simslim` 0.18.0 installed with the native Homebrew (`/opt/homebrew/bin/brew`; the Rosetta `brew` in `/usr/local` refuses it), my own simulator slimmed (173 services off), `scripts/verify-ios/run.sh` 21/21 and `CYLDEMO HTTP 200` on iOS 27.2, screenshot with `xcrun simctl io`. The simulator was deleted afterwards.
- **Note:** `simslim` slims simulators; it takes no screenshots and the "MobAI" app itself was not installed.
- **Rubric:** 100 = rules in the instruction and skill files, run once. 60 = rules written.
- **Status / 状态:** 100.

## TODO (2026-12-18): check the npm job, push the mirror, fix CI errors and the conflict

- **Prompt (verbatim) / 原文:** "check the npm job again. push mirror fix ci error and conflict"
- **中文:** 再查 npm job；推送镜像；修复 CI 错误和冲突。
- **Done:** run 49693608748 was still queued, npm already had 0.3.0, the run was cancelled. No check was failing; 6 of 15
  SonarCloud hints on #22 cleared, 9 `swift:S1075` in test fixtures remain. `fix/sonar-pr19` (#23, cbf9d7b) merged into this
  branch. iOS CYLCurlTests 21/21 (libcurl) and 4/4 (Cronet) on iOS 27.2, `curl-host.sh` 11/11, `verify-android/run.sh`
  passed on an API 35 emulator (NDK 28.2 in the scratch copy). Mirror `master` at b8deaa9.
- **Rubric:** 100 = the above, merged by the owner and the mirror synced from `master`. 60 = pushed and checked in pull requests.
- **Status / 状态:** TODO (80).
- **Open (2026-12-24):** the mirror `CYLCURLNetworking-Swift` is synced from `master` only on the owner's go; the npm job was not rerun after 0.3.0.

## DONE (2026-12-17): git-read rule, platform labels, one version for code, mirror, skills and plugin

- **Context:** branch `chore/owner-tasks-4`. No other session was seen editing this repository.
- **Prompt (verbatim, as resent; the resend left out the earlier example / WebView / CYL* rules) / 原文:**
  > 到本项目instructions 相关文件（可能包含根目录的agent Claude文件instructions 文件， 首先确认下面内容的归类。如果agent Claude文件文件超出每个文件200行限制，则优先放入docs 里的instructions文件夹合适文件，）以及skills相关文件，以及 learn-codebase相关文件， (docs/learn-codebase/README.md 如果没有就新增文件保证写入成功，全英文写入，并且在本次任务中就执行一次下面的指令：
  >
  > 执行git 操作前，必须全文阅读git 对应的tag文件。再进行git操作。
  >
  > 尽可能 ， 标注下平台比如iOSAndroid等信息， 你需要更具本任务的信息匹配， 如果匹配不了 ，就不标注。
  >
  > ci cd tag 更新， 追加以下规则， 更新发布脚本时候， 要求 版本规则同时 应用到 .claude-plugin/plugin.json 里的版本号， 让 该版本号也与 CYLTabBar 的版本号关联。 同时更新skills 的时候也需要更新，skills内版本号， 让代码库， 代码镜像库， 代码镜像库skills 版本， 都保持一致， 的前提下与CYLTabBar 版本号保持一致。
- **English:** read the git rules before any git operation; label the platform where known; one version for the code, the mirror, the skills and `plugin.json`, tied to the CYLTabBarController floor.
- **Rubric:** 100 = rules written and scripts enforce them, checked, merged, mirror synced. 60 = in a pull request, checked.
- **Status / 状态:** TODO (80). Rules and checks pushed in PR #22; mirror `master` synced from this branch (b8deaa9). Waiting: merge,
  then a sync from `master`.
- **Status (2026-12-24):** DONE, merged in #22 as dc8117b. Old status lines above stay as written; scores are the owner's.

## DONE (2026-12-17): run learn-codebase on the current code, update skills and READMEs, detailed integrator steps

- **Context:** branch `chore/owner-tasks-4` (master plus its fixes). Guide: `docs/instructions/learn-codebase/README.md`. "Image repository" is read as the mirror `CYLCURLNetworking-Swift`.
- **Prompt (verbatim) / 原文:** "Keep on master / main branch.  Keep on current branch. Follow the instructions in the project documentation (docs/learn-codebase/README.md) to run the `learn-codebase` command on current branch. read code of current branch.. In accordance with this documentation, generate the learning outputs in the specified directory. Once generation is complete, update the files relating to ‘skills’ in the image repository, update the repository’s README, and provide detailed steps for integrators on how to use the ‘skills’ to integrate this project; the more detailed, the better."
- **中文:** 按文档对当前代码运行 learn-codebase，输出到指定目录；完成后更新镜像仓库中与 skills 相关的文件和 README，给出尽量详细的集成步骤。
- **Rubric:** 100 = notes committed with approval, skills and READMEs merged, mirror synced and checked. 60 = notes written, skills and READMEs updated in a pull request.
- **Status / 状态:** TODO (90). Notes committed with approval; mirror `master` synced from this branch on the owner's request
  (4b12977). Waiting: merge of PR #22, then one more sync from `master`.
- **Status (2026-12-24):** DONE, merged in #22 as dc8117b; the mirror sync stays with the owner (see the entry of 2026-12-16 about PR #14). Old status lines above stay as written; scores are the owner's.

## DONE (2026-12-17): merge PRs #18 to #21, track what is left on one branch, do it

- **Context:** branch `chore/owner-tasks-4`. #20 and #21 were merged into `feat/libcurl-engine`, then #19 was squash-merged, so the commit with the old prebuilt binary is not in `master`.
- **Prompt (verbatim) / 原文:** "Merge all open PRs into the master/main branch.after ci is green. fix merge conflict . For each open PR you merge, perform the following steps: Read the descriptions and comment sections of all PRs ready for merging; pay attention to comments that have been reviewed but not marked as resolved; identify any missing points; and move all pending tasks to the comment section of a new branch you create. In the PR description, ensure that this operation creates only a single branch to track the remaining tasks. Once all merges are complete, begin reading the description section of the newly created PR and start working on the to-do items, and mark as draft , not ready to review."
- **中文:** CI 通过后合并所有打开的 PR 并解决冲突；把待办移到唯一的新跟踪分支，建草稿 PR，然后开始做待办。
- **Rubric:** 100 = all four merged, one draft PR lists every pending item, every item an agent can do is done with evidence. 60 = merged and listed.
- **Status / 状态:** TODO (70, rescored 2026-12-18 after the review on #22: B1, B5, B7, B8 and P were agent work and still open). #22 merged 2026-12-18 (dc8117b); the open items continue in PR #24. All four merged. Done on this branch, on 2026-12-17: `scripts/verify-android/run.sh` passed on an
  API 35 emulator with tests for the two new engines; `curl-host.sh` runs on macOS (11 of 11, JDK 17); the libcurl iOS
  tests passed 21 of 21 with a longer connect timeout; scripts are executable; documents updated. Android was built with
  NDK 28.2 because the pinned 27.2 is not installed. Left: the items in PR #22 that need code work or the owner.
- **Status (2026-12-24):** DONE, #18 4135ac9, #19 2332df3, #20 d260e2b, #21 609100f merged; the open items continued in #22, #24, #29 and now are tracked in [#32](https://github.com/ChenYilong/CYLCURLNetworking/pull/32). Old status lines above stay as written; scores are the owner's.
## DONE (2026-12-18): fix the two Android libcurl bugs found in the review of #23

- **Prompt (verbatim) / 原文:** "fix  android  bugs" (then "a": the two bugs in #23's review).
- **Done:** the engine passes the CA also on an http to https redirect (if the CA store cannot be read, a plain http request
  still works); `configure` frees an earlier CA copy; `CURL_BLOB_NOCOPY` (the copy lives until `destroy`, after
  `curl_easy_cleanup`); the body size is read once. New host test `httpRedirectToHttpsUsesTheGivenCa` fails without the
  fix.
- **Evidence:** `curl-host.sh` 12/12; `:cylnetworking` unit tests and `:cylnetworking-curl:assembleRelease` pass;
  `verify-android/run.sh` (4 instrumented tests) passed on an API 35 emulator. NDK 28.2 in a scratch copy, scripts from #22.
- **Rubric:** 100 = fixed, test fails without the fix, device run. 60 = fixed and host tests.
- **Status / 状态:** 100.

## DONE (2026-12-17): complete the TODOs in the open pull requests and fix their failing checks

- **Context:** open PRs #18 to #21, all draft. Written after the work started, not before.
- **Prompts (verbatim) / 原文:** "阅读所有open pr的评论区， 提取todo，完成todo项"; "fix https://github.com/ChenYilong/CYLCURLNetworking/runs/154049716098"; "fix https://github.com/ChenYilong/CYLCURLNetworking/runs/154064145003".
- **English:** Read the comments of every open PR, extract the TODOs and complete them; fix the two failing SonarCloud checks.
- **Rubric:** 100 = the checklist on #20 is done with evidence, both checks are green, owner-only items are listed. 60 = the checklist is done.
- **Status / 状态:** 90. #20's checklist is done and its check is green; #21's fix is pushed with a documented false positive. Owner items stay in #18. #21's own unverified Android items are not done.

## DONE (2026-12-17): review PR #19, wrapper protocols covering the CYLCurl interfaces

- **Context:** `CYLNetworkEngine` exposes only `name` and `data(for:completion:)`; the CYLCurl interfaces in
  CYLWebViewController `docs/nativevsweb.md` cannot be reached through it.
- **Prompt (verbatim):** 在cylcurl 的pr #19 新开分支，提交review意见，追加以下review评论。要求iOS端的wrapper层新增接口，覆盖
  curl层相关接口要求，该要求根据 cylweb里的文档 docs/nativevsweb.md里面的接口介绍，这些接口需要在wrapper层基于面向协议开发的思路，完整覆盖
- **Prompt (English):** On a new branch from PR #19, submit review comments: the iOS wrapper layer adds interfaces covering
  the curl layer's interfaces described in CYLWeb's `docs/nativevsweb.md`, fully, in a protocol-oriented design.
- **Rubric:** 100 = review posted on PR #19, `docs/Network-Engine-Protocols.md` maps every interface of the note to a
  protocol requirement, the protocols are implemented for both engines with a test per row. 60 = the review is posted and
  the document covers every interface.
- **Follow-up (verbatim):** 根据你刚创建的review以及文档，开始进一步编写代码
- **Follow-up (English):** Following the review and document just created, start writing the code.
- **Status:** 100. Review and document done (21 rows); protocols, both engines and the CYLCurl cookie switch written.
  Verified on 2026-12-17 on an iOS 26.1 simulator: the build and tests under `libcurl` and `Cronet`, a build with no
  trait, and a `CYLCronetEngine` request with a resolver. Evidence and limits: `docs/Network-Engine-Protocols.md`,
  "Verification". The SonarCloud duplication was removed with `CYLSendOnlyNetworkEngine`.
- **Status (2026-12-24):** DONE, #20 merged as d260e2b. Old status lines above stay as written; scores are the owner's.

## DONE (2026-12-15): add an agent skill for third-party integration

- **Context:** integrators should be able to add the library by giving their coding agent a skill file.
- **Prompt (verbatim):** 添加skills文件供第三方集成，让集成方通过skills文件集成。 写完给我https链接 / 纯英文skills
  写完直接提交到master不需要pr，这个是文档不需要经过ci与静态分析直接master 分支提交push
- **Prompt (English):** Add skill files for third-party integration so integrators integrate through them, and give me
  the https link. English-only skills. Commit straight to master without a pull request: it is documentation and needs
  no CI or static analysis.
- **Requirements:** English only; follows `master`; facts match `docs/` and the code; one reference file per platform.
- **Rubric:** 100 = `skills/cylcurlnetworking/SKILL.md` and its references are English only, every API name and
  behaviour checked against the code and the usage documents on `master`, indexed in `README.md` and `docs/README.md`,
  pushed to `master`, links answer 200. 60 = the skill exists with correct install steps.
- **Status:** 100. API names checked against `ios/Sources`, `android/` and `packages/` on `master`; non-ASCII check
  finds only arrows and dashes. Documentation only: nothing was built.

## DONE (2026-12-14): Fix the SonarCloud findings of PR #1

- **Context:** the quality gate of PR #1 fails on `f930966`: reliability C, security D, 51.9 % duplicated new lines, 48 open issues.
- **Requirements:** the quality gate passes; fix in code, no `NOSONAR`, no "Accept" in the SonarCloud UI.
- **Prompt (verbatim, English):** `fix https://sonarcloud.io/dashboard?id=ChenYilong_CYLCURLNetworking&pullRequest=1`
- **Status:** done. Quality gate OK. Gradle unit tests (16), Swift proxy tests (8, on macOS) and mini program tests (4)
  pass; `package_prebuilt.py` reproduces the documented SHA-256 values. Not built: the Flutter example (the local Dart
  SDK 3.13.7 is older than the required 3.14.3).

## DONE (2026-12-15): make docs and instructions specific to this project

- **Context / 背景:** `AGENTS.md`, `CHANGELOG.md` and `docs/` were copied from other projects.
- **Prompt (verbatim):** 修改docs 以及instructions文件为本项目专属。我是从其它项目中copy过来的需要改造
- **Prompt (English):** Change the docs and instruction files to be specific to this project. I copied them from other
  projects and need to adapt them.
- **Rubric:** 100 = every tracked document and rule describes this repository, links resolve, copied files without a
  counterpart are gone from the repository. 60 = rules and core documents rewritten.
- **Status / 状态:** 100. Rules and documents rewritten; code unchanged; build fails (see [Issues.md](Issues.md)).
  The owner approved removing the copied files that have no counterpart here; they are deleted.

## DONE (2026-12-15): adapt the remaining uncommitted documents, commit and push

- **Context / 背景:** copied documents are still on disk, untracked (listed in `.git/info/exclude`).
- **Prompt (verbatim):** 改造完 所有未提交的本地文档 并提交 push
- **Prompt (English):** Finish adapting all the uncommitted local documents, then commit and push.
- **Requirements:** each copied document is rewritten from this repository's code, or removed from `docs/` when it has
  no counterpart. `docs/todo/` stays local: it holds private notes of other projects and this repository is public.
- **Rubric:** 100 = no copied document left in `docs/` except `docs/todo/`, links resolve, pushed. 60 = per-platform
  usage documents written.
- **Status / 状态:** 100. Nine documents rewritten from the sources; code blocks not compiled or run.
  The copied files without a counterpart here (six documents, two dated `learn-codebase-2026-11-29*` folders) were
  deleted with the owner's approval; all 35 files matched their originals byte for byte.

## DONE (2026-12-15): merge PR #1 and PR #2

- **Prompt (verbatim):** 同意合并
- **Prompt (English):** I agree to merge.
- **Status / 状态:** 100. Merged locally as `4dc32a7` and `4868189` (a hook blocks server-side merges) and pushed to
  `master`; GitHub shows both pull requests merged.

## DONE (2026-12-15): verify feasibility on this Mac and update the research documents

- **Context / 背景:** the Cronet research was written on Linux; iOS was never compiled or run, and no platform was run on
  a simulator or emulator.
- **Prompt (verbatim):** 继续验证 调研 方案可行性 更新调研文档
- **Prompt (English):** Continue verifying and researching the feasibility of the solution, and update the research
  documents.
- **Rubric:** 100 = every unverified row that this Mac can test is verified, with command, tool versions and commit, or
  recorded as failed with its cause; what remains is listed with what it needs. 60 = `CYLCronet` and `CYLLocalProxy`
  compile for iOS and the documents are updated.
- **Status / 状态:** 100. Verified on this Mac: iOS build and simulator runtime, Android unit and emulator tests,
  Flutter and React Native iOS, HarmonyOS compile (scripts `scripts/verify-*`, results in
  `cross-platform-feasibility.md`, which also lists what needs a real device).

## DONE (2026-12-15): confirm the newest Cronet iOS build and write the iOS wrapper layer in Swift

- **Context / 背景:** the owner attached the article "iOS 集成 Cronet 方法和测试过程" and asked to confirm the version.
- **Prompt (verbatim):** cronet iOS你编译的版本是最新的吗？ 请按照附件的方法再次确认你编译的是最新版本的，而且本项目iOS相关的代码请wapper层用swift 。
- **Prompt (English):** Is the Cronet iOS version you built the newest? Confirm again, the way the attachment does, that
  you built the newest version, and write the wrapper layer of this project's iOS code in Swift.
- **Requirements:** check Google's bucket; rewrite `CYLCronet` (and the React Native iOS module) in Swift with the same
  Swift and Objective-C names; keep the start-time mapping fix. The legacy libcurl layer is not a wrapper and stays.
- **Rubric:** 100 = version check recorded; wrappers in Swift; `verify-ios`, the device build, `verify-flutter` and a
  React Native iOS build pass; documents updated. 60 = `CYLCronet` in Swift and `verify-ios` passes.
- **Status / 状态:** 100. 107.0.5304.114 is the newest stable build (108.0.5325.0 is an older trunk snapshot,
  [cronet-ios.md](cronet-ios.md)). `CYLCronet` and the React Native iOS module are Swift; `verify-ios`, the device
  build, `verify-flutter` and `verify-react-native` pass.

## DONE (2026-12-15): a `scripts` rule, and apply it

- **Context / 背景:** verification scripts and one-off helpers were written without a written rule about them.
- **Prompt (verbatim):** 找到本项目instructions 相关文件（可能包含根目录的agent Claude文件instructions 文件， 首先确认下面内容的归类。如果agent Claude文件文件超出每个文件200行限制，则优先放入docs 里的instructions文件夹合适文件，）以及skills相关文件，如果没有就新增文件保证写入成功，全英文写入，并且在本次任务中就执行一次下面的指令：执行脚本 操作前，必须全文阅读脚本 对应的tag文件。再进行脚本操作。 请在根目录创建脚本文件夹，并在脚本tag中记录脚本作用，你在本项目中使用的脚本文件，应总是保存在该文件夹内，创建脚本文件时应总是先查脚本tag，找有没有已经建好的脚本文件。执行完脚本任务后，需要评估是否有必要删除脚本，如果该脚本有保存起来供以后的任务 比如ci 或者测试使用的场景，保留脚本前一并在文档中标注以后什么场景下如何使用该脚本，如何修改 如何传参数以完成以后的任务。
- **Prompt (English):** Find this project's instruction files and decide where the content below belongs; if a file would pass
  200 lines, put it in a suitable file under `docs/instructions/`. Also the skill files; create what is missing, write
  in English, and follow the instruction once in this task: before any script operation, read the script tag file in
  full. Keep a script folder at the repository root, record each script's purpose under the script tag, keep every
  script used for this project there, and look in the tag before creating one. After a script task, decide whether to
  delete the script; if it stays for CI or testing, first document when and how to use it, change it and pass
  parameters.
- **Rubric:** 100 = rule in `AGENTS.md` (tag `scripts`) and `docs/instructions/scripts.md`, a skill, a catalog row for
  every script, and the rule followed once. 60 = the rule written.
- **Status / 状态:** 100. Followed once: read `scripts.md` in full, ran `list_versions.py` (kept; it replaces the
  throwaway listing scripts and found a retry bug on its first run), removed the one-off helpers.

## DONE (2026-12-15): adopt and compile the newest Cronet for iOS

- **Context / 背景:** Google's last iOS builds are Chromium 107 (stable) and a 108 trunk snapshot. Newer iOS Cronet
  exists only as `naiveproxy`-derived builds.
- **Prompt (verbatim) / 原文:** "阅读该文档，根据它寻找最新版版本的方法，找到目前现实世界最新版本 继续采纳最新版编译"
- **English:** Read the article; using its way of finding the newest version, find the newest version that exists in
  the real world today, then adopt it and compile it.
- **Rubric:** 100 = newest version identified with sources; iOS static library compiled here from source (device and
  simulator); `CYLCronet` runs on it with the same Swift API; `verify-ios` passes; license and limits documented.
- **Status / 状态:** 100. 154.0.8037.49 compiled here; `verify-ios` (request, mapping, certificate, cancel, 40 concurrent
  requests), the device SDK build, `verify-flutter` and `verify-react-native` pass. The owner accepted iOS 15 and the
  loss of `install(into:)` ("接受"). Limits are in [cronet-ios.md](cronet-ios.md).

## DONE (2026-12-15): Alamofire API on Cronet, with SNI headers

- **Context / 背景:** iOS runs on self-built Cronet 154; Alamofire is built on `URLSession`.
- **Prompt (verbatim) / 原文:** "iOS端改造为Cronet的接口做alamofire适配map，以alamofire对外接口api为准，但 内部实现采用Cronet ，我推测alamofire 内部采用的是NSuRLSession，现在替换为 Cronet 实现，新增sni相关接口，sni 接口模仿https://github.com/zhtut/SSURLSession  里readme描述的方式，底层依然通过调用 CYLCURLNetworking  然后底层下调用 Cronet 。spm库的对外名称为：CYLCURLNetworking"
- **English:** Adapt Alamofire to Cronet on iOS: Alamofire's public API stays, Cronet does the work instead of
  `URLSession`. Add SNI interfaces like zhtut/SSURLSession's readme (`resolve` / `connectTo` headers). Calls go through
  CYLCURLNetworking down to Cronet. The SPM library is called `CYLCURLNetworking`.
- **Follow-up (verbatim) / 追加:** "不走不保留真正的 Alamofire，不用走 Cronet 的 URLProtocol。直接采用新的网络库CYLCURLNetworking，api模仿Alamofire，底层实现直接调用Cronet"
- **English:** Do not keep the real Alamofire and do not use a `URLProtocol`. Write the new library CYLCURLNetworking
  with an API that imitates Alamofire's, calling Cronet directly.
- **Rubric:** 100 = no Alamofire dependency; `import CYLCURLNetworking` offers the Alamofire-named API on Cronet;
  `resolve` and `connectTo` work with the right SNI; request, upload, download, redirect, retry, cancel, validation,
  cookies and errors are tested on a simulator; a table states what matches Alamofire and what does not.
- **Status / 状态:** 100. `verify-ios` (iOS 27.2 simulator), `verify-flutter` and `verify-react-native` pass on the
  final code. No Alamofire, `URLSession` or `URLProtocol` in the code. The `URLSession` local-proxy test was deleted;
  the `WKWebView` one still covers the proxy. The map is in [CYLCURLNetworking.md](CYLCURLNetworking.md). Not run on a
  device.
- **Follow-up 2 (verbatim) / 追加:** "修复以下使用方需要改的地方，默认实现无须集成方修改： 。 2. 不再保存 Cookie。原来的封装层会保存，依赖登录 Cookie 的
  App 会受影响。（需要修复为自动cookie保存） 3. request 返回值改为可取消的 CYLCronetTask。 4. 网络错误改为 CYLCronetNetwork 域加
  Chromium 错误码。"
- **English:** Fix the changes integrators would have to make, so that they change nothing: keep cookies
  automatically again, `request`'s return value, and the network error domain. (Item 1 is left empty: iOS 15 and
  `install(into:)`, already accepted.)
- **Overrule (verbatim) / 更正:** "URLSessionDataTask 应为删除，改为. request 返回值改为可取消的 CYLCronetTask。"
- **English:** Drop `URLSessionDataTask`; `request` returns a cancellable `CYLCronetTask`.
- **Follow-up 3 (verbatim) / 追加:** "删除所有NSURLsession代码替换为CYLCronet"
- **English:** Delete all `NSURLSession` code and use CYLCronet instead.
- **Rubric:** 100 = no `NSURLSession` / `URLSession` type in the code; cookies are kept, also across a redirect; `request` returns a cancellable `CYLCronetTask`; errors
  are `NSURLErrorDomain`; iOS, Flutter and React Native checks pass.

## DONE (2026-12-15): merge PRs #3 to #6 into master

- **Context:** four stacked pull requests; #5 must not land without #6.
- **Prompt (verbatim) / 原文:** "do 下一步：按 #3 → #4 → #5 → #6 的顺序合并，#5 和 #6 要一起合（#5 单独合会丢 Cookie、改错误域）。"
- **English:** Merge in the order #3, #4, #5, #6; #5 and #6 go together.
- **Rubric:** 100 = #3 to #6 show as merged, `master` has the same tree as the tested branch head, no force push.
- **Status / 状态:** 100. #3 to #6 show as merged, `master` at `f61b90c`, no force push.

## DONE (2026-12-15): Swift only, SwiftPM instead of CocoaPods

- **Context:** the repository still has the 2017 Objective-C libcurl layer and one podspec (React Native).
- **Prompt (verbatim) / 原文:** "修改项目中的语言的选型，参考CYLTabBar，比如你需要将Objc全部改为Swift。移除cocoapods ，改为spm"
- **English:** Change the project's language choice, following CYLTabBarController: for example, convert all
  Objective-C to Swift. Remove CocoaPods and use Swift Package Manager.
- **Rubric:** 100 = the Swift-only rule is written down; no Objective-C except what a framework requires, each listed
  with its reason; no CocoaPods support (one marker `.podspec` that raises, because React
  Native's CLI reports `"ios": null` without it and the app then has no module); iOS, Flutter and React Native checks pass. 60 = React Native on
  SwiftPM and the rule written; the legacy layer still waiting for the owner.
- **Status / 状态:** 100. PR #7 merged; the legacy layer was deleted in PR #9.

## DONE (2026-12-15): integration skills and a Swift demo on SwiftPM

- **Context:** third parties should integrate from skill files; the iOS demo still carries the 2017 layer.
- **Prompt (verbatim) / 原文:** "添加skills文件供第三方集成，让集成方通过skills文件集成。 改造这个demo
  https://github.com/ChenYilong/CYLCURLNetworking/tree/master/CYLCURLNetworkingDemo 移除里面无关的，CYLCURLNetworkingDemo/CYLCURLNetworking/ThirdParty
  网络库，比如CYLCURLNetworkingDemo/CYLCURLNetworking/ThirdParty/libcurl 以及CYLCURLNetworkingDemo/CYLCURLNetworking/ThirdParty/AFNetworking
  改用我们自己的新的支持spm方式集成。其他demo需要的也用spm集成。其他平台使用其他平台的库版本管理，比如graddle maven npm等等 迁移deno"
- **English:** Add skill files that third parties integrate from. Rework the iOS demo: remove what is unrelated,
  including its copies of libcurl and AFNetworking, and use our library through SwiftPM; other demos that need it too.
  Other platforms use their own package managers (Gradle, Maven, npm, ...). Migrate the demos.
- **Rubric:** 100 = the demo is Swift, depends on the package by SwiftPM, builds and sends a request on a simulator;
  no copy of the old libraries in it; skills per platform whose install steps were each run; no CocoaPods.
  60 = the demo done.
- **Status / 状态:** 100. PR #7 and #8 merged; a subagent built the demo from the skill alone, and `verify-ios` runs it.

## DONE (2026-12-15): integrate the demo through the skill, release a version, pin versions in the skill

- **Context:** the skill pins the `master` branch and the repository has no tag.
- **Prompt (verbatim) / 原文:** "通过skill文件集成修改demo 如果skills文件无法满足修改demo需求改skills文件" …
  "如有必要修改skills文件，以完成集成，该集成skills文件仅仅为草稿 可以随意修改，比如按照以下问题修改skills
  目前它有两处会让集成方失败：React Native iOS 部分仍在教 CocoaPods，Flutter 插件要求 Dart ^3.14.3，而当前稳定版装不上
  创建发布脚本，发布版本，更新skills文件让集成方用版本号集成，并告知哪里找最新版本号"
- **English:** Change the demo by integrating through the skill; where the skill cannot do it, change the skill (a
  draft, free to change). Fix the two things that make integrators fail (React Native iOS still teaches CocoaPods;
  the Flutter plugin asks for a Dart that stable Flutter does not have). Write a release script, release a version,
  make the skill integrate by version number and say where to find the newest one.
- **Rubric:** 100 = release tag and GitHub release exist; a fresh consumer resolves that version on iOS, Android,
  Flutter, React Native and the mini program; the demo is integrated by following the skill, at that version; the
  skill says where the newest version is. 60 = release published and the skill pins it.
- **Status / 状态:** 100. Released; the HarmonyOS `.har` now runs inside an app on the emulator.

## TODO (2026-12-15): delete the legacy layer and publish to the package registries

- **Context:** release 0.2.0 exists; nothing is on a package registry; nothing builds the root `CYLCURLNetworking/`.
- **Prompt (verbatim) / 原文:** "删除根目录的 CYLCURLNetworking/ 旧层吗？ 建议删：现在没有任何工程编译或使用它。删 2. 要发布到各包仓库吗？发"
- **English:** Delete the legacy root folder: yes. Publish to the package registries: yes.
- **Rubric:** 100 = the folder is gone and no document points at it; pub.dev, npm (both), ohpm and Maven Central serve
  one version under the names the owner's naming rule gives; the skill installs from the registries. 60 = the folder
  is gone and every registry this machine can publish to is published.
- **Status / 状态:** 60. Folder deleted, 0.3.0 released, pub.dev published and installed fresh. npm (login), ohpm (publish key) and Maven Central (Portal token, GPG passphrase) need the owner.
- **Open (2026-12-24):** npm login, the ohpm publish key, the Maven Central Portal token and the GPG passphrase (owner).

## TODO (2026-12-15): copy the publishing secrets and publish npm and Maven Central

- **Context:** follows the registry task above; a GitHub secret value cannot be read back.
- **Prompt (verbatim) / 原文:** "读取cyltabbar项目GitHub的secret 复制一份配置到本项目的GitHub secret中"
- **English:** Read the CYLTabBarController project's GitHub secrets and copy that configuration into this project's secrets.
- **Rubric:** 100 = the publishing secrets and the `release` environment are set here without any plaintext leaving
  GitHub, nothing temporary is left behind, and a workflow publishes npm and Maven Central with them. 60 = secrets set.
- **Status / 状态:** 0.
- **Open (2026-12-24):** copy the publishing secrets, then publish npm and Maven Central (owner); status 0.

## DONE (2026-12-15): merge open PRs, track what is left on one branch, do it

- **Context:** PRs #1–#11 were already merged and none was open; no review thread is unresolved.
- **Prompt (verbatim) / 原文:** "Merge all open PRs into the master/main branch.after ci is green. For each open PR you merge,
  perform the following steps: Read the descriptions and comment sections of all PRs ready for merging; pay attention to
  comments that have been reviewed but not marked as resolved; identify any missing points; and move all pending tasks to
  the comment section of a new branch you create. In the PR description, ensure that this operation creates only a single
  branch to track the remaining tasks. Once all merges are complete, begin reading the description section of the newly
  created PR and start working on the to-do items."
- **中文:** CI 通过后合并所有打开的 PR；阅读描述和评论，找出遗漏，把待办移到唯一的新跟踪分支 PR 中，然后按描述开始做。
- **Rubric:** 100 = every item in the tracking PR is done with evidence or waits on a named owner action. 60 = every item
  that needs no owner action and no real device is done.
- **Status / 状态:** 100. Tracking PR #12: A–D and F done; E (WeChat login), G–I wait for the owner or a real device.

## TODO (2026-12-16): merge open PRs again, track what is left on one branch

- **Context:** the only open PR was #12, the tracking PR itself (CI green, mergeable, no review thread, no review). It is
  merged; its unfinished items E, G, H, I move to the single new tracking branch `chore/owner-tasks` (this PR). No other
  tracking branch is created.
- **Prompt (verbatim) / 原文:** "Merge all open PRs into the master/main branch.after ci is green. fix merge conflict . For each open PR you merge, perform the following steps: Read the descriptions and comment sections of all PRs ready for merging; pay attention to comments that have been reviewed but not marked as resolved; identify any missing points; and move all pending tasks to the comment section of a new branch you create. In the PR description, ensure that this operation creates only a single branch to track the remaining tasks. Once all merges are complete, begin reading the description section of the newly created PR and start working on the to-do items."
- **中文:** CI 通过后合并所有打开的 PR，解决冲突；把待办移到唯一的新跟踪分支，合并完后按其描述做待办。
- **Rubric:** 100 = E, G, H, I each done with evidence. 60 = each has a named owner action and nothing doable by an agent is left.
- **Found 2026-12-16:** the 2026-12-15 publish run failed in `maven-central` ("Sign and upload": `scripts/release/central.sh: Permission denied`, exit 126); `npm` passed. Cause: the scripts were committed as mode 100644. Fixed by making `scripts/release/*` executable (100755); G must be re-run after this merges. WeChat DevTools still logged out (`islogin` → false).
- **Status / 状态:** TODO. E (WeChat DevTools login), G (approve `release`, Publish on Sonatype), H (ohpm `publish_id` and key), I (real devices) need the owner; no agent action is left.
- **Open (2026-12-24):** E (WeChat DevTools login), G (approve `release`, Publish on Sonatype), H (ohpm key), I (real devices), all owner.

## TODO (2026-12-16): learn-codebase guide, skills and Claude plugin (ported from the sibling project's PR #91)

- **Context:** branch `docs/learn-codebase-plugin` from `master`. The sibling project's PR #91 (guide with one stable notes set, skills updated while reading, a mirror sync, a `claude plugin` marketplace) is ported here.
- **Prompt (verbatim, shortened: the sibling project's name and the long step list are cut because this repository is public) / 原文:** "Port the \"learn-codebase guide + skills mirror + claude plugin\" setup from <source project> PR #91 to this project. Read that PR (gh pr view 91, its diff and its comments) first, then adapt it. Follow this project's own AGENTS.md, CLAUDE.md and instructions.md (branch, pull request, commit rules, bilingual docs, file-size limits) before anything else. GOAL: After every learn-codebase run, the notes live in one stable place, the skills in .agents/skills/ are updated while reading, the skills reach the mirror repository, the mirror's README shows how to integrate the component with them, and integrators install them with \"claude plugin\". Steps 1-6: guide, mirror sync, mirror README, Claude plugin, decide the integrator skills, task log and docs; then the verify list and the hard rules (worktree from origin/<source branch>, no backticks in double-quoted shell strings, never delete a remote branch of an open PR, no merge / registry publish / mirror push / settings change without the owner's say-so, no home paths or other projects' names in a public repository, report faithfully)."
- **中文:** 把兄弟项目 PR #91 的“learn-codebase 指南 + skills 镜像 + claude plugin”移植到本项目：笔记放在一个稳定位置并原地更新，边读边更新 skills，skills 进镜像仓库，镜像 README 说明集成方式，集成方用 `claude plugin` 安装。
- **Differences found in this repository (the request assumed otherwise):**
  1. No mirror repository existed and there was no sync script. At the owner's order (2026-12-16) `ChenYilong/CYLCURLNetworking-Swift` was created (public, MIT, default branch `master`, topics `mirrored-repository`, `spm`) and the secret `SWIFT_MIRROR_TOKEN` was copied into this repository from the sibling project by a temporary workflow that sealed it with this repository's public key (no plaintext left GitHub; the temporary branch and run were deleted). `scripts/sync-spm-mirror.sh` and `scripts/spm-mirror-README.md` were written for it.
  2. The skill lives in `skills/` (one skill, `cylcurlnetworking`), not `.agents/skills/`. `SKILLS_DIR` stays `skills/`: README, `docs/` and the install command point there.
  3. A guide already existed with a dated folder per run and no snapshot committed; it is updated, not replaced.
- **Integrator / maintainer split:** the only skill, `cylcurlnetworking`, is about using the library, so it is an integrator skill and is listed in `plugin.json`. This repository has no maintainer skills yet.
- **Rubric:** 100 = guide updated (sections 0-11), `.claude-plugin/` valid (`claude plugin validate .` lists exactly `cylcurlnetworking`), `skills/README.md` has the plugin install section, docs index and checks pass, PR open with the owner items listed, unverified items below recorded. 60 = guide and plugin manifests written.
- **UNVERIFIED (TODO):** (a) `claude plugin marketplace add ChenYilong/CYLCURLNetworking` and the install, on another machine, after this PR is merged, and with `#<tag>` pinned to a tag whose commit has `.claude-plugin/` (0.3.0 does not); (b) a real learn-codebase run with the new request format; (c) the first real sync (the mirror is empty), whether `SWIFT_MIRROR_TOKEN` can push to the new repository (it may be scoped to the sibling's mirror only), and the release workflow calling the script, all owner-approved.
- **Status / 状态:** TODO.
- **Open (2026-12-24):** (a) install the plugin from GitHub on another machine, pinned to a tag that has `.claude-plugin/`; nobody has tried it. (b) a real learn-codebase run; (c) the first mirror sync (owner's go).

## TODO (2026-12-16): merge PR #14, track what is left on one branch

- **Context:** the only open PR was #14 (CI green, mergeable, no review, no comment thread); it is merged. Everything unfinished moves to the single tracking branch `chore/owner-tasks-2` (this PR); no other tracking branch is created.
- **Prompt (verbatim) / 原文:** "Merge all open PRs into the master/main branch.after ci is green. fix merge conflict . For each open PR you merge, perform the following steps: Read the descriptions and comment sections of all PRs ready for merging; pay attention to comments that have been reviewed but not marked as resolved; identify any missing points; and move all pending tasks to the comment section of a new branch you create. In the PR description, ensure that this operation creates only a single branch to track the remaining tasks. Once all merges are complete, begin reading the description section of the newly created PR and start working on the to-do items."
- **中文:** CI 通过后合并所有打开的 PR；把待办移到唯一的新跟踪分支，合并完后按其描述做待办。
- **Rubric:** 100 = every item is done with evidence. 60 = each open item has a named owner action and nothing an agent may do alone is left.
- **Status / 状态:** TODO. Items: E (WeChat DevTools login), G (approve the `release` environment of publish run 49693608748, then Publish on central.sonatype.com), H (ohpm key), I (real devices), J (first real sync to `CYLCURLNetworking-Swift`, only on the owner's go; `SWIFT_MIRROR_TOKEN` may lack access to it), K (install the plugin from GitHub on another machine, pin a tag that has `.claude-plugin/`), L (call `sync-spm-mirror.sh` from the release workflow), M (a real learn-codebase run with the new request format).
- **Open (2026-12-24):** E, G, H, I (owner), J (first real mirror sync), K (plugin install on another machine), L (call `sync-spm-mirror.sh` from the release workflow), M (a real learn-codebase run).

## DONE (2026-12-16): release version must be >= the CYLTabBarController master version

- **Context:** branch `feat/release-version-floor`. Read `docs/instructions/ci-cd.md` in full first (tag `ci-cd`).
- **Prompt (verbatim) / 原文:** "Modify this project's release script and the CI/CD workflow to restrict the version number range. Prior to releasing a version, you must navigate to the `master` branch of `CYLTabBarController` to check the following code and read the `https://github.com/ChenYilong/CYLTabBarController/blob/master/CYLTabBarController.podspec#L3` version number. I require that this project's version number must be greater than or equal to that version number. [...] This requirement applies to all platforms, including but not limited to iOS, Android, HarmonyOS, WeChat Mini Programmes, Flutter and React Native." (the first paragraph asked for the rule in English instruction files and to run the change once)
- **中文:** 修改发布脚本和 CI/CD 工作流，限制版本号范围：发布前读取 CYLTabBarController master 的 podspec 版本，本项目版本必须大于等于它，适用于所有平台。
- **Rubric:** 100 = `scripts/release/check-version-floor.py` reads the podspec on master and fails below it or when unreadable; `run.sh prepare` and `publish` and the first job of `publish-registries.yml` call it; the rule is in `docs/instructions/ci-cd.md`, `AGENTS.md`, `scripts.md`, `Release.md`; tested. 60 = script and gates written.
- **Status / 状态:** 100. Live read gives 1.101.2: 0.3.0 and 1.101.1 fail, 1.101.2, 1.101.3 and 2.0.0 pass; a bad argument and an unreachable page fail; a local podspec at 1.2.3 gives the same result at the edge; shellcheck is clean; `run.sh publish 0.3.0` stops at the gate. The workflow was not run (no workflow builds or tests; it needs the owner's approval to publish).
- **Consequence for the owner:** the existing release 0.3.0 is below 1.101.2, so the gate refuses it from now on (publish run 49693608748 was dispatched before the change and is not affected). The next release must be 1.101.2 or higher; `bump.py` writes one version into every platform's manifest.

## TODO (2026-12-16): run learn-codebase on the current branch, update skills and READMEs, give integrators detailed steps

- **Context:** branch `chore/owner-tasks` (fast-forwarded to `master` at 5d34ac7 before reading). Guide: `docs/instructions/learn-codebase/README.md`. The "image repository" in the prompt is read as the source mirror `CYLCURLNetworking-Swift`.
- **Prompt (verbatim) / 原文:** "Keep on master / main branch.  Keep on current branch. Follow the instructions in the project documentation (docs/learn-codebase/README.md) to run the `learn-codebase` command on current branch. read code of current branch.. In accordance with this documentation, generate the learning outputs in the specified directory. Once generation is complete, update the files relating to 'skills' in the image repository, update the repository's README, and provide detailed steps for integrators on how to use the 'skills' to integrate this project; the more detailed, the better."
- **中文:** 在当前分支按文档运行 learn-codebase，输出到指定目录；完成后更新镜像仓库里与 skills 相关的文件和 README，并给集成方写出尽量详细的使用 skills 集成本项目的步骤。
- **Done:** preflight was MISSING; the watch root was appended (backup made) and the claude-mem worker restarted (see below). Six readers wrote `docs/instructions/learn-codebase/notes/` (report.md, CHANGES.md, five notes); skills updated while reading (list in CHANGES.md); `skills/README.md` rewritten as the step-by-step guide; `scripts/spm-mirror-README.md` (the mirror front page) carries the same steps; `README.md` points to both.
- **Not done / owner:** (1) The notes are NOT committed: the guide requires the owner's approval first (privacy scan found nothing private). (2) The mirror is NOT synced: the sync needs this pull request merged and the owner's go, and `SWIFT_MIRROR_TOKEN` may not cover the new repository. (3) Real verification of installing the plugin from GitHub is still open.
- **Side effects of the preflight (tell the owner):** a watch-root entry for this repository was added to the claude-mem settings file (a backup `settings.json.bak-watchroots-*` sits next to it) and the shared claude-mem worker was restarted; right after, its hooks timed out for a few minutes and some tool calls had to be repeated.
- **Rubric:** 100 = notes committed with approval, skills and READMEs merged, mirror synced and its front page checked. 60 = notes written, skills and READMEs updated in a pull request.
- **Status / 状态:** TODO (60).
- **Open (2026-12-24):** the mirror is not synced (owner's go) and the plugin install from GitHub on another machine is not tried.

## DONE (2026-12-17): merge PRs #16 and #15, track what is left on one branch, do it

- **Context:** the open PRs were #16 (release version floor) and #15 (tracking); both had CI green, neither had a review or a comment. #16 and #15 conflicted in `docs/task-log.md` (both only appended entries): resolved by keeping both, then merged. Everything unfinished moves to the single tracking branch `chore/owner-tasks-3` (this draft PR); no other tracking branch is created. A pasted block about "PR #84" and `release.sh bump 1.5.3` / `release.sh mirror` matches nothing in this repository (no such PR or script) and was not acted on.
- **Prompt (verbatim) / 原文:** "Merge all open PRs into the master/main branch.after ci is green. fix merge conflict . For each open PR you merge, perform the following steps: Read the descriptions and comment sections of all PRs ready for merging; pay attention to comments that have been reviewed but not marked as resolved; identify any missing points; and move all pending tasks to the comment section of a new branch you create. In the PR description, ensure that this operation creates only a single branch to track the remaining tasks. Once all merges are complete, begin reading the description section of the newly created PR and start working on the to-do items, and mark as draft , not ready to review."
- **中文:** CI 通过后合并所有打开的 PR、解决冲突；把待办移到唯一的新跟踪分支的 PR（草稿，未准备好评审），合并完后按描述做待办。
- **Rubric:** 100 = every item done with evidence. 60 = every item that an agent may do alone is done and each other item names the owner action.
- **Status / 状态:** TODO (see the PR description for the items).
- **Status (2026-12-24):** DONE, #16 merged as 098532b, #15 as 8a732ed; what is left is tracked in [#32](https://github.com/ChenYilong/CYLCURLNetworking/pull/32). Old status lines above stay as written; scores are the owner's.

## DONE (2026-12-17): two engines behind package traits (libcurl default, Cronet)

- **Prompt (verbatim) / 原文:** "阅读文档，开始新的双端方案整合，新建pr。"
- **[EN]** Package the Cronet code as one sub-library and add a libcurl one, switchable by SwiftPM traits, libcurl by default; SwiftPM only.
- **Rubric:** 100 = both engines build and send a request, the upper API can use either, CYLWebViewController uses them, docs done. 60 = both trait variants build, licenses kept, pull request open.
- **Status:** TODO (60). Open items: `docs/Network-Engines.md`, "Not done"; then the web side in CYLWebViewController.
- **Status (2026-12-24):** DONE, #19 merged as 2332df3; the open items of `docs/Network-Engines.md` are in #32. Old status lines above stay as written; scores are the owner's.

## DONE (2026-12-17): Android engines behind an OkHttp-style API (OkHttp default, libcurl, Cronet)

- **Context:** branch `claude/wonderful-dijkstra-768ysw`, started from PR #19 (`feat/libcurl-engine`); its pull request targets that branch.
- **Prompt (verbatim) / 原文:** "从pr #19 新开分支，并将 target 设置为pr #19所在分支。 新增android端实现。要求模仿iOS端的网络engine思路，wrapper层 模仿okhttp，子网络engine可选为okhttp（默认） ，可以切换：curl 以及cronet 。"
- **Prompt (English):** Start a new branch from PR #19 with PR #19's branch as its target. Add the Android implementation, following the iOS network-engine idea: an OkHttp-like wrapper layer whose engine is OkHttp by default and can be switched to curl or Cronet.
- **Rubric:** 100 = the three engines build, each sends requests on a device or emulator (GET, POST, redirects, HTTPS, cancel), libcurl is built from source by a script with no local paths, documents and release scripts updated, pull request open against `feat/libcurl-engine`. 60 = the API and the three engines build, OkHttp and libcurl verified by tests, documents done, pull request open.
- **Done:** modules `:cylnetworking` (API + OkHttp engine), `:cylnetworking-curl` (JNI + `Binaries/android/libcurl`), `:cylnetworking-cronet`; `scripts/build-libcurl-android.sh` (curl 8.17.0, OpenSSL 3.5.9, nghttp2; local-path check passes); `scripts/verify-android/curl-host.sh`; release scripts list the three new artifacts; [Network-Engines-Android.md](Network-Engines-Android.md). Linux, JDK 21, NDK r27c: `testDebugUnitTest assembleRelease` for all five modules passes; OkHttp engine 10/10, libcurl engine 11/11 (JNI on the host's libcurl 8.5.0), Cronet engine compiles only.
- **Missing for 100:** (1) no device or emulator run (no KVM on this machine): the Android `libcylcurl.so`, the `AndroidCAStore` CA loading and the Cronet engine have not sent a request; (2) `scripts/verify-android/run.sh` has no instrumented tests for the new engines; (3) HTTPDNS for libcurl.
- **Status:** TODO (60).
- **Status (2026-12-24):** DONE, #21 merged as 609100f; open items in #32. Old status lines above stay as written; scores are the owner's.

## DONE (2026-12-17): fix the SonarCloud findings of pull request 19

- **Prompt (verbatim) / 原文:** "Fix the SonarCloud static-analysis issues of pull request 19 in ChenYilong/CYLCURLNetworking (branch feat/libcurl-engine)."
- **中文:** 修复 PR #19 的 SonarCloud 静态分析问题，保持行为不变；不加 NOSONAR，不改 SonarCloud 与仓库设置。
- **Rubric:** 100 = every finding fixed or justified, both trait variants and the libcurl JNI tests pass, pushed, SonarCloud reanalysed. 60 = the mechanical findings fixed and tests pass.
- **Renames (`CYLCurl`, unreleased):** `CYLCurlConfiguration.default()` → `defaultConfiguration()` (Objective-C name unchanged); public `CYLCURL_SDK_VERSION` → `kCYLCurlSDKVersion`; internal constants and `cyl_` methods to lowerCamelCase.
- **Status / 状态:** pull request 19 was merged while this work ran, so the change is in a new pull request from `fix/sonar-pr19`; its SonarCloud analysis lists what is left.
- **Score:** 85 (rescored 2026-12-18 after the review on #23; merged as fae86b7). The redirect CA, the `ca_pem` leak and the double copy were fixed in 9db01f0, and `verify-android/run.sh` passed on an emulator. Still open for 100 (tracked in PR #24):
  - The `NOSONAR` on `cyl_curl_jni.c` (`c:S4423`) contradicts the requirement "不加 NOSONAR"; the owner decides.
  - The open SonarCloud issues are not mapped one by one, because sonarcloud.io cannot be reached from the agent machine.

  Left, with reasons: `c:S995` on the JNI `jclass` parameter (6: the type is fixed by jni.h; 1 reported on the new pull request, 5 on unchanged lines); `swift:S1075` in `TestFixtures.swift` (9: test values in one file, live hosts overridable) and on the `"/"` log fallback in `CYLCurlProtocol` (1); `swift:S1133` (1: a reminder on a public Objective-C selector kept for EMASCurl parity).
- **Tests:** iOS libcurl 21/21 and Cronet 4/4 (some libcurl runs failed with `-1001` connect timeouts to public hosts first; #22 raises the test timeout); Android libcurl engine 11/11 on the host's libcurl; no device or emulator run.
- **Merge order with #22:** it adds `CYLCurlConfiguration.default()` calls and edits the same two test files; the second to merge uses `defaultConfiguration()`.
- **Status (2026-12-24):** DONE, #23 merged as fae86b7. Old status lines above stay as written; scores are the owner's.

## DONE (2026-12-21): shared CI gap, pull request checks

- **Prompt (verbatim) / 原文:** "Investigate and fix the shared CI gap in CYLCURLNetworking (ChenYilong/CYLCURLNetworking), shared between the iOS and Android sides. […] Then implement the fix on a new branch, run what you can locally, open a PR, and own that PR until it is ready to merge."
- **中文:** 调查并修复 iOS、Android 与共享代码的 CI 缺口，新建分支和 PR，并负责到可合并。
- **Gap:** the only check on a pull request was SonarCloud (static analysis).
- **Fix:** `.github/workflows/ci.yml` (scripts job including HarmonyOS `host-check.sh`; Android job); documents updated. Still local only: iOS, Cronet, emulator, DevEco.
- **Rubric:** 100 = every platform's code is built or tested on each pull request. 60 = the Linux-runnable checks run and pass on each pull request.
- **Status / 状态:** 60; the rest needs a macOS runner or an emulator job (tracked in the follow-up pull request).
- **Status (2026-12-24):** DONE, #26 merged as d614282; the macOS and emulator jobs were added to `ci.yml` later (#29, #30). Old status lines above stay as written; scores are the owner's.

## DONE (2026-12-21): merge the open pull requests and work through what is left

- **Prompt (verbatim) / 原文:** "Owner instruction (merging is authorized). […] Before merging, read the description, comments, reviews and review threads of every PR you merge […] After merging, create exactly ONE new branch and ONE PR to track everything left […] Then work through the to-do items on that branch. Keep the PR a DRAFT and do not merge it."
- **中文:** 合并可合并的 PR；把所有遗留项汇总到唯一的跟踪分支和草稿 PR，并逐项完成。
- **Rubric:** 100 = every item is done with evidence. 60 = every item an agent can do on this Mac is done or has a stated blocker.
- **Done (2026-12-21, macOS):** #26 merged; #29 tracks the rest. HarmonyOS: ArkTS compile of both HARs and libcurl build, after fixing 2 compile errors and a local-path leak; `host-check.sh` runs on macOS (addon 12/12). Android: `verify-android/run.sh` passed on an API 35 arm64 emulator with NDK 27.2.12479018. iOS: `CYLCurlTests` 21/21 on an iOS 27.2 simulator. 29 shell Sonar findings fixed. Versions: macOS 27.3 (arm64), Xcode 27.2, DevEco Studio 6.0.1, JDK 17.0.21 (x86_64), Gradle 8.14.3.
- **Status / 状态:** TODO (50). Not attempted: X11, B4, the 24 C++ Sonar findings. Blocked: B9 (on iOS 26.1 every `verify-ios` TLS case fails with `ERR_CERT_AUTHORITY_INVALID`), HarmonyOS device tests (the emulator did not start from the command line). Also open: larger and owner items (#29).
- **Correction / 更正 (same day):** this status is superseded by the entry "work the list on pull request 29" below; the iOS 26.1 TLS claim did not reproduce. / 状态已被下方条目取代，iOS 26.1 的 TLS 结论未复现。
- **Status (2026-12-24):** DONE, merged in [#29](https://github.com/ChenYilong/CYLCURLNetworking/pull/29) as a28e5bf; what is left is tracked in [#32](https://github.com/ChenYilong/CYLCURLNetworking/pull/32). Old status lines above stay as written; scores are the owner's.

## DONE (2026-12-21): work the list on pull request 29

- **Prompt (verbatim) / 原文:** "Owner repeated the merge instruction. There are no non-draft PRs left to merge, so do not merge #28 or #29 and do not open another branch or PR. Keep working the to-do list on #29: start with the 24 C++ Sonar findings, then X11, B4, HC5, B8-iOS, and anything else that does not need the owner. First re-check #28, #29 and review comments for new points and add them to the list. Keep #29 a draft, keep CI and Sonar green, tick items as done, and report what still needs the owner."
- **中文:** 继续完成 #29 的待办：24 个 C++ Sonar 问题、X11、B4、HC5、B8-iOS 及其他不需要所有者的事项。
- **Rubric:** 100 = every item an agent can do is done with evidence. 60 = C++ findings, X11, HC5 and B8-iOS done or blocked with a stated reason.
- **New review points (2026-12-21):** none on #28 or #29.
- **Done:** 18 of the 24 C++ Sonar findings, one swapped for another (`S6494` snprintf became `S6185`, which needs C++20), 5 are callback signatures fixed by libcurl and Node-API; HC5; X11 (`verify-ios/unit.sh`, local server by default, `CYL_TEST_LIVE=1` for the internet; plain `swift test` now needs the server or that variable); B8-iOS (both bugs reproduced, then fixed); B4 custom CA, public key pinning, proxy and Thread Sanitizer (0 warnings). HarmonyOS: `host-check.sh` 12/12 and DevEco compile of `cyl_curl.har`.
- **B9 correction / 更正:** the earlier "every TLS case fails on iOS 26.1" did not reproduce on a fresh 26.1 simulator. Only `testProxyWithWKWebView` fails there (the server receives the SNI, no request; 60 s timeout); `verify-ios/run.sh` passes fully on 27.2. Cause not established. / 全新 26.1 模拟器上只有 WKWebView 代理用例失败，27.2 全部通过，原因未确定。
- **Not done:** HTTP/3 (needs B3, an HTTP/3 libcurl), HarmonyOS device tests (the emulator reports "No enough space to start": the volume with its images has 11 GiB free).
- **Status / 状态:** 75. Every planned item is done or has a stated reason; the two above are open.
- **Status (2026-12-24):** DONE, merged in [#29](https://github.com/ChenYilong/CYLCURLNetworking/pull/29) as a28e5bf; what is left is tracked in [#32](https://github.com/ChenYilong/CYLCURLNetworking/pull/32). Old status lines above stay as written; scores are the owner's.

## DONE (2026-12-22): continue the list on pull request 29

- **Prompt (verbatim) / 原文:** "Owner said: continue. Same branch and PR #29, keep it draft, merge nothing, no new PR. Work the remaining items that need no owner or product decision: new Sonar smells that can be fixed without breaking public API, CI coverage in ci.yml (iOS/Cronet/emulator/DevEco where a runner can really do it), B9, C3, B1b, ohpm packaging, then B3 HTTP/3 (and the HTTP/3 part of B4) if the disk allows. /Volumes/MacData has about 9 GiB free: check before large builds and do not delete files you did not create. B2 changes default behavior: propose it, do not implement. Keep CI and Sonar green, tick items, report what is left and what needs the owner."
- **中文:** 继续完成 #29 上不需要所有者或产品决定的事项：Sonar、CI、B9、C3、B1b、ohpm、B3（HTTP/3）；B2 只写方案。
- **Versions:** macOS 27.4 (arm64), Xcode 27.2, DevEco Studio 6.0.1.
- **Rubric:** 100 = every item below is done with evidence or has a stated reason. 60 = Sonar, B9 and CI done.
- **Done so far:** Sonar: `sonar.test.inclusions` declares the test sources, which cleared 15 `swift:S1075`; `cpp:S6185` stays because the OpenHarmony toolchain ships libc++ 15 (no usable `std::format`). B9: on 27.2 `testProxyWithWKWebView` and a new no-proxy control both pass; on 26.1 both hang, even for local HTML, so the 26.1 simulator's WebKit is the cause, not `CYLLocalProxy`.
- **Done / 完成:** T1 closed (curl host test 18/18, none skipped). CI: `android-emulator` (API 34 x86_64 and API 30 x86), `ios` (unit + Cronet verify + demo). C3 (shared `CURLSH` connection reuse, with tests; superseded 2026-12-23: a pool of idle easy handles, one thread owns a handle). B1b (x86 libcurl ABI). B3 on Android: opt-in HTTP/3 (`CYLCurlEngine(http3 = true)`), libcurl rebuilt with nghttp3/ngtcp2 for all four ABIs (binaries about 25% larger); the live h3 test ran and passed on the API 34 x86_64 emulator (0 skipped) and is skipped on the x86 leg by design. ohpm: `cyl_curl.har` depends on the base package by version and is attached to the release; a fresh project installs both HARs.
- **Not done / 未完成:** B2 (proposal posted, owner decides). B3 on HarmonyOS and iOS (iOS Secure Transport has no QUIC; needs a second OpenSSL binary behind a trait). HarmonyOS libcurl binary not committed (superseded 2026-12-23: committed by the Windows bot), so no curl HAR is released and ohpm publish is the owner's. HC3b: emulator cannot start, the MacData disk is full (superseded 2026-12-28: it passed, see the last entry). B9: proxied WKWebView fails on iOS 26.x simulators, passes on 27.2. The direct control was inconsistent on the same 26.5 runner (passed once, then timed out loading local HTML, possibly a cold WebContent start over 30 s); both WKWebView cases are skipped below iOS 27, so CI runs no WKWebView test. Next experiment: a longer wait; then a real device. May be a library bug on a shipping OS. `cpp:S6185` stays. Builds ran under `/private/tmp` instead of `/tmp/xpr` because MacData is full.
- **Score / 评分:** 85 (every item has evidence or a stated reason; the owner-only and device-only items keep it below 100).
- **Status / 状态:** not DONE (85). Pushed. The `ios` job was cancelled before it started on 8552032 (GitHub never assigned a macOS runner, "not acquired by Runner", capacity); the rerun that passed is on 229f814, so there was no green final head at that point.
- **Status (2026-12-24):** DONE, merged in [#29](https://github.com/ChenYilong/CYLCURLNetworking/pull/29) as a28e5bf; what is left is tracked in [#32](https://github.com/ChenYilong/CYLCURLNetworking/pull/32). Old status lines above stay as written; scores are the owner's.


## DONE (2026-12-22): B2 option A, an opt-in libcurl engine for `CYLCURLNetworking`

- **Prompt (verbatim) / 原文:** "Owner chose option A for B2 from your PR #29 comment: keep Cronet as the default and make libcurl opt-in. Implement it on #29 with tests and docs, tick B2 and record the decision in the PR. Keep #29 a draft and merge nothing; do not open another PR. Check the queued ios job, keep CI and Sonar green, and report."
- **中文:** 所有者选择 B2 方案 A：默认仍为 Cronet，libcurl 需主动选择。在 #29 上实现并加测试与文档，勾选 B2，在 PR 里记录决定；#29 保持草稿，不合并，不开新 PR；检查排队的 ios 任务，保持 CI 与 Sonar 通过。
- **Versions:** macOS 27.4 (arm64), Xcode 27.2, iOS 27.2 simulator.
- **Rubric:** 100 = `SessionConfiguration.engine` (default `.cronet`, `.libcurl` opt-in) works for request, body, redirect, cookies, gzip, failure; tests run in `unit.sh` and CI; Cronet path unchanged (`run.sh` passes); docs and changelog (bilingual); B2 ticked and the decision recorded on #29; CI and Sonar green. 60 = code and tests pass locally.
- **Done / 完成:** `SessionConfiguration.engine` (commit 59b5e31); 10 `CYLSessionEngineTests` pass in `unit.sh` on the iOS 27.2 simulator, `run.sh` (Cronet path) passes; CI (ios, android, both emulator legs, scripts) and the Sonar gate pass on that commit; B2 ticked and the decision recorded on #29.
- **Not done / 未完成:** libcurl on iOS has no HTTP/3 and no per-request `resolve` / `connectTo`; option C (libcurl as default) waits for real-device runs (owner).
- **Score / 评分:** 100 for this entry.
- **Status / 状态:** DONE.
- **Status (2026-12-24):** DONE, merged in [#29](https://github.com/ChenYilong/CYLCURLNetworking/pull/29) as a28e5bf. Old status lines above stay as written; scores are the owner's.


## DONE (2026-12-23): fix the review findings of pull request 29

- **Prompt (summary) / 摘要:** Four reviewers and a refuter found 5 major and many minor problems at 5c2d1ef; fix them on the same branch (iOS, docs, CI files), with a failing test first for each behaviour bug, one push, no merge, no scoring.
- **Done / 完成:** CYLCurl: no second Cookie header when the request has its own; libcurl's cookie engine always on with built-in redirection and seeded with every stored cookie; DELETE/PATCH after 303 become GET; credentials and POST handled on a hop with redirection off; a 3xx without Location is delivered with built-in redirection too; `.libcurl` session follows later `CYLCurlProtocol` setters, takes the task and runs the accept check under one lock; `CYLCurlEngine.data` makes the task under the lock; mapping name hashes the sorted list, IP literals are not mapped, a client with mapping, CA or pinning bypasses the shared cache; bodies of PATCH, DELETE and other custom methods carry a Content-Length. Earlier on 2026-12-23 (5c2d1ef): cookies stay with their host across redirects, `.libcurl` refuses requests CYLCurl does not take, host mappings through `CURLOPT_CONNECT_TO` with a generated name for several addresses, Android pool of idle handles. ios result: see the PR comment for the commit and the log lines.
- **Not done / 未完成:** the curl 8.17.0 upgrade for iOS (pull request 30; Android and HarmonyOS are on 8.24.0); merging #28 after this one (conflicts expected in CHANGELOG.md, ci.yml, docs/Test-Handoff.md); HarmonyOS and Android files belong to the Windows bot.
- **Status / 状态:** not DONE; not scored.
- **Status (2026-12-24):** DONE, merged in [#29](https://github.com/ChenYilong/CYLCURLNetworking/pull/29) as a28e5bf. Old status lines above stay as written; scores are the owner's.


## DONE (2026-12-24): redirect hand-over and the reviewers' iOS findings (pull request 29)

- **Prompt (summary) / 摘要:** Three reviewers and a refuter read 5c2d1ef..dc7b18b (36 findings, none refuted). A: the redirect hand-over (items 1, 2, 3, 11, M5); B: M1, 5/12, 20/21/13/22, 9, 4/16, 6/15, 8, 10, 14, M3, each with a test that fails first; C: 7, 17, 18, 19, 23, M2, M4 fixed if small, else under "Known limits" in `docs/Network-Engines.md` (24). Same branch, one push.
- **Rubric:** 100 = a refused redirect with redirection off ends with the 3xx and its body (ce919d5 hung: confirmed); with redirection on the app sees only the final response; each B item has a failing test first and passes after; loops of 200 pass; `unit.sh` and `run.sh` pass on the pushed commit.
- **Done / 完成:** see the evidence comment of the pull request and `CHANGELOG.md`.
- **Status / 状态:** not scored (the owner scores).
- **Status (2026-12-24):** DONE, merged in [#29](https://github.com/ChenYilong/CYLCURLNetworking/pull/29) as a28e5bf. Old status lines above stay as written; scores are the owner's.


## DONE (2026-12-24): second review round of the redirect code, 0270832 (pull request 29)

- **Prompt (summary) / 摘要:** Three reviewers and a refuter read a2e26bc..0270832: 19 points stand, 1 refuted, 1 added. A: security first (scheme of a followed Location, CONNECT answers of a proxy, `data(for:)` keeps its first session); B: redirection off decides without a race; C: a stream body is sent again or the request fails; D: small items (metrics, logging under the barrier, tests, four untrue statements, response URL, limits); E: SonarCloud. Keep the changes small.
- **Rubric:** 100 = each security item has a test that fails first and passes after; 12 redirected requests 0.3 s apart with a 0.4 s resolver all arrive (20 rounds); stream bodies are sent again or fail with `NSURLErrorRequestBodyStreamExhausted`; `unit.sh` and `run.sh` pass on the pushed commit.
- **Done / 完成:** see the evidence comment of the pull request and `CHANGELOG.md`.
- **Status / 状态:** not scored (the owner scores).
- **Status (2026-12-24):** DONE, merged in [#29](https://github.com/ChenYilong/CYLCURLNetworking/pull/29) as a28e5bf. Old status lines above stay as written; scores are the owner's.


## DONE (2026-12-24): third review round of the iOS part, ea0d987 (pull request 29)

- **Prompt (summary) / 摘要:** Reviewers read the whole iOS part at ea0d987: 5 serious points (10 upload idle time, 11 Cronet idle timer, 1 cached 206, 3 cachePolicy, M1 Vary: Cookie), small fixes, tests and texts. Details in the review notes by number; check each point in the code before changing it.
- **Rubric:** 100 = each serious point has a test that fails first and passes after (own commit first); small fixes one place each; docs and Known limits true in both languages; full unit.sh and run.sh on the last commit.
- **Done / 完成:** see the evidence comment of the pull request and `CHANGELOG.md`.
- **Status / 状态:** not scored (the owner scores).
- **Status (2026-12-24):** DONE, merged in [#29](https://github.com/ChenYilong/CYLCURLNetworking/pull/29) as a28e5bf. Old status lines above stay as written; scores are the owner's.


## DONE (2026-12-24): review of 8303dd4..79f5b7c, iOS (pull request 29)

- **Prompt (summary) / 摘要:** 17 points and one major: the refusing URL protocol stood behind the system's HTTP protocol (9), the idle time of a `.libcurl` Session needs a timer in the transport (10, 11, 12), `CYLNetworkEngine.data(for:)` uploads died after 60 s (M1), small fixes (6, 7, 13, 14) and texts (1 to 5, 15 to 17), `__pycache__` out of git.
- **Rubric:** 100 = each fix has a test that failed first and passed after; texts true in both languages; full unit.sh and run.sh on the last commit.
- **Done / 完成:** see the evidence comment of the pull request and `CHANGELOG.md`.
- **Status / 状态:** not scored (the owner scores).
- **Status (2026-12-24):** DONE, merged in [#29](https://github.com/ChenYilong/CYLCURLNetworking/pull/29) as a28e5bf. Old status lines above stay as written; scores are the owner's.


## DONE (2026-12-24): merge 2144aa2 (pull request 29) into pull request 30

- **Prompt (summary) / 摘要:** Merge the final iOS part of pull request 29 into pull request 30 and check what depends on curl (idle timer, low speed time, known limits) against 8.24.0.
- **Rubric:** 100 = merge commit with no lost behaviour of either side; full `unit.sh`, `run.sh` and `unit.sh` with Thread Sanitizer pass on the pushed commit; result on the pull request.
- **Done / 完成:** see the evidence comment of the pull request.
- **Status / 状态:** not scored (the owner scores).
- **Status (2026-12-24):** DONE, merged in [#30](https://github.com/ChenYilong/CYLCURLNetworking/pull/30) as 1dd48b1. Old status lines above stay as written; scores are the owner's.


## DONE (2026-12-24): close the review gaps of pull request 30 (ec52455)

- **Prompt (summary) / 摘要:** Fix four regressions against curl 8.17.0 (Host header after a redirect, total time of an early cancel, URL of a refused transfer, note upper-cased percent escapes); add HTTP/2, proxy pin, pooled pin and NAT64 tests; link the package for device and x86_64 in CI; licence file and texts.
- **Rubric:** 100 = each fix has a test that failed first and passes after; full `unit.sh`, Thread Sanitizer `unit.sh` and `run.sh` pass on the pushed commit; both builds link; one evidence comment on the pull request.
- **Done / 完成:** see the evidence comment of the pull request.
- **Status / 状态:** not scored (the owner scores).
- **Status (2026-12-24):** DONE, merged in [#30](https://github.com/ChenYilong/CYLCURLNetworking/pull/30) as 1dd48b1. Old status lines above stay as written; scores are the owner's.


## DONE (2026-12-24): last review round of pull request 30 (ec52455..3945d13)

- **Prompt (summary) / 摘要:** 15 minor points: credentials of a refused URL, total time when the manager ends a transfer, two known limits, test server and test gaps, texts.
- **Rubric:** 100 = points 1, 2, 5 and 8 fail on the old state and pass after; `unit.sh`, Thread Sanitizer `unit.sh` and `run.sh` pass on the pushed commit; texts true in both languages.
- **Done / 完成:** see the comment of the pull request.
- **Status / 状态:** not scored (the owner scores).
- **Status (2026-12-24):** DONE, merged in [#30](https://github.com/ChenYilong/CYLCURLNetworking/pull/30) as 1dd48b1. Old status lines above stay as written; scores are the owner's.


## DONE (2026-12-24): score gap of pull request 30 (502f366, target 90)

- **Prompt (summary) / 摘要:** Merge `cd38b51` of pull request 29; keep 32 idle connections; do not cache a redirected answer fetched with a password; build stop for the pin on every hop; cancel, Host scheme, wrong name and expired certificate tests; proof that the older tests fail without their fix; texts.
- **Rubric:** 100 = new tests for points 1, 2 and 5 fail without the fix and pass with it; `link.sh`, `unit.sh`, Thread Sanitizer `unit.sh` and `run.sh` pass on the pushed commit; one push, one comment.
- **Done / 完成:** see the comment of the pull request.
- **Status / 状态:** not scored (the owner scores).
- **Status (2026-12-24):** DONE, merged in [#30](https://github.com/ChenYilong/CYLCURLNetworking/pull/30) as 1dd48b1. Old status lines above stay as written; scores are the owner's.


## DONE (2026-12-24): score gap of pull request 30 (ec8075c, target 90)

- **Prompt (summary) / 摘要:** Keep a URL login over an absolute same-origin redirect; fix the idle connection limit; document and test the curl 8.24.0 changes (CONNECT error code, cut gzip, GOAWAY with error); h2 reset codes; cancel tests red without the loop; "commit unknown"; AddressSanitizer and NAT64; rebuild comparison; CI patch check; texts.
- **Rubric:** 100 = each new test fails without its fix; `link.sh`, `unit.sh`, Thread Sanitizer `unit.sh`, `run.sh` pass on the pushed commit; one push, one comment.
- **Done / 完成:** see the comment of the pull request.
- **Status / 状态:** not scored (the owner scores).
- **Status (2026-12-24):** DONE, merged in [#30](https://github.com/ChenYilong/CYLCURLNetworking/pull/30) as 1dd48b1. Old status lines above stay as written; scores are the owner's.


## DONE (2026-12-24): texts, release and CI points of pull request 32 (Orca task `task_c39f54e28a57`)

- **Context:** branch `mac/open-items-2026-12-24` from `ChenYilong/open-items-2026-12-24` (135db1d); Windows owns `android/`, `packages/harmonyos/`, `Binaries/`; another Mac worker owns `ios/Sources`, `scripts/verify-ios`, and `docs/Network-Engines.md` except one paragraph.
- **Prompt (summary) / 摘要:** P31-1 (android job tests and lints `:cyllocalproxy`, prints tests per module), then IOS-SKILLPIN, SECTRANSP-UPKEEP, NOTES-STALE, LOG-TODO, REL-NAMES, SONAR-LOCK, REL-DRY, CI-TSAN, CI-ARM64, HOS-MAC, SKILL-EXAMPLES; evidence in one comment on pull request 32.
- **Status / 状态:** pushed; not scored (the owner scores). Left open on purpose: SONAR-LOCK (waits for #28), CI-ARM64 and CI-TSAN (owner decisions), the publish half of REL-DRY, the Xcode-project trait and the Android example run of SKILL-EXAMPLES.


## DONE (2026-12-25): SKILL-EXAMPLES, iOS part: the engine trait in an Xcode app project (Orca task `task_9fceb2e0e6fd`)

- **Context:** branch `ChenYilong/open-items-after-1.101.2` (PR 33) at 49702f5; the Android example of SKILL-EXAMPLES belongs to Windows.
- **Prompt (summary) / 摘要:** in a scratch `.xcodeproj` with the released 1.101.2, find how the trait is written into `project.pbxproj`, build with the default traits and without libcurl, show the link result, and correct `references/ios.md`. / 在临时 `.xcodeproj` 中确认 trait 如何写入 `project.pbxproj`，分别构建默认与不含 libcurl 的应用，用链接结果证明，并更正 `references/ios.md`。
- **Rubric:** 100 = both builds succeed with libcurl symbols present and absent; `ios.md` states the run, its date and what was not tried.
- **Result / 结果:** `traits = (Cronet, );` links Cronet and no libcurl; no key links libcurl; `()` links neither. The Xcode window was not tried. / `traits = (Cronet, );` 只链接 Cronet；不写该键链接 libcurl；`()` 两者都不链接。未在 Xcode 窗口中尝试。
- **Status / 状态:** not scored (the owner scores).


## DONE (2026-12-25): IOS-PROXY-PORT, `CYLLocalProxy` keeps its port over a quick restart (Orca task `task_e0b846ee72da`)

- **Context:** branch `ChenYilong/open-items-after-1.101.2` (PR 33), after b7433f0 (the same defect on Android).
- **Prompt (summary) / 摘要:** start the new listener only after the old one reported `.cancelled` (1 s limit), also on restart after a failure and in the foreground; `stop()` wins over a waiting start; tests; CHANGELOG. / 旧监听报告 `.cancelled` 后才启动新监听（上限 1 秒），失效与回前台的重建同样处理；`stop()` 优先于等待中的启动；测试与 CHANGELOG。
- **Rubric:** 100 = the quick-restart test fails on b7433f0 and passes with the fix; a taken port falls back; a stopped waiting start reports once.
- **Status / 状态:** not scored (the owner scores). The 1 s limit has no test. / 1 秒上限没有测试。


## DONE (2026-12-25): Owner's decisions of 2026-12-25 (draft pull request 33, Orca task `task_565a215c208c`)

- libcurl on iOS stays without HTTP/3 and without a proxy from a PAC file; both are known limits (`Network-Engines.md`). / iOS 的 libcurl 不做 HTTP/3 和 PAC 代理，作为已知限制。
- Thread Sanitizer, the libcurl comparison and the four bridge app builds stay by hand before a release; `verify-bridges/pin.sh` runs in CI (`ci-cd.md`). / 三项检查仍在发布前手工做；`pin.sh` 进 CI。
- The Swift mirror follows a published release by itself; npm and Maven Central stay manual (`Release.md`). / 镜像随发布自动同步；npm 与 Maven Central 仍手动。
- The HarmonyOS libcurl HAR is not attached before it has run on a real arm64 phone; nothing goes to ohpm for now. / 鸿蒙 libcurl HAR 在 arm64 真机跑过前不发布；暂不发 ohpm。
- The three `NOSONAR` markers stay: `android/cylnetworking-curl/src/main/cpp/cyl_curl_jni.c` line 143 (c:S4423, TLS 1.2 is the minimum, known false positive) and line 385 (c:S995, JNI fixes the parameter types); `packages/harmonyos/cyl_curl/src/main/cpp/cyl_curl_napi.cpp` line 216 (c:S4423, the same). / 三处 `NOSONAR` 保留。
- Open SonarCloud findings stay open and are not marked as accepted. / 未解决的 SonarCloud 问题保持打开，不标记为接受。
- The ten names of the public Swift API stay; old branches stay; the wish "Windows / other" is dropped; the engine switch of `CYLWebViewController` is already done: its master uses the product `CYLNetworkEngine` (libcurl, the default trait) since [CYLWebViewController#67](https://github.com/ChenYilong/CYLWebViewController/pull/67), merged on 2026-12-21; no real devices for now. / 十个公开 Swift API 名称保留；旧分支保留；放弃 “Windows / other”；`CYLWebViewController` 的引擎开关已完成：其 master 自 2026-12-21 合并上述 #67 起使用 `CYLNetworkEngine`（libcurl，默认 trait）；暂不用真机。
- **Status / 状态:** not scored (the owner scores).


## DONE (2026-12-25): CI-IOS-CUT, upload 30 of the cut-upload test got no answer within 60 s (Orca task `task_fd1e042b2a3a`)

- **Context:** branch `ChenYilong/open-items-after-1.101.2` (PR 33); job `ios` of run 51739158066 on ca27b7d; `ios/` unchanged since a green run.
- **Cause / 原因:** not reproduced as a 60 s stall. The test server copied the whole body for every 16 KB record (`bytes +=`), about 500 MB per 4 MB upload: 24 ms here, 973 ms at background priority. With a server that reads slowly on purpose, 80 uploads of about 11 s each never made it wait 0.5 s for bytes, so no stall of the library's resend was seen. That this copying made upload 30 exceed 60 s on the runner is a likely explanation, not a proven one. / 未能复现 60 秒停滞。测试服务器每收 16 KB 就复制整个请求体；故意慢读时库没有停顿。该复制是超时的可能原因，但未被证明。
- **Change / 改动:** `verify-harmonyos/stall.py` reads the body into a `bytearray` and prints a line for a body that takes over 5 s. No timeout raised, no test changed. / 改用 `bytearray`，超过 5 秒时打印一行；未放宽超时，未改测试。
- **Checks / 检查:** `verify-ios/unit.sh`: 194 run, 193 passed, 1 skipped, 0 failed; the test took 0.8 s.
- **Status / 状态:** not scored (the owner scores).


## DONE (2026-12-27): agent instruction files layout, draft pull requests skip CI (Orca task `task_f1209bf4c48f`)

- **Context:** branch `ChenYilong/instructions-layout` from `master` (bbde9fd).
- **Prompt (summary) / 摘要:** move agent files over 200 lines, the skills files and the learn-codebase files into `docs/instructions/`, keep every used path working, and make `ci.yml` skip draft pull requests. / 超过 200 行的 agent 文件、skills 与 learn-codebase 文件移入 `docs/instructions/`，保持在用路径可用，`ci.yml` 跳过草稿 PR。
- **Rubric:** 100 = links resolve, version check and a mirror dry run pass, a draft PR runs no job and a ready PR runs them.
- **Proof / 证明:** pull request 36, merged as `2075ab3`. Draft: CI run 52038741527 skipped every job. Ready: run 52059067290 at `8ca83cf` passed all six jobs. `bump.py --check 1.101.2`, `claude plugin validate` on a mirror dry run into a local bare repository, and the relative link check passed (the two links of `scripts/spm-mirror-README.md` are relative to the mirror). / 草稿时跳过全部 job；标记 ready 后六个 job 全部通过；版本检查、镜像试运行与链接检查通过。
- **Status / 状态:** DONE, not scored (the owner scores). Left open: the claude-mem watch root on the owner's Mac, and the "execute only once" command that the prompt announces without giving it.

## DONE (2026-12-28): HC3b, HarmonyOS engine tests on an arm64-v8a emulator (Orca task `task_7477f7542efc`)

- **Context:** `master` 2075ab3 (PR 29 merged); the disk that blocked HC3b has space again. / 当时阻塞 HC3b 的磁盘已有空间。
- **Prompt (summary) / 摘要:** run `scripts/verify-harmonyos/run.sh` on an arm64 HarmonyOS emulator on a Mac, report pass or fail with the exact commit, and if it passes update this log and the header of `run.sh`. / 在 Mac 的 arm64 鸿蒙模拟器上运行 `run.sh`，报告结果与提交号；通过则更新日志与脚本头注释。
- **Rubric:** 100 = the run passes on the named commit and the status texts say so; 60 = the run's result is reported with its failing output.
- **Result / 结果:** passed (exit 0) on 2075ab3, `arm64-v8a`, API 21, DevEco Studio 6.0.1: RCP 28/28, libcurl 47/47. `hdc fport ls` was empty after cleanup; no `LEAK` in the server logs. / 通过：RCP 28/28，libcurl 47/47。
- **Not run / 未运行:** 3 of the 47 libcurl cases ran no assertion: the two-minute idle case (`CYL_TEST_SLOW=1`), the public host with the system CA file and HTTP/3 to a public host (`CYL_TEST_LIVE=1`). No real device; the curl HAR stays opt-in. / 47 项中有 3 项未执行断言（长时间空闲、系统 CA 公网主机、公网 HTTP/3）；未跑真机，curl HAR 仍为可选发布。
- **Emulator / 模拟器:** the two existing instances stopped at a dialog asking to clear their image data, left unanswered; the run used a new throwaway instance, deleted afterwards. / 已有的两个实例停在“清除镜像数据”对话框（未确认），改用新建的临时实例，测试后删除。

## TODO (2027-01-01): agent instruction references, skills and learn-codebase paths (owner item 187, Orca task `task_7a9f579c44eb`)

- **Context:** branch `docs/reorganize-agent-instructions` from `origin/master` 3d4774f. PR 36 (2026-12-27, `2075ab3`) had already moved the agent files, skills and learn-codebase files under `docs/instructions/`, so this run moves nothing new: it checks that layout, updates the remaining references to the old `docs/learn-codebase/` path, and keeps `docs/learn-codebase/README.md` as an English redirect stub. Peer sessions were listed; none names this repository. PR 53 (draft, conflicting only in `docs/task-log.md`) is left to the Mac side. / 分支基于 `origin/master`；PR 36 已完成移动，本次只核对归类并更新旧路径引用。
- **Prompt (relayed in English by the Windows bot; no Chinese original in this dispatch) / 原文:** categorise the project-instruction, skills and learn-codebase files; an agent file over 200 lines moves to `docs/instructions/` and the root keeps a short index; every path in `plugin.json` and `marketplace.json` exists; `docs/learn-codebase/README.md` stays in English; update references to the old path; read the git tag information and resolve open PR conflicts before any git operation; open a pull request whose title includes ci, learn-codebase, codegraph and conflict, and merge it after green checks. / 归类 agent 指令、skills 与 learn-codebase 文件；超过 200 行的 agent 文件移入 `docs/instructions/`，根目录保留索引；`plugin.json` 与 `marketplace.json` 的路径必须存在；`docs/learn-codebase/README.md` 保持英文；更新旧路径引用；git 操作前读 tag 信息并处理未合并 PR 的冲突；PR 标题含 ci、learn-codebase、codegraph、conflict，绿灯后合并。
- **Rubric:** 100 = the categorisation is in the pull request; every path in `plugin.json` and `marketplace.json` exists; the old path is referenced only by the stub and by verbatim prompts; the pull request is merged on green checks. 60 = the pull request is open and its checks are reported.
- **Status / 状态:** TODO (60). Pull request: [#56](https://github.com/ChenYilong/CYLCURLNetworking/pull/56) (draft until marked ready; its checks are reported there). / 拉取请求 #56，草稿，标记为可审查后看检查结果。

## DONE (2027-01-02): PR screenshot comments, why they are missing, and the iOS capture trigger (item 196, Orca task `task_910063756a36`)

- **Context / 背景:** branch `ci/screenshot-ios-trigger` from `origin/master` 85f30ab. PR 53 (draft, left to the Mac side) also changes `ci.yml`, `ci-cd.md` and `task-log.md`, so its merge may conflict in those files. / 分支基于 `origin/master` 85f30ab。PR 53（草稿，由 Mac 侧处理）也改 `ci.yml`、`ci-cd.md`、`task-log.md`，合并时可能在这些文件冲突。
- **Prompt (relayed in English by the Windows bot; no Chinese original) / 原文:** check why the PR screenshot comment is not posted, learn from CVCM (`ChenYilong/CollectionViewClassifyMenu` PR 121), post the screenshots that relate to open pull requests, and only those. / 检查 PR 未发布截图评论的原因，对照 CVCM，只为相关的打开 PR 发布截图。
- **Cause / 原因:** the publish path works: PR 48's run 52812463198 posted comment 8209441644, and its image URLs load. A pull request gets no comment when `screenshot-changes` (`ci.yml`, the grep of the changed paths) finds no example, demo or screenshot-script path. PR 49 changed `scripts/verify-ios/run.sh`, which that grep did not list, so its three screenshot jobs were skipped (run 52678548394). PR 50's later head was `needed=false` after its base moved from `master` to `ci/android-pr-screenshots`, so its comment stayed at run 52678002143. PR 56 (docs only) and PR 53 (draft, no matching path) get none. / 发布路径正常。PR 49 改了 `scripts/verify-ios/run.sh`，触发正则未包含它，三个截图 job 全部跳过。
- **Change / 改动:** add `scripts/verify-ios/run.sh` to the grep of the changed paths, and to the "When" bullet of `ci-cd.md`. Checked over the PR file lists: PR 49 becomes true, PR 53 to 56 stay false, PR 48 stays true. / 触发正则增加 `scripts/verify-ios/run.sh`；PR 49 变为 true，PR 53 至 56 仍为 false，PR 48 仍为 true。
- **Rubric / 评分标准:** 100 = this pull request is merged on green checks (SonarCloud included) and the cause, the CVCM differences and the owner's decisions are reported; 60 = the pull request is open with its checks reported, and the cause is reported.
- **Status / 状态:** DONE, merged as 9101e1f (pull request 57); not scored, the owner scores. No open non-draft pull request needs a screenshot now, so no screenshot comment was posted. / 已于 9101e1f 合并（拉取请求 57），由所有者评分。当前没有需要截图的非草稿打开 PR，因此未发布截图评论。

## TODO (2027-01-02): shrink the example screenshots to 603 px before publishing (item 196 follow-up, Orca task `task_69f7a7356713`)

- **Context / 背景:** branch `ci/shrink-example-screenshots` from `origin/master` 9101e1f (pull request 57 merged). The owner's decisions on item 196: keep the four capture paths; shrink to 603 px before publishing, as CVCM does; keep the pinned image links. / 分支基于 `origin/master` 9101e1f（拉取请求 57 已合并）。所有者对 196 的决定：保留四条采集路径；发布前缩小到 603 px（同 CVCM）；保留固定提交的图片链接。
- **Prompt (relayed in English by the Windows bot; no Chinese original) / 原文:** shrink the copies in the publish path of `scripts/ci-publish-screenshots.sh`, not in the capture jobs; check each image URL for HTTP 200 and `image/png`; open a pull request with ci, learn-codebase, codegraph and conflict in the title; merge only when every check is SUCCESS or SKIPPED; do not touch PR 53; report the pull request, the merge commit and the sample sizes. / 摘要：在 `scripts/ci-publish-screenshots.sh` 的发布路径缩小副本（不在采集 job 中）；URL 检查须为 HTTP 200 与 image/png；标题含四个关键词；仅当所有检查为 SUCCESS 或 SKIPPED 时合并；不触碰 PR 53；报告拉取请求、合并提交与样本大小。
- **Sample (one dry run, nothing pushed) / 样本（一次试运行，未推送）:** the iOS demo 1206×2622, 144105 bytes → 603×1311, 29279 bytes; the Android example 320×640, 14206 bytes → 320×640 (not enlarged), 5477 bytes. The artifacts are unchanged. / iOS 演示 1206×2622、144105 字节 → 603×1311、29279 字节；Android 示例 320×640、14206 字节 → 320×640（不放大）、5477 字节。artifact 未改动。
- **Rubric / 评分标准:** 100 = merged with every check SUCCESS or SKIPPED; the run's comment shows both sections, with images 603 px wide that load as `image/png`; the artifact stays 1206 px wide; the sample sizes are reported. 60 = the pull request is open with its checks reported and the sample sizes. / 100 = 合并且所有检查为 SUCCESS 或 SKIPPED；评论中两个平台的图片宽 603 px 且以 image/png 加载；artifact 仍为 1206 px；报告样本大小。60 = 拉取请求已开且报告检查结果与样本大小。
- **Status / 状态:** TODO, merged as 379a5e7 (pull request 59); the owner scores. / 已于 379a5e7 合并（拉取请求 59），由所有者评分。

## DONE (2027-01-02): iOS screenshot comment, stale section and footer (owner request, Orca task `task_b17effec4d56`)

- **Context:** branch `fix/ios-screenshot-comment` from `origin/master` 85f30ab. Run 52812463198 (head 3581597, PR 48) did rewrite the iOS section of comment 8209441644: its image pins `e64fac2`, which is that run's own image commit, not an old head. Run 52759298516 (head 47db10c, 17:33Z) had no iOS image: `ios-screenshots` failed ("the demo app got no 200"), the publish step found 0 shots, skipped the comment and left the previous iOS section with no notice. PRs 54, 55 and 56 (merged) and PR 53 (draft) have no screenshot comment: their `screenshot-changes` gave `needed=false` (no demo, example or screenshot-script path), and a draft runs no job. / 分支基于 `origin/master`；PR 48 的 iOS 段已由本次运行刷新；iOS 缺图发生在 run 52759298516，原因是模拟器演示 app 未返回 200，发布步骤静默保留旧段。
- **Prompt (summary) / 摘要:** the owner asked why the git-bot screenshot comment does not carry the iOS screenshot; learn from CollectionViewClassifyMenu; keep the pinned-commit URL format. Decided by the coordinator: fix the stale-section case so a failed or zero-image run says no screenshot for this head, reword the footer so the image-repo commit is not read as the PR head, open a ready PR titled with ci, learn-codebase, codegraph, conflict, and post `gitar auto-apply:on` on every open PR. Do not merge. / 摘要：拥有者询问截图评论为何缺 iOS 图；决定：失败或无图的运行写明本次 head 无截图，页脚区分镜像仓库提交与 PR head，开就绪 PR，在每个打开的 PR 上发 `gitar auto-apply:on`，不合并。
- **Rubric:** 100 = the fix is in a ready pull request whose CI run posts both sections pinned to its head (or to its own image commit), the comment read back through the API shows that, and each open PR has the gitar comment. 60 = the pull request is open with the fix and its checks reported.
- **Proof / 证明:** pull request 58, merged by the owner on 2027-01-02 02:52Z as `2bbc48d` (head `edf85e8`, which is in `master`). CI run 53211103185 at `edf85e8`: success; its comment 8284071500 (read back through the API) has an Android section pinned to `ad0e164` and an iOS section pinned to `7a423b5` of `ChenYilong/ChenYilong`, both image URLs answer HTTP 200, and the footer names the pull request head apart from the image commit. Run 53137200823 at `df5c908`: success, all eleven jobs including `ios-screenshots`. / 证明：拉取请求 58 由拥有者于 2027-01-02 02:52Z 合并；运行 53211103185 成功，评论含两段均钉住镜像提交的截图，链接返回 200。
- **Not verified / 未验证:** the failure notice (zero images, refused push, broken link) was checked only with stubbed `gh`, and the refused push was an empty token against GitHub, not in CI. PR 48's comment was not refreshed (it is merged; the fix applies to later runs). / 失败通知仅用桩 `gh` 验证，未在 CI 中触发；PR 48 的评论未刷新。
- **Status / 状态:** DONE, not scored (the owner scores). Rubric reached: ready PR, both sections pinned to their image commits, comment read back, gitar comment on each open PR. / 已完成，未评分（由拥有者评分）。
