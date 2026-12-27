# Mirror sync and the Claude plugin

Part of [learn-codebase](README.md).

## 9. Sync to the mirror repository

The mirror is **`ChenYilong/CYLCURLNetworking-Swift`** (created 2026-12-16, same pattern as the sibling projects' `<project>-Swift` mirrors: public, MIT, default branch `master`, topics `mirrored-repository` and `spm`). It holds the Swift package files so an app that adds the package clones about 60 MB instead of the whole repository, plus the skill and plugin manifests.

- **Rule:** skills are edited in this repository (`SKILLS_DIR`, `docs/instructions/skills/`) and published from the mirror. Every integrator-facing link points at the mirror. Never edit the mirror by hand: the script **replaces everything except `.git`**, so a hand-made file is deleted by the next sync.
- **Script:** `scripts/sync-spm-mirror.sh [<branch>]` (catalog: [scripts.md](../scripts.md)). It copies `Package.swift`, `LICENSE`, `ios/Sources`, `ios/Tests`, `Binaries/ios`, and `docs/instructions/skills/` (written as `skills/`, the layout of the mirror) and `.claude-plugin/` when the commit has them, writes the mirror's `README.md` from `scripts/spm-mirror-README.md`, never force-pushes, syncs only a branch already pushed to `origin`, and records the source commit in the mirror commit message (`Sync from ChenYilong/CYLCURLNetworking@<sha> (<branch>)`). `CYL_MIRROR_TAG=<x.y.z>` also tags the mirror commit and refuses an existing tag.
- **After a run:**
  1. Merge the skill pull request into `master`.
  2. Run the script from the repository root with the token in the environment: `CYL_MIRROR_TOKEN="$(…)" scripts/sync-spm-mirror.sh master`. The token is the repository secret `SWIFT_MIRROR_TOKEN` (never printed); a local run needs the owner's token.
  3. Verify: `gh api repos/ChenYilong/CYLCURLNetworking-Swift/contents/skills --jq '.[].name'` lists `cylcurlnetworking`, and the latest mirror commit names the source commit.
  4. Record the mirror commit in `CHANGES.md`.
- **Dry run before changing the script:** `git init --bare <tmp>/mirror.git`, push the branch to `origin`, run `CYL_MIRROR_URL=<tmp>/mirror.git scripts/sync-spm-mirror.sh <branch>` (set inline, so it can never fall back to the real mirror), clone the result, check that `skills/` and `.claude-plugin/` sit next to `Package.swift`, and run `claude plugin validate .` in the clone.
- **The mirror's README** is generated at each sync from `scripts/spm-mirror-README.md`; never edit it in the mirror. Its "Integrate with the agent skills" section is refreshed in every run from the verified skills, with four rules: the table equals `plugin.json` `skills`; versions (iOS 15, Swift tools 6.1, from `Package.swift`) match the manifests read in this run; no unverified leads; same pull request as the skill edits. After the sync, open the mirror front page and check it.
- **Pushing to the mirror is outside this repository and cannot be undone cleanly.** Do it only when the owner asks and the pull request is merged. If the token is missing, stop and tell the owner.
- **Status 2026-12-17:** the mirror is synced by hand with the script; it has no tags yet. The release workflow does not call the script yet (owner item).

## 10. Use the skills with `claude plugin` (for integrators)

This repository (and its mirror, section 9) is a Claude Code plugin marketplace: `.claude-plugin/marketplace.json` lists the plugin `cylcurlnetworking-skills`, and `.claude-plugin/plugin.json` lists its integrator-facing skills one by one in `skills` (an array of directories): today `./docs/instructions/skills/cylcurlnetworking` here and `./skills/cylcurlnetworking` in the mirror (rewritten by the sync). Skills about this repository's own process (git and commit rules, CI waiting, scripts, docs upkeep, release) are maintainer skills: they are not listed, so the plugin does not load them into an integrator's session. **A new integrator skill is not exposed until its path is added to `plugin.json`** in the same pull request.

```sh
claude plugin marketplace add ChenYilong/CYLCURLNetworking#<tag>   # pin a tag whose commit has .claude-plugin/
claude plugin install cylcurlnetworking-skills@cylcurlnetworking
claude plugin list
claude plugin marketplace update cylcurlnetworking
claude plugin update cylcurlnetworking-skills@cylcurlnetworking
claude plugin uninstall cylcurlnetworking-skills@cylcurlnetworking
```

The skill appears as `/cylcurlnetworking-skills:cylcurlnetworking`; Claude also picks it when the task matches its description. Restart the session after installing. **Without the plugin**, copy `skills/cylcurlnetworking` from the same tag of the mirror into `.claude/skills/` ([`docs/instructions/skills/README.md`](../skills/README.md)).

`claude plugin validate .` accepted both manifests and listed exactly the one skill (2026-12-16). **Not verified:** installing from GitHub on another machine, and the `#<tag>` pin (release 0.3.0 predates `.claude-plugin/`; the first tag after this change can be pinned). Record the result in `CHANGES.md` after the first release that carries the plugin.
