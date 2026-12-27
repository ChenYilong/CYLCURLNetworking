# claude-mem watch root: check, set up, verify

Part of [learn-codebase](README.md).

## 0. Before every run: check the watch root (preflight)

Run this **before the first file is read**. Notes only reach claude-mem if `~/.claude-mem/settings.json` has a watch root for this repository; a run without it writes notes that are never imported.

The field `CLAUDE_MEM_MEMORY_WATCH_ROOTS` is a **string** that holds a JSON array, one entry per project on this computer. An entry belongs to this repository when **both** hold: its `path` resolves (after `~` expansion) to `<repo>/docs/instructions/learn-codebase` or to a folder that contains `OUTPUT_DIR`, and its `project` is `CYLCURLNetworking`. An entry of another project does not count.

Read-only check. Save it outside the repository and run it **from inside `<repo>`**; the first argument is `OUTPUT_DIR` (default `docs/instructions/learn-codebase/notes`), the second the project name:

```python
import json, os, pathlib, subprocess, sys

repo = pathlib.Path(subprocess.check_output(["git", "rev-parse", "--show-toplevel"], text=True, encoding="utf-8").strip()).resolve()
out = (repo / (sys.argv[1] if len(sys.argv) > 1 else "docs/instructions/learn-codebase/notes")).resolve()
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

## 2. Reconfiguring CLAUDE_MEM_MEMORY_WATCH_ROOTS

This setting makes claude-mem import Markdown files from a folder as memory records. It is stored **per computer** and is not part of the repository.

**File:** `settings.json` in the claude-mem data directory, by default `~/.claude-mem/settings.json`.

> **Warning:** this file can hold a cloud sync token in plain text, and so can every backup copy of it. Never commit it, paste it into a chat or an issue, or print the whole file.

**Format.** The value is a JSON array **stored as a string**, so it is escaped twice. Before escaping, it looks like this:

```json
[{"path": "<repo path>/docs/instructions/learn-codebase", "project": "CYLCURLNetworking"}]
```

| Rule | Detail |
|---|---|
| Entries | At most 8 *(code reading)*. Several repositories can share the list, so **add to it; do not overwrite it** |
| `path` | Absolute, or starting with `~/`, which is expanded to the home directory *(code reading)* |
| `project` | The name the records are stored and searched under. Use `CYLCURLNetworking` |
| Scope | Point at `docs/instructions/learn-codebase`, not the whole `docs/` folder |

**Use a script instead of escaping by hand.** Save this outside the repository as `add_watch_root.py`:

```python
import json, os, shutil, sys, time

settings_path, repo_path, project = sys.argv[1:4]
notes = os.path.join(os.path.abspath(repo_path), "docs", "instructions", "learn-codebase")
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

The second number should equal the number of `.md` files under `docs/instructions/learn-codebase/`. The first is larger after edits.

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
