# Agent rules for CYLCURLNetworking (any tool)

CYLCURLNetworking is the networking library for CYLWeb on every platform, built on Cronet with IP direct connection
(HTTPDNS). `README.md` has the platform table.

## Behavioral guidelines: read in full first (tag: `behavioral`)

- **Read [`docs/instructions/behavioral.md`](docs/instructions/behavioral.md) in full before any task.**

## Before touching code

- `README.md` lists platforms and their state; `docs/README.md` is the document index.
- Cronet (current): `Package.swift`, `ios/`, `android/`, `packages/`, prebuilt artifacts in `Binaries/`.
- `CYLCURLNetworkingDemo/`: the iOS demo app, Swift, on the released Swift package from GitHub (pinned in its project; bump it with a release).
- The 2017 libcurl layer was removed on 2026-12-15; it is readable at tag `0.2.0`. The current libcurl engine is
  `ios/Sources/CYLCurl` (from EMASCurl, `docs/Network-Engines.md`), chosen by the `libcurl` trait.
- When code and `docs/` disagree, code wins. Fix the document in the same change.

## Tasks (tag: `task-workflow`)

- List other sessions first, record the task in `docs/task-log.md` before starting, score it, `DONE` only at 100.

## Documentation (tag: `documentation`)

- Bilingual (Chinese and English). A new API, fix or limit updates its document in the same change.

## Code (tag: `code`)

- iOS is Swift and Swift Package Manager only; Objective-C only where Swift cannot, with the reason
  ([code.md](docs/instructions/code.md)). No CocoaPods.
- Fix bugs in the library, never only in the demo. Do not add secrets or account IDs.

## macOS builds (tag: `macos`)

- Build from an APFS copy under `/tmp/xpr` with new derived data; use your own simulator by UDID.

## Testing (tag: `testing`)

- `ci.yml` checks each pull request: release scripts, Android unit and emulator tests on Linux, iOS tests on a macOS simulator; the HarmonyOS compile and device tests are local only. Build and test locally before pushing, and say what could not be verified.

## CI and CD (tag: `ci-cd`)

- **Read [`docs/instructions/ci-cd.md`](docs/instructions/ci-cd.md) in full before any CI or CD operation.** A local CI dry run on a simulator prefers `simslim` (installed with `brew install mobai-app/tap/simslim`).
- A release version must be >= the CYLTabBarController `master` podspec version ([ci-cd.md](docs/instructions/ci-cd.md)); the release script and workflow enforce it.
- One version for the code, the mirror, `.claude-plugin/plugin.json` and the skills ([ci-cd.md](docs/instructions/ci-cd.md)).
- `publish-registries.yml` publishes a release; `ci.yml` runs the Linux checks, the Android emulator tests and the iOS tests (macOS simulator) on pull requests. Verify on this machine first, then ask a related session, wait for remote results last.

## Examples (tag: `example`)

- **Read [`docs/instructions/example.md`](docs/instructions/example.md) in full before any operation on an example or demo.**

## Memory (tag: `memory`)

- Before `/claude-mem:learn-codebase`, read [`docs/instructions/learn-codebase/README.md`](docs/instructions/learn-codebase/README.md) in full.

## Scripts (tag: `scripts`)

- **Read [`docs/instructions/scripts.md`](docs/instructions/scripts.md) in full before running or writing any script.**
  Project scripts live in `scripts/`; check its catalog first, and decide keep or delete after the task.

## Git and pull requests (tag: `git`)

- **Read [`docs/instructions/git.md`](docs/instructions/git.md) in full before any git operation.**

## Finding a document (tag: `docs-lookup`)

- Use memory and conversation context first; if still unclear, create a new document instead of searching.

## Reply greeting (tag: `reply-greeting`)

- Start every reply with `Hi, <OS>/CYLCURLNetworking:`.

## Tag reference

| Tag | Full rule | When to read |
|:---|:---|:---|
| `behavioral` | [behavioral.md](docs/instructions/behavioral.md) | Every task, in full |
| `task-workflow` | [task-workflow.md](docs/instructions/task-workflow.md) | Starting a task |
| `documentation` | [documentation.md](docs/instructions/documentation.md) | Editing documents |
| `code` | [code.md](docs/instructions/code.md) | Editing code |
| `macos` | [macos.md](docs/instructions/macos.md) | Building or running |
| `testing` | [testing.md](docs/instructions/testing.md) | Verifying |
| `ci-cd` | [ci-cd.md](docs/instructions/ci-cd.md) | Before any CI or CD operation, in full |
| `example` | [example.md](docs/instructions/example.md) | Before any example or demo operation, in full |
| `memory` | [README.md](docs/instructions/learn-codebase/README.md) | Before learn-codebase |
| `scripts` | [scripts.md](docs/instructions/scripts.md) | Before any script operation, in full |
| `git` | [git.md](docs/instructions/git.md) | Before any git operation, in full |
| `docs-lookup` | [docs-lookup.md](docs/instructions/docs-lookup.md) | A prompt names no document |
| `reply-greeting` | [reply-greeting.md](docs/instructions/reply-greeting.md) | Unsure about the greeting |
