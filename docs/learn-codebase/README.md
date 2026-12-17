# learn-codebase: setup, ingestion and publishing

Read this before running `/claude-mem:learn-codebase` in this repository.

It comes from a run in a sibling project on 2026-11-29 with **claude-mem 17.0.2** on Windows. Plugin behavior can change between versions, so recheck it on a newer one. Statements marked *(code reading)* come from reading the plugin's bundled code and were not tested.

**AI agents: read this whole file before running `/claude-mem:learn-codebase`** (`AGENTS.md`, tag `memory`). It is English only (agent procedure document).

This repository is **public**. Treat everything in `docs/learn-codebase/` as published once committed.

## Placeholders

| Placeholder | Meaning |
|---|---|
| `<repo path>` | Absolute path of this repository on the current computer |
| `<port>` | `CLAUDE_MEM_WORKER_PORT` in the claude-mem settings |
| `OUTPUT_DIR` | Folder of the notes, default `docs/learn-codebase/notes/` (section 1) |
| `SKILLS_DIR` | Folder of the skills that a run updates, default `skills/` (section 7) |
| `<tag>` | A release tag of this repository |
| `<OS user name>`, `<full name>`, `<cloud folder>` | Your own values. Never write them into this repository |

## Quick checklist on a new computer

1. Clone the repository and check out a branch that contains `docs/learn-codebase/`.
2. Install claude-mem and confirm that its worker is running.
3. Run the preflight (section 0). On MISSING, add the watch root (section 2) and restart the worker.
4. Verify ingestion (section 3).
5. Start the session **in the repository folder** and send the request of section 1 with `OUTPUT_DIR`, `SKILLS_DIR` and a mode.
6. Update the skills while reading (section 7); before any commit of notes follow section 4; sync and plugin: sections 9 and 10.

The claude-mem database does not travel with git. On a new computer, the watch root imports the committed `.md` notes again. Other memory records are not recreated this way.

## 0. Before every run: check the watch root (preflight)

Run this **before the first file is read**. Notes only reach claude-mem if `~/.claude-mem/settings.json` has a watch root for this repository; a run without it writes notes that are never imported.

The field `CLAUDE_MEM_MEMORY_WATCH_ROOTS` is a **string** that holds a JSON array, one entry per project on this computer. An entry belongs to this repository when **both** hold: its `path` resolves (after `~` expansion) to `<repo>/docs/learn-codebase` or to a folder that contains `OUTPUT_DIR`, and its `project` is `CYLCURLNetworking`. An entry of another project does not count.

Read-only check. Save it outside the repository and run it **from inside `<repo>`**; the first argument is `OUTPUT_DIR` (default `docs/learn-codebase/notes`), the second the project name:

```python
import json, os, pathlib, subprocess, sys

repo = pathlib.Path(subprocess.check_output(["git", "rev-parse", "--show-toplevel"], text=True, encoding="utf-8").strip()).resolve()
out = (repo / (sys.argv[1] if len(sys.argv) > 1 else "docs/learn-codebase/notes")).resolve()
project = sys.argv[2] if len(sys.argv) > 2 else "CYLCURLNetworking"
data_dir = pathlib.Path(os.environ.get("CLAUDE_MEM_DATA_DIR") or pathlib.Path.home() / ".claude-mem")
data = json.loads((data_dir / "settings.json").read_text(encoding="utf-8-sig"))
raw = data.get("CLAUDE_MEM_MEMORY_WATCH_ROOTS") or ""
roots = json.loads(raw) if raw.strip() else []
for r in roots:
    root = pathlib.Path(r["path"]).expanduser().resolve()
    if r.get("project") == project and (out == root or root in out.parents):
        print("OK:", r["project"], "->", root)
        sys.exit(0)
print("MISSING: no watch root for project", project, "that contains", out)
sys.exit(1)
```

| Result | Do |
| --- | --- |
| `OK` | Go on with the run |
| `MISSING` | Stop; do not read code yet. Append the entry with the script of section 2 (it keeps other projects' entries and backs the file up), restart the worker, verify (section 3), run the check again, and tell the owner the worker was restarted (it affects every session that uses claude-mem) |
| File or field missing, or invalid JSON | Stop and tell the owner. Never create or repair `settings.json` yourself |
| Right path, another `project` | Do not add a second entry for the path; tell the owner |

The check reads one file outside the repository, which the owner allows for this purpose. Never print other projects' paths or names into notes, commits or pull requests.

## 1. Where the notes go: one stable set

The `learn-codebase` skill has **no output option**, and no setting moves only the claude-mem deliverables folder `<data dir>/deliverables/` (`CLAUDE_MEM_DATA_DIR` moves the whole data directory, database included, so do not use it for this). So the request names the folder, inside the repository.

**Decision (2026-12-16): one set of notes updated in place, not one folder per run** (reasons: section 6). Default `OUTPUT_DIR` is `docs/learn-codebase/notes/` with stable names and no dates in folder or file names:

- `report.md`: entry point, the commit that was read, the date, the state of each area, the open leads.
- `notes-<area>-<n>.md`: reading notes, one area per agent. Areas: `ios`, `android`, `packages-flutter`, `packages-react-native`, `packages-miniprogram`, `packages-harmonyos`, `scripts`, `docs`.
- `CHANGES.md`: append-only, one short entry per run (date, commit range, areas re-read, skills changed, mirror or tag if any). The only place where dates accumulate.
- Every note starts with a header: the commit read, the date, and **unverified**. Keep each file under **64 KB** (larger files are not imported). If an old dated folder exists, move it with `git mv` into this layout; none exists today.

### Request format

Every request carries `OUTPUT_DIR`, `SKILLS_DIR` and a mode. Give both folders **verbatim to every agent** of the run; an agent never picks another folder.

| Parameter | Meaning | Default |
| --- | --- | --- |
| `OUTPUT_DIR` | Notes folder, inside the repository | `docs/learn-codebase/notes/` |
| `SKILLS_DIR` | Folder of the skills that are updated while reading | `skills/` |
| Mode | `weekly` or `release <tag>` (section 5) | `weekly` |

```text
Read AGENTS.md and docs/learn-codebase/README.md, then run learn-codebase for this repository.
Mode: weekly            (or: release <tag>)
OUTPUT_DIR: docs/learn-codebase/notes/
SKILLS_DIR: skills/
Update the notes in OUTPUT_DIR in place (stable names, no dates in names); re-read only the areas changed since the commit in OUTPUT_DIR/report.md; append one entry to OUTPUT_DIR/CHANGES.md.
Update the matching skill in SKILLS_DIR as soon as a change is verified (README section 7), not at the end.
Keep every file under 64 KB. Do not write into ~/.claude-mem/deliverables. Do not commit the notes until I approve.
```

Check `OUTPUT_DIR` before writing: it is inside the repository, is **not git-ignored** (an ignored file inside the session folder is copied into the deliverables folder), and is not `~/.claude-mem/deliverables`. If it is not under `docs/learn-codebase/`, say so in `report.md` and `CHANGES.md` and tell the owner to add a watch root for it (section 2). Create it if missing.

Rules for the output:

- Start the session **in the repository folder**, so records use the project `CYLCURLNetworking`.
- Do not register notes as `work_product`: that copies them into the deliverables folder (two copies that do not sync).
- Put the repository name in work-state list names; sessions with the same project name share lists.
- Mark every defect claim as unverified, checked in the source, or reproduced. Leave vendored and generated files out (`Binaries/`, `Cronet.xcframework`, build output) and list them with the reason.

## 2. Reconfiguring CLAUDE_MEM_MEMORY_WATCH_ROOTS

This setting makes claude-mem import Markdown files from a folder as memory records. It is stored **per computer** and is not part of the repository.

**File:** `settings.json` in the claude-mem data directory, by default `~/.claude-mem/settings.json`.

> **Warning:** this file can hold a cloud sync token in plain text, and so can every backup copy of it. Never commit it, paste it into a chat or an issue, or print the whole file.

**Format.** The value is a JSON array **stored as a string**, so it is escaped twice. Before escaping, it looks like this:

```json
[{"path": "<repo path>/docs/learn-codebase", "project": "CYLCURLNetworking"}]
```

| Rule | Detail |
|---|---|
| Entries | At most 8 *(code reading)*. Several repositories can share the list, so **add to it; do not overwrite it** |
| `path` | Absolute, or starting with `~/`, which is expanded to the home directory *(code reading)* |
| `project` | The name the records are stored and searched under. Use `CYLCURLNetworking` |
| Scope | Point at `docs/learn-codebase`, not the whole `docs/` folder |

**Use a script instead of escaping by hand.** Save this outside the repository as `add_watch_root.py`:

```python
import json, os, shutil, sys, time

settings_path, repo_path, project = sys.argv[1:4]
notes = os.path.join(os.path.abspath(repo_path), "docs", "learn-codebase")
if not os.path.isdir(notes):
    sys.exit("Folder not found: " + notes)

with open(settings_path, encoding="utf-8") as f:
    settings = json.load(f)

key = "CLAUDE_MEM_MEMORY_WATCH_ROOTS"
if key not in settings:
    sys.exit(key + " is not a top-level key; check the file layout of this claude-mem version")

roots = json.loads(settings[key] or "[]")
# Keep the other repositories; replace only the entry for this project.
roots = [r for r in roots if r["project"] != project]
roots.append({"path": notes, "project": project})
if len(roots) > 8:
    sys.exit("claude-mem accepts at most 8 watch roots; remove one first")

backup = settings_path + ".bak-watchroots-" + time.strftime("%Y%m%d-%H%M%S")
shutil.copy2(settings_path, backup)
settings[key] = json.dumps(roots)  # the value is a JSON string inside a JSON file
with open(settings_path, "w", encoding="utf-8", newline="\n") as f:
    json.dump(settings, f, indent=2, ensure_ascii=False)
    f.write("\n")

print("Watch roots now:", ", ".join(r["project"] for r in roots))
print("Backup:", os.path.basename(backup))
```

Run it with Python 3:

```sh
python -I add_watch_root.py ~/.claude-mem/settings.json "<repo path>" CYLCURLNetworking
```

The script replaces an existing entry with the same project name, keeps the others, and makes a backup first. It rewrites the whole file with two-space indentation.

**Restart the worker.** The watcher is created only when the worker starts. All open sessions share this worker, so restart it when a short interruption is acceptable.

```sh
curl -s http://127.0.0.1:<port>/api/health                  # note the pid
curl -s -X POST http://127.0.0.1:<port>/api/admin/restart
curl -s http://127.0.0.1:<port>/api/health                  # after a few seconds: new pid, "initialized":true
```

## 3. Verifying ingestion

Count the imported records and distinct files. This uses only the Python standard library:

```sh
python -I -c "import sqlite3,os,pathlib; u=pathlib.Path(os.path.expanduser('~/.claude-mem/claude-mem.db')).as_uri()+'?mode=ro'; print(sqlite3.connect(u,uri=True).execute(\"select count(*), count(distinct json_extract(metadata,'$.sourcePath')) from observations where project='CYLCURLNetworking' and json_valid(metadata) and json_extract(metadata,'$.source')='memory-file'\").fetchone())"
```

The second number should equal the number of `.md` files under `docs/learn-codebase/`. The first is larger after edits.

Then search with the project name:

```sh
curl -s -G http://127.0.0.1:<port>/api/search --data-urlencode "query=lifecycle findings" --data-urlencode "project=CYLCURLNetworking"
```

What the watcher does *(code reading, apart from the import and revisions we observed)*:

- Reads `.md` files only. `.tsv` lists, scripts and text output are not imported.
- Skips files larger than **64 KB**. Split a note before it reaches the limit.
- Stops at 500 files per root and a folder depth of 8.
- Skips symbolic links and names that start with a dot.
- Stores **each changed version as a new record**. Old versions stay.
- A different repository path produces new records, because the path is part of each record's fingerprint.

Records under this project are not part of the start-up timeline of a session that uses another project name (with `CLAUDE_MEM_CONTEXT_PROJECTS=current`). Search with the project name, or work from the repository folder.

The notes exist on disk only while the checked-out branch contains them. On other branches the watcher finds nothing new; records already stored remain.

**Ingestion happens before review.** The watcher imports a file shortly after it is written. Redacting it later does not remove the earlier version from the local database. So keep secrets out of this folder from the start.

## 4. Removing private information and committing

Do these in order. Commit and push by the `git` rules.

### 4.1 Prepare

1. Check whether the repository is public: `gh repo view --json visibility`.
2. Use a separate branch for the notes. Do not add them to the branch of an unrelated open pull request. Check which commits the new branch carries compared with `master` before you open a pull request.
3. Follow [`AGENTS.md`](../../AGENTS.md): add a TODO entry with the verbatim prompt to [`docs/task-log.md`](../task-log.md), and use the commit format and author line of the `git` rules.
4. **A verbatim prompt can contain local paths.** Shorten them to `~/...` and add a visible note saying so. Do this **before the first `git add`**, so that git history never needs rewriting.

### 4.2 Scan for personal data

Put the patterns in a file **outside the repository**. A pattern file avoids shell quoting mistakes, which broke our inline searches. Replace the placeholders with your real values there, never here.

```text
(^|[^A-Za-z])[A-Za-z]:[\\/]
[\\/]Users[\\/]
[\\/]home[\\/][a-z]
<OS user name>
<full name>
<cloud folder>
App[D]ata
One[D]rive
scratch[p]ad
\.claude[\\/](projects|plugins)
[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}
[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}
```

Also add any local worktree folders and lock-file paths you used.

```sh
grep -rniE -f <pattern file> docs/learn-codebase
git diff docs/ | grep '^+' | grep -niE -f <pattern file>
```

Review every match. Image names such as `name@2x.png` match the e-mail pattern and are harmless.

### 4.3 Scan for credentials

First, a keyword search. Read each matching line:

```sh
grep -rniE "secret|token|passw|api[_-]?key|private[_ -]?key|credential|keystore|bearer|signing" docs/learn-codebase
```

These commands also match their own lines in this guide.

Most matches in code notes are identifiers. Do not copy the contents of any key or keystore file into the notes.

Second, a search for common credential formats. A clean result does not prove that there is no secret.

```sh
grep -rnE "ghp_[A-Za-z0-9]{20}|github_pat_|sk-[A-Za-z0-9_-]{20}|AKIA[0-9A-Z]{16}|BEGIN [A-Z ]*PRIVATE KEY|eyJ[A-Za-z0-9_-]{20,}\." docs/learn-codebase
```

### 4.4 Mark what nobody has reviewed

Put this at the top of every note, with the correct commit:

```markdown
> **Not reviewed.** AI-generated notes on commit `<commit>`; the maintainer has not checked them. Of the findings, only what is marked reproduced / `[probe]` was reproduced by running code; `[read]`, `[doc]` and `[unverified]` statements were not run.
```

In findings tables, spell out the evidence for each row, for example "read only, not reproduced". If something was reproduced on only one platform, say which. Check line numbers and quoted claims against the repository before publishing.

### 4.5 Stage, check, commit and push

Before any git operation in a run, read [`../instructions/git.md`](../instructions/git.md) in full.

1. Stage exact paths only, for example `git add docs/learn-codebase docs/task-log.md`. Do not use `git add .`.
2. Check the list with `git diff --cached --name-status`. It must not contain `._*` files, settings files or backups.
3. Run the scans of 4.2 and 4.3 again on the staged additions: `git diff --cached | grep '^+' | grep -niE -f <pattern file>`.
4. Run `git diff --cached --check`.
5. Confirm that `git config user.email` is the address the repository rules require.
6. Mark the task log entry DONE, commit, then push. Confirm with `git ls-remote --heads origin <branch>` that the remote commit equals `git rev-parse HEAD`.

Cleaning the committed files does not change old records in the local claude-mem database. If you use claude-mem cloud sync, check what it uploads; we did not verify that.

## 5. Weekly and pre-release routine

1. **Weekly (incremental):** read the commit in `OUTPUT_DIR/report.md`, run `git diff --stat <that commit>..HEAD`, map the changed paths to areas and re-read only those. Update their notes in place and bump the header commit. Skip the run when nothing changed.
2. **Before each release (full pass):** do the weekly steps on the release commit, then re-read every area changed since the **previous release tag** (`git diff --stat <last tag>..HEAD`). Record the tag in `report.md` and `CHANGES.md`. Do this **before the tag is created**, so the skills and the plugin ship with the release.
3. Either run ends with sections 7 to 9 and the checklist in section 11.

## 6. Evaluation: dated folder per run or one set in place

Plan: a weekly run and one before each release, so 50+ runs a year.

| Criterion | A: dated folder per run | B: one set, updated in place |
| --- | --- | --- |
| Size per year | A full copy per run: tens of MB a year in a public repository | One copy; only changed areas change |
| claude-mem revisions | Every run adds new records with the same file names; searches return several runs of one note, and old runs claim what the code no longer does | An unchanged file adds nothing; a changed file adds one revision |
| Staleness | The reader must pick the newest folder; an agent may open an old one | One path, always the newest; the header names the commit |
| Review cost | The owner reviews the full set every week | The diff shows only what changed |
| History | In folder names | In git (`git log -p -- docs/learn-codebase/notes`) and `CHANGES.md` |

**Recommendation: B, one set.** Cautions that apply to B too: claude-mem saves every edit of a watched file as a new revision and we found no step that removes older ones, so keep the watch path and file names stable across computers, and never rewrite a file that did not change.

## 7. Update the skills while reading

The notes are for us; the skills in `SKILLS_DIR` are what integrators and their agents use. Update them **during the run, one area at a time**, not in a batch at the end:

1. Read the area and write or update its note in `OUTPUT_DIR`.
2. For each fact that changes an integrator's view (a public symbol, a setting, a command, a requirement), **verify it** in the code or by running the check, then edit the matching skill at once.
3. Add a line to the run's `CHANGES.md` entry: the skill file, what changed, how it was verified.

**Unverified leads never go into a skill.** Each skill file has **one owning agent** (the one that reads its area), so edits do not conflict; a fact for another area's skill goes into `CHANGES.md` as a hand-off line and that skill's owner applies it. Keep each edit small and local; never rewrite a whole skill. If `SKILLS_DIR` is write-protected, do not work around it: write the intended edits as a patch file in `OUTPUT_DIR`, list it in `CHANGES.md` and ask the owner to apply it from an unrestricted session.

## 8. Changed area to skill file

There is one skill, `cylcurlnetworking`, with one reference file per platform.

| Changed area | File to update (under `skills/cylcurlnetworking/`) |
| --- | --- |
| `ios/Sources/CYLCURLNetworking`, `CYLCronet`, `Package.swift` | `references/ios.md` |
| `ios/Sources/CYLLocalProxy`, `android/cyllocalproxy` | `references/webview-proxy.md` |
| `android/cylcronet`, Gradle coordinates, permissions | `references/android.md` |
| `packages/flutter` | `references/flutter.md` |
| `packages/react-native` | `references/react-native.md` |
| `packages/miniprogram` | `references/miniprogram.md` |
| `packages/harmonyos` | `references/harmonyos.md` |
| `scripts/verify-*`, known build or runtime problems | `references/troubleshooting.md` |
| Release version, registries, which product to use | `SKILL.md` (version line, section 0) and `skills/README.md` |

A skill states the version of `.claude-plugin/plugin.json`, the same as the code and the mirror ([ci-cd.md](../instructions/ci-cd.md)): a run that edits a skill keeps it equal; a release changes it (`scripts/release/bump.py`), and the mirror sync refuses a mismatch. Prefer fixing a stale skill over adding one; link to code and `docs/` instead of copying them. The skill edits of a run go in the same pull request as its notes; the notes are committed only after the owner approves (section 4).

## 9. Sync to the mirror repository

The mirror is **`ChenYilong/CYLCURLNetworking-Swift`** (created 2026-12-16, same pattern as the sibling projects' `<project>-Swift` mirrors: public, MIT, default branch `master`, topics `mirrored-repository` and `spm`). It holds the Swift package files so an app that adds the package clones about 60 MB instead of the whole repository, plus the skill and plugin manifests.

- **Rule:** skills are edited in this repository (`SKILLS_DIR`, `skills/`) and published from the mirror. Every integrator-facing link points at the mirror. Never edit the mirror by hand: the script **replaces everything except `.git`**, so a hand-made file is deleted by the next sync.
- **Script:** `scripts/sync-spm-mirror.sh [<branch>]` (catalog: [scripts.md](../instructions/scripts.md)). It copies `Package.swift`, `LICENSE`, `ios/Sources`, `ios/Tests`, `Binaries/ios`, and `skills/` and `.claude-plugin/` when the commit has them, writes the mirror's `README.md` from `scripts/spm-mirror-README.md`, never force-pushes, syncs only a branch already pushed to `origin`, and records the source commit in the mirror commit message (`Sync from ChenYilong/CYLCURLNetworking@<sha> (<branch>)`). `CYL_MIRROR_TAG=<x.y.z>` also tags the mirror commit and refuses an existing tag.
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

This repository (and its mirror, section 9) is a Claude Code plugin marketplace: `.claude-plugin/marketplace.json` lists the plugin `cylcurlnetworking-skills`, and `.claude-plugin/plugin.json` lists its integrator-facing skills one by one in `skills` (an array of directories): today `./skills/cylcurlnetworking`. Skills about this repository's own process (git and commit rules, CI waiting, scripts, docs upkeep, release) are maintainer skills: they are not listed, so the plugin does not load them into an integrator's session. **A new integrator skill is not exposed until its path is added to `plugin.json`** in the same pull request.

```sh
claude plugin marketplace add ChenYilong/CYLCURLNetworking#<tag>   # pin a tag whose commit has .claude-plugin/
claude plugin install cylcurlnetworking-skills@cylcurlnetworking
claude plugin list
claude plugin marketplace update cylcurlnetworking
claude plugin update cylcurlnetworking-skills@cylcurlnetworking
claude plugin uninstall cylcurlnetworking-skills@cylcurlnetworking
```

The skill appears as `/cylcurlnetworking-skills:cylcurlnetworking`; Claude also picks it when the task matches its description. Restart the session after installing. **Without the plugin**, copy `skills/cylcurlnetworking` from the same tag into `.claude/skills/` ([`skills/README.md`](../../skills/README.md)).

`claude plugin validate .` accepted both manifests and listed exactly the one skill (2026-12-16). **Not verified:** installing from GitHub on another machine, and the `#<tag>` pin (release 0.3.0 predates `.claude-plugin/`; the first tag after this change can be pinned). Record the result in `CHANGES.md` after the first release that carries the plugin.

## 11. Checklist for a run

- [ ] Preflight says OK (section 0)
- [ ] Request has `OUTPUT_DIR`, `SKILLS_DIR`, a mode, and every agent got both folders verbatim; `OUTPUT_DIR` is in the repository, not ignored, not in the deliverables folder
- [ ] Notes updated in place, no dates in names, each file under 64 KB, header with commit, date and "unverified"
- [ ] Weekly: only the areas changed since the commit in `report.md`; release: full pass on the release commit plus areas changed since the previous tag, before the tag
- [ ] Skills updated while reading, only from verified facts, one owner per skill, hand-offs and patch files logged in `CHANGES.md`
- [ ] `skills/README.md` integration section refreshed (four rules of section 9); `plugin.json` `skills` lists every integrator skill
- [ ] `claude plugin validate .` passes
- [ ] Mirror synced by the script (section 9) after the merge, verified, and the mirror commit recorded in `CHANGES.md`
- [ ] Privacy scan and owner approval before the notes are committed (section 4)
