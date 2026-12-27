# Removing private information and committing

Part of [learn-codebase](README.md).

## 4. Removing private information and committing

Do these in order. Commit and push by the `git` rules.

### 4.1 Prepare

1. Check whether the repository is public: `gh repo view --json visibility`.
2. Use a separate branch for the notes. Do not add them to the branch of an unrelated open pull request. Check which commits the new branch carries compared with `master` before you open a pull request.
3. Follow [`AGENTS.md`](../../../AGENTS.md): add a TODO entry with the verbatim prompt to [`docs/task-log.md`](../../task-log.md), and use the commit format and author line of the `git` rules.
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
grep -rniE -f <pattern file> docs/instructions/learn-codebase
git diff docs/ | grep '^+' | grep -niE -f <pattern file>
```

Review every match. Image names such as `name@2x.png` match the e-mail pattern and are harmless.

### 4.3 Scan for credentials

First, a keyword search. Read each matching line:

```sh
grep -rniE "secret|token|passw|api[_-]?key|private[_ -]?key|credential|keystore|bearer|signing" docs/instructions/learn-codebase
```

These commands also match their own lines in this guide.

Most matches in code notes are identifiers. Do not copy the contents of any key or keystore file into the notes.

Second, a search for common credential formats. A clean result does not prove that there is no secret.

```sh
grep -rnE "ghp_[A-Za-z0-9]{20}|github_pat_|sk-[A-Za-z0-9_-]{20}|AKIA[0-9A-Z]{16}|BEGIN [A-Z ]*PRIVATE KEY|eyJ[A-Za-z0-9_-]{20,}\." docs/instructions/learn-codebase
```

### 4.4 Mark what nobody has reviewed

Put this at the top of every note, with the correct commit:

```markdown
> **Not reviewed.** AI-generated notes on commit `<commit>`; the maintainer has not checked them. Of the findings, only what is marked reproduced / `[probe]` was reproduced by running code; `[read]`, `[doc]` and `[unverified]` statements were not run.
```

In findings tables, spell out the evidence for each row, for example "read only, not reproduced". If something was reproduced on only one platform, say which. Check line numbers and quoted claims against the repository before publishing.

### 4.5 Stage, check, commit and push

Before any git operation in a run, read [`../instructions/git.md`](../git.md) in full.

1. Stage exact paths only, for example `git add docs/instructions/learn-codebase docs/task-log.md`. Do not use `git add .`.
2. Check the list with `git diff --cached --name-status`. It must not contain `._*` files, settings files or backups.
3. Run the scans of 4.2 and 4.3 again on the staged additions: `git diff --cached | grep '^+' | grep -niE -f <pattern file>`.
4. Run `git diff --cached --check`.
5. Confirm that `git config user.email` is the address the repository rules require.
6. Mark the task log entry DONE, commit, then push. Confirm with `git ls-remote --heads origin <branch>` that the remote commit equals `git rev-parse HEAD`.

Cleaning the committed files does not change old records in the local claude-mem database. If you use claude-mem cloud sync, check what it uploads; we did not verify that.
