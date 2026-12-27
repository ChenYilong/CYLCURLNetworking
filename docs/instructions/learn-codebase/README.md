# learn-codebase: setup, ingestion and publishing

Read this before running `/claude-mem:learn-codebase` in this repository.

It comes from a run in a sibling project on 2026-11-29 with **claude-mem 17.0.2** on Windows. Plugin behavior can change between versions, so recheck it on a newer one. Statements marked *(code reading)* come from reading the plugin's bundled code and were not tested.

**AI agents: read this whole file before running `/claude-mem:learn-codebase`** (`AGENTS.md`, tag `memory`). It is English only (agent procedure document).

This repository is **public**. Treat everything in `docs/instructions/learn-codebase/` as published once committed.

## Placeholders

| Placeholder | Meaning |
|---|---|
| `<repo path>` | Absolute path of this repository on the current computer |
| `<port>` | `CLAUDE_MEM_WORKER_PORT` in the claude-mem settings |
| `OUTPUT_DIR` | Folder of the notes, default `docs/instructions/learn-codebase/notes/` (section 1) |
| `SKILLS_DIR` | Folder of the skills that a run updates, default `docs/instructions/skills/` (section 7) |
| `<tag>` | A release tag of this repository |
| `<OS user name>`, `<full name>`, `<cloud folder>` | Your own values. Never write them into this repository |

## Quick checklist on a new computer

1. Clone the repository and check out a branch that contains `docs/instructions/learn-codebase/`.
2. Install claude-mem and confirm that its worker is running.
3. Run the preflight (section 0). On MISSING, add the watch root (section 2) and restart the worker.
4. Verify ingestion (section 3).
5. Start the session **in the repository folder** and send the request of section 1 with `OUTPUT_DIR`, `SKILLS_DIR` and a mode.
6. Update the skills while reading (section 7); before any commit of notes follow section 4; sync and plugin: sections 9 and 10.

The claude-mem database does not travel with git. On a new computer, the watch root imports the committed `.md` notes again. Other memory records are not recreated this way.

## Files

Section numbers are the same across these files.

| Sections | File |
|:---|:---|
| 0, 2, 3 | [claude-mem watch root: check, set up, verify](watch-root.md) |
| 1, 6 | [Notes: where they go and how a run is requested](notes.md) |
| 4 | [Removing private information and committing](privacy.md) |
| 7, 8 | [Updating the skills while reading](skills-update.md) |
| 9, 10 | [Mirror sync and the Claude plugin](mirror-and-plugin.md) |
| 5, 11 | [Routine and run checklists](checklists.md) |
