# Git, commits and pull requests (tag: `git`)

**Read this file in full before any git operation.**

- Run `touch .git/NO_AUTO_SYNC` before every commit so the vault's auto sync stays out.
- Commitizen style, English only: `feat: ✨`, `fix: 🐛`, `docs: 📝`, `chore: 🔧`, `refactor: ♻️`.
- Every commit body has the author line `By  @ChenYilong <luohanchenyilong@163.com>` (two spaces after `By`),
  before any trailers.
- On a branch other than `master`: commit and push when the work is written, without asking. On `master`: ask.
- Every branch with commits has an open pull request; ask before opening one when more than two are open.
- Stage exact paths. Never commit `._*`, `xcuserdata/`, or `docs/todo/` (private local notes).
- No skip-CI markers in commit messages.
- Merging, force pushes, deleting branches, tags and releases belong to the owner.
