# CHANGES (append-only)

> **Not reviewed.** AI-generated; the maintainer has not checked these notes.

## 2026-12-16 weekly, first full pass, commit 5d34ac7

- Areas re-read: ios, android, packages-flutter, packages-react-native, packages-miniprogram-harmonyos, scripts. Notes created; no earlier notes.
- Skill edits (each checked in the code unless noted):
  - references/ios.md: macOS slice note, `resolve`/`connectTo` formats and precedence, `SessionConfiguration` and `CYLCronetOptions` fields, `start`/`setHostMappings` semantics (read).
  - references/webview-proxy.md: iOS proxy API and gotchas (read; 8 tests reproduced); Android proxy API, `apply` throws before `start`, minSdk 21 (read, orchestrator).
  - references/android.md: Cronet dependency chain, minSdk 24, Java 17, `CYLCronetOptions` defaults, cancel and `engine()` behaviour, buffered bodies (read; POMs and AARs).
  - references/flutter.md: SDK floors, version pins, option defaults, error code differences (read).
  - references/react-native.md: Android and iOS build facts, error and `start` differences (read; 3 JS tests reproduced).
  - references/miniprogram.md, references/harmonyos.md: defaults, Promise returns, header joining, errors (read; 4 mini program tests reproduced).
  - references/troubleshooting.md: iOS `request` before `start` row corrected; `-1003` and `-1000` rows added (read; from recorded passing tests); Android `apply` before `start` row; macOS link row (Info.plist).
  - SKILL.md: section 0 wording ("0.2.0" to "the version shown, 0.3.0 in this copy").
  - skills/README.md rewritten as the step-by-step integrator guide; `scripts/spm-mirror-README.md` carries the same steps for the mirror front page; README.md points to both.
- Hand-offs applied by the orchestrator: Android proxy facts to webview-proxy.md; iOS-slice fact to troubleshooting.md; SKILL.md wording. Not applied: `libcronet.155...so` name (stale on each Cronet upgrade, listed as a lead); the "0.3.0 has none" note in skills/README.md was rewritten.
- Mirror: synced 2026-12-16 from master 8167e12 (PR #17) by `scripts/sync-spm-mirror.sh master`; mirror commit 435842d on `CYLCURLNetworking-Swift` master; `skills/`, `.claude-plugin/` and the generated README verified through the GitHub API. The push used the owner's GitHub CLI login; the copied `SWIFT_MIRROR_TOKEN` was not tested. No mirror tag exists yet (the README's `<a tag of this mirror>` needs one).

## 2026-12-17 weekly, incremental, 5d34ac7..ab4ca52

- Areas re-read: ios, android, scripts/CI/docs.
- Skills: SKILL.md (unreleased engines, commit pin); ios.md (engines, trait, example compiled for both traits); android.md (client, engines, subproject steps, not built in a separate app); webview-proxy.md (engine independence); troubleshooting.md (engine failures, not reproduced).
- skills/README.md and the mirror README: "Switchable engines", Swift tools 6.1.
- Mirror: `CYLCURLNetworking-Swift` master synced on 2026-12-17 to 4b12977 from source 54dfbff (`chore/owner-tasks-4`, PR #22 not yet merged, on the owner's request) with `CYL_MIRROR_BRANCH=master`. Sync again from `master` after the merge.
- Notes committed with the owner's approval.

## 2026-12-18 mirror sync

- `CYLCURLNetworking-Swift` master is at b8deaa9 from source efd1edb (`chore/owner-tasks-4`, not yet merged), on the owner's request.
- The notes predate the merge of #23 into that branch; they were not re-read.
