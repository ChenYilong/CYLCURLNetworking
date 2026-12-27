# Updating the skills while reading

Part of [learn-codebase](README.md).

## 7. Update the skills while reading

The notes are for us; the skills in `SKILLS_DIR` are what integrators and their agents use. Update them **during the run, one area at a time**, not in a batch at the end:

1. Read the area and write or update its note in `OUTPUT_DIR`.
2. For each fact that changes an integrator's view (a public symbol, a setting, a command, a requirement), **verify it** in the code or by running the check, then edit the matching skill at once.
3. Add a line to the run's `CHANGES.md` entry: the skill file, what changed, how it was verified.

**Unverified leads never go into a skill.** Each skill file has **one owning agent** (the one that reads its area), so edits do not conflict; a fact for another area's skill goes into `CHANGES.md` as a hand-off line and that skill's owner applies it. Keep each edit small and local; never rewrite a whole skill. If `SKILLS_DIR` is write-protected, do not work around it: write the intended edits as a patch file in `OUTPUT_DIR`, list it in `CHANGES.md` and ask the owner to apply it from an unrestricted session.

## 8. Changed area to skill file

There is one skill, `cylcurlnetworking`, with one reference file per platform.

| Changed area | File to update (under `docs/instructions/skills/cylcurlnetworking/`) |
| --- | --- |
| `ios/Sources/CYLCURLNetworking`, `CYLCronet`, `Package.swift` | `references/ios.md` |
| `ios/Sources/CYLLocalProxy`, `android/cyllocalproxy` | `references/webview-proxy.md` |
| `android/cylcronet`, Gradle coordinates, permissions | `references/android.md` |
| `packages/flutter` | `references/flutter.md` |
| `packages/react-native` | `references/react-native.md` |
| `packages/miniprogram` | `references/miniprogram.md` |
| `packages/harmonyos` | `references/harmonyos.md` |
| `scripts/verify-*`, known build or runtime problems | `references/troubleshooting.md` |
| Release version, registries, which product to use | `SKILL.md` (version line, section 0) and `docs/instructions/skills/README.md` |

A skill states the version of `.claude-plugin/plugin.json`, the same as the code and the mirror ([ci-cd.md](../ci-cd.md)): a run that edits a skill keeps it equal; a release changes it (`scripts/release/bump.py`), and the mirror sync refuses a mismatch. Prefer fixing a stale skill over adding one; link to code and `docs/` instead of copying them. The skill edits of a run go in the same pull request as its notes; the notes are committed only after the owner approves (section 4).
