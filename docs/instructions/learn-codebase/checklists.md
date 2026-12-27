# Routine and run checklists

Part of [learn-codebase](README.md).

## 5. Weekly and pre-release routine

1. **Weekly (incremental):** read the commit in `OUTPUT_DIR/report.md`, run `git diff --stat <that commit>..HEAD`, map the changed paths to areas and re-read only those. Update their notes in place and bump the header commit. Skip the run when nothing changed.
2. **Before each release (full pass):** do the weekly steps on the release commit, then re-read every area changed since the **previous release tag** (`git diff --stat <last tag>..HEAD`). Record the tag in `report.md` and `CHANGES.md`. Do this **before the tag is created**, so the skills and the plugin ship with the release.
3. Either run ends with sections 7 to 9 and the checklist in section 11.

## 11. Checklist for a run

- [ ] Preflight says OK (section 0)
- [ ] Request has `OUTPUT_DIR`, `SKILLS_DIR`, a mode, and every agent got both folders verbatim; `OUTPUT_DIR` is in the repository, not ignored, not in the deliverables folder
- [ ] Notes updated in place, no dates in names, each file under 64 KB, header with commit, date and "unverified"
- [ ] Weekly: only the areas changed since the commit in `report.md`; release: full pass on the release commit plus areas changed since the previous tag, before the tag
- [ ] Skills updated while reading, only from verified facts, one owner per skill, hand-offs and patch files logged in `CHANGES.md`
- [ ] `docs/instructions/skills/README.md` integration section refreshed (four rules of section 9); `plugin.json` `skills` lists every integrator skill
- [ ] `claude plugin validate .` passes
- [ ] Mirror synced by the script (section 9) after the merge, verified, and the mirror commit recorded in `CHANGES.md`
- [ ] Privacy scan and owner approval before the notes are committed (section 4)
