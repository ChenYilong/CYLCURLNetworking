# Documentation (tag: `documentation`)

- [`docs/README.md`](../README.md) is the index: every document has a row there.
- Documents are bilingual (Chinese and English); agent rules and procedure documents are English only.
- A new API, fix, limit or demo updates its document and `README.md` in the same change.
- Screenshots and recordings are not committed here. They go to the image repository `ChenYilong/ChenYilong`, folder
  `CYLCURLNetworking/docs/assets`, and are linked as
  `https://raw.githubusercontent.com/ChenYilong/ChenYilong/master/CYLCURLNetworking/docs/assets/<file name>`.
  That repository is public: no local paths, user names, e-mail addresses or credentials in an image.
- Before every commit: `grep -rn -i -E "TODO|without Xcode|no simulator|no screenshots" docs README.md` and update
  stale notes. A finished `TODO` becomes `DONE` with its evidence.
