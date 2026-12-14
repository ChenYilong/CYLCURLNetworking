# Task log

## DONE (2026-12-14): Fix the SonarCloud findings of PR #1

- **Context:** the quality gate of PR #1 fails on `f930966`: reliability C, security D, 51.9 % duplicated new lines, 48 open issues.
- **Requirements:** the quality gate passes; fix in code, no `NOSONAR`, no "Accept" in the SonarCloud UI.
- **Prompt (verbatim, English):** `fix https://sonarcloud.io/dashboard?id=ChenYilong_CYLCURLNetworking&pullRequest=1`
- **Status:** done. Quality gate OK. Gradle unit tests (16), Swift proxy tests (8, on macOS) and mini program tests (4)
  pass; `package_prebuilt.py` reproduces the documented SHA-256 values. Not built: the Flutter example (the local Dart
  SDK 3.13.7 is older than the required 3.14.3).

## TODO (2026-12-15): make docs and instructions specific to this project

- **Context / 背景:** `AGENTS.md`, `CHANGELOG.md` and `docs/` were copied from other projects.
- **Prompt (verbatim):** 修改docs 以及instructions文件为本项目专属。我是从其它项目中copy过来的需要改造
- **Prompt (English):** Change the docs and instruction files to be specific to this project. I copied them from other
  projects and need to adapt them.
- **Rubric:** 100 = every tracked document and rule describes this repository, links resolve, copied files without a
  counterpart are gone from the repository. 60 = rules and core documents rewritten.
- **Status / 状态:** 90. Rules and documents rewritten; code unchanged; build fails (see [Issues.md](Issues.md)).
  `TODO` (10): the owner decides whether to remove the copied files that have no counterpart here (untracked on disk).
