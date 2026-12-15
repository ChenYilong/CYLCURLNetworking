# CI and CD (tag: `ci-cd`)

English only. The only workflow is `publish-registries.yml` (publishes a release); no workflow builds or tests. SonarCloud analyzes pull requests.

When a task needs build or test results, use these in order; GitHub CI is the last choice (owner, 2026-12-01):

1. **Build on this machine** (see [`macos.md`](macos.md) and [`testing.md`](testing.md)); record OS and tool versions.
2. **Ask a related session** for what cannot be built here, with the exact commit SHA: iOS to a session whose name
   begins with `mac`, other platforms to one beginning with `win`. A peer's result is evidence, never an approval.
3. **Wait for remote results** (SonarCloud, or a workflow once one exists) only when nothing above can replace them.

- Query pull request and check status through the GitHub MCP, not unauthenticated `curl`. An answer without the expected
  field is UNKNOWN, never "green".
- Never add a skip marker to a commit message.
- Merging, tags, releases and publishing stay with the owner.
