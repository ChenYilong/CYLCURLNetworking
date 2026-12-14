# macOS: Xcode, simulator, local builds (tag: `macos`)

- The vault is exFAT and Xcode writes `._*` files there. Build from an APFS copy:
  `rsync -a --exclude '._*' --exclude .git ./ /tmp/xpr/cylcurl/`, then copy changed sources back.
- Use a new `-derivedDataPath` (or `SYMROOT` / `OBJROOT`) for every build.
- Use your own simulator by UDID; never `simctl shutdown all`; never kill processes by name.
- The project has no shared scheme: build with `-target CYLCURLNetworkingDemo`, or create a scheme in Xcode.
- Build blockers and their state: [`docs/Issues.md`](../Issues.md).
