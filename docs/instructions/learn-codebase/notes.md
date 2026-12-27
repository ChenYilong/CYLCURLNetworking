# Notes: where they go and how a run is requested

Part of [learn-codebase](README.md).

## 1. Where the notes go: one stable set

The `learn-codebase` skill has **no output option**, and no setting moves only the claude-mem deliverables folder `<data dir>/deliverables/` (`CLAUDE_MEM_DATA_DIR` moves the whole data directory, database included, so do not use it for this). So the request names the folder, inside the repository.

**Decision (2026-12-16): one set of notes updated in place, not one folder per run** (reasons: section 6). Default `OUTPUT_DIR` is `docs/instructions/learn-codebase/notes/` with stable names and no dates in folder or file names:

- `report.md`: entry point, the commit that was read, the date, the state of each area, the open leads.
- `notes-<area>-<n>.md`: reading notes, one area per agent. Areas: `ios`, `android`, `packages-flutter`, `packages-react-native`, `packages-miniprogram`, `packages-harmonyos`, `scripts`, `docs`.
- `CHANGES.md`: append-only, one short entry per run (date, commit range, areas re-read, skills changed, mirror or tag if any). The only place where dates accumulate.
- Every note starts with a header: the commit read, the date, and **unverified**. Keep each file under **64 KB** (larger files are not imported). If an old dated folder exists, move it with `git mv` into this layout; none exists today.

### Request format

Every request carries `OUTPUT_DIR`, `SKILLS_DIR` and a mode. Give both folders **verbatim to every agent** of the run; an agent never picks another folder.

| Parameter | Meaning | Default |
| --- | --- | --- |
| `OUTPUT_DIR` | Notes folder, inside the repository | `docs/instructions/learn-codebase/notes/` |
| `SKILLS_DIR` | Folder of the skills that are updated while reading | `docs/instructions/skills/` |
| Mode | `weekly` or `release <tag>` (section 5) | `weekly` |

```text
Read AGENTS.md and docs/instructions/learn-codebase/README.md, then run learn-codebase for this repository.
Mode: weekly            (or: release <tag>)
OUTPUT_DIR: docs/instructions/learn-codebase/notes/
SKILLS_DIR: docs/instructions/skills/
Update the notes in OUTPUT_DIR in place (stable names, no dates in names); re-read only the areas changed since the commit in OUTPUT_DIR/report.md; append one entry to OUTPUT_DIR/CHANGES.md.
Update the matching skill in SKILLS_DIR as soon as a change is verified (section 7), not at the end.
Keep every file under 64 KB. Do not write into ~/.claude-mem/deliverables. Do not commit the notes until I approve.
```

Check `OUTPUT_DIR` before writing: it is inside the repository, is **not git-ignored** (an ignored file inside the session folder is copied into the deliverables folder), and is not `~/.claude-mem/deliverables`. If it is not under `docs/instructions/learn-codebase/`, say so in `report.md` and `CHANGES.md` and tell the owner to add a watch root for it (section 2). Create it if missing.

Rules for the output:

- Start the session **in the repository folder**, so records use the project `CYLCURLNetworking`.
- Do not register notes as `work_product`: that copies them into the deliverables folder (two copies that do not sync).
- Put the repository name in work-state list names; sessions with the same project name share lists.
- Mark every defect claim as unverified, checked in the source, or reproduced. Leave vendored and generated files out (`Binaries/`, `Cronet.xcframework`, build output) and list them with the reason.

## 6. Evaluation: dated folder per run or one set in place

Plan: a weekly run and one before each release, so 50+ runs a year.

| Criterion | A: dated folder per run | B: one set, updated in place |
| --- | --- | --- |
| Size per year | A full copy per run: tens of MB a year in a public repository | One copy; only changed areas change |
| claude-mem revisions | Every run adds new records with the same file names; searches return several runs of one note, and old runs claim what the code no longer does | An unchanged file adds nothing; a changed file adds one revision |
| Staleness | The reader must pick the newest folder; an agent may open an old one | One path, always the newest; the header names the commit |
| Review cost | The owner reviews the full set every week | The diff shows only what changed |
| History | In folder names | In git (`git log -p -- docs/instructions/learn-codebase/notes`) and `CHANGES.md` |

**Recommendation: B, one set.** Cautions that apply to B too: claude-mem saves every edit of a watched file as a new revision and we found no step that removes older ones, so keep the watch path and file names stable across computers, and never rewrite a file that did not change.
