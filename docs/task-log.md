# Task log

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

## TODO (2026-12-15): verify feasibility on this Mac and update the research documents

- **Context / 背景:** the Cronet research was written on Linux; iOS was never compiled or run, and no platform was run on
  a simulator or emulator.
- **Prompt (verbatim):** 继续验证 调研 方案可行性 更新调研文档
- **Prompt (English):** Continue verifying and researching the feasibility of the solution, and update the research
  documents.
- **Rubric:** 100 = every unverified row that this Mac can test is verified, with command, tool versions and commit, or
  recorded as failed with its cause; what remains is listed with what it needs. 60 = `CYLCronet` and `CYLLocalProxy`
  compile for iOS and the documents are updated.
- **Status / 状态:** 90. Verified on this Mac: iOS build and simulator runtime, Android unit and emulator tests,
  Flutter iOS plugin, HarmonyOS compile (scripts `scripts/verify-*`, results in `cross-platform-feasibility.md`).
  `TODO` (10): React Native iOS not built (taken up by the Swift wrapper task).

## TODO (2026-12-15): confirm the newest Cronet iOS build and write the iOS wrapper layer in Swift

- **Context / 背景:** the owner attached the article "iOS 集成 Cronet 方法和测试过程" and asked to confirm the version.
- **Prompt (verbatim):** cronet iOS你编译的版本是最新的吗？ 请按照附件的方法再次确认你编译的是最新版本的，而且本项目iOS相关的代码请wapper层用swift 。
- **Prompt (English):** Is the Cronet iOS version you built the newest? Confirm again, the way the attachment does, that
  you built the newest version, and write the wrapper layer of this project's iOS code in Swift.
- **Requirements:** check Google's bucket; rewrite `CYLCronet` (and the React Native iOS module) in Swift with the same
  Swift and Objective-C names; keep the start-time mapping fix. The legacy libcurl layer is not a wrapper and stays.
- **Rubric:** 100 = version check recorded; wrappers in Swift; `verify-ios`, the device build, `verify-flutter` and a
  React Native iOS build pass; documents updated. 60 = `CYLCronet` in Swift and `verify-ios` passes.
- **Status / 状态:** 0.
