# CYLCURLNetworking for Swift Package Manager (source mirror)

This repository is a **source mirror** of [ChenYilong/CYLCURLNetworking](https://github.com/ChenYilong/CYLCURLNetworking),
made for Swift Package Manager. It holds `Package.swift`, the iOS sources in `ios/Sources`, their tests, the prebuilt
Cronet in `Binaries/ios`, the `LICENSE` and the agent skill (`skills/`, `.claude-plugin/`). Do not edit it: every file is
replaced when the mirror is synced (`scripts/sync-spm-mirror.sh` in the source repository). Issues and pull requests belong
to the source repository.

This copy: branch `@BRANCH@`, source commit `@SHA@`.

```swift
dependencies: [
    .package(url: "https://github.com/ChenYilong/CYLCURLNetworking-Swift.git", from: "<a tag of this mirror>"),
],
targets: [
    .target(name: "YourApp", dependencies: [
        .product(name: "CYLCURLNetworking", package: "CYLCURLNetworking-Swift"),
    ]),
]
```

iOS 15 or later, Swift tools 5.6 or later. `CYLLocalProxy` for WKWebView needs iOS 17.

## Integrate with the agent skills

The skill in `skills/` of this tag tells your coding agent how to integrate CYLCURLNetworking. Use the same tag for the library and the skill.

1. **Install the skill (Claude Code):**

   ```sh
   claude plugin marketplace add ChenYilong/CYLCURLNetworking-Swift#<a tag of this mirror>
   claude plugin install cylcurlnetworking-skills@cylcurlnetworking
   ```

   Restart the session. Other agents: copy `skills/cylcurlnetworking` from the same tag into your project.
2. **Add the package** with the Swift snippet above, at the same tag.
3. **Ask the agent** (Claude Code shows the skill as `/cylcurlnetworking-skills:cylcurlnetworking`):

   | Task | Skill | Example request |
   | --- | --- | --- |
   | Add Cronet with IP direct connection (HTTPDNS), on iOS, Android, Flutter, React Native, mini programs or HarmonyOS, or a WebView proxy | `cylcurlnetworking` | "Integrate CYLCURLNetworking into this app with HTTPDNS." |
4. **Update:** when you move to a new tag, move the skill with it: `claude plugin marketplace update cylcurlnetworking`, then `claude plugin update cylcurlnetworking-skills@cylcurlnetworking`.

The skill is guidance for an agent; check what it does against the source repository's README and `docs/`.
