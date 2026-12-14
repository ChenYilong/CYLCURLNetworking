# Agent rules for CYLCURLNetworking (any tool)

CYLCURLNetworking is an Objective-C (ARC) iOS networking layer built on a prebuilt libcurl, with Aliyun HTTPDNS,
a disk cache with cache policies, and `If-Modified-Since` support.

## Behavioral guidelines: read in full first (tag: `behavioral`)

- **Read [`docs/instructions/behavioral.md`](docs/instructions/behavioral.md) in full before any task.**

## Before touching code

- `docs/README.md` is the document index; `docs/Issues.md` lists the known defects and why the demo does not build.
- The public API is `CYLCURLNetworking/CYLCURLNetworking.h`.
- **Two copies of the sources exist.** Xcode compiles `CYLCURLNetworking/` (repository root) and takes `libcurl.a` and
  the frameworks from `CYLCURLNetworkingDemo/CYLCURLNetworking/ThirdParty/`. Edit the root copy.
- When code and `docs/` disagree, code wins. Fix the document in the same change.

## Tasks (tag: `task-workflow`)

- List other sessions first, record the task in `docs/task-log.md` before starting, score it, `DONE` only at 100.

## Documentation (tag: `documentation`)

- Bilingual (Chinese and English). A new API, fix or limit updates its document in the same change.

## Code (tag: `code`)

- Fix bugs in the library, never only in the demo. Do not add secrets or account IDs.

## macOS builds (tag: `macos`)

- Build from an APFS copy under `/tmp/xpr` with new derived data; use your own simulator by UDID.

## Testing (tag: `testing`)

- There is no CI. Build and test locally before pushing, and say what could not be verified.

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
| `git` | [git.md](docs/instructions/git.md) | Before any git operation, in full |
| `docs-lookup` | [docs-lookup.md](docs/instructions/docs-lookup.md) | A prompt names no document |
| `reply-greeting` | [reply-greeting.md](docs/instructions/reply-greeting.md) | Unsure about the greeting |
