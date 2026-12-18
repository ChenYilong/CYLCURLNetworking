---
name: cyl-ci-cd
description: Use before any CI or CD operation in CYLCURLNetworking (a local CI dry run, waiting for checks, a release, a mirror sync).
---

# CI and CD in CYLCURLNetworking

1. Read [`docs/instructions/ci-cd.md`](../../../docs/instructions/ci-cd.md) in full. It holds the order of evidence, the
   release version floor and the simulator rule for a local CI dry run; this skill only points to it.
2. For a simulator dry run, prefer `simslim` on your own simulator; fall back to `xcrun simctl` as that file says.
