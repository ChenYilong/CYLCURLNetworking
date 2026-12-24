# CYLCURLNetworking for Swift Package Manager (source mirror)

This repository is a **source mirror** of [ChenYilong/CYLCURLNetworking](https://github.com/ChenYilong/CYLCURLNetworking), made for Swift Package Manager and for the agent skill. It holds `Package.swift`, the iOS sources in `ios/Sources`, their tests, the prebuilt Cronet in `Binaries/ios`, the `LICENSE`, and the agent skill (`skills/`, `.claude-plugin/`). Do not edit it: every file is replaced when the mirror is synced (`scripts/sync-spm-mirror.sh` in the source repository). Issues and pull requests belong to the source repository.

This copy: branch `@BRANCH@`, source commit `@SHA@`.

## Add the package (iOS 15+, Swift tools 6.1+)

```swift
dependencies: [
    .package(url: "https://github.com/ChenYilong/CYLCURLNetworking-Swift.git", from: "<a tag of this mirror>"),   // for Cronet in CYLNetworkEngine add: traits: ["Cronet"]
],
targets: [
    .target(name: "YourApp", dependencies: [
        .product(name: "CYLCURLNetworking", package: "CYLCURLNetworking-Swift"),
    ]),
]
```

Products: `CYLNetworkEngine` (one API over libcurl, the default, or Cronet by package trait; in every tag from `1.101.2` on), `CYLCurl` (libcurl behind `NSURLProtocol`), `CYLCURLNetworking` (Alamofire-style API on Cronet), `CYLCronet` (small API), `Cronet` (raw C API), `CYLLocalProxy` (WKWebView HTTPDNS proxy, iOS 17+). The Cronet and libcurl binaries have iOS and iOS simulator slices only; their licenses are in `third-party-licenses/`.

`CYLNetworkEngine` is in tag `1.101.2` and in every later tag of this mirror, so `from: "1.101.2"` (or a later tag) is enough. A copy of a branch (see "This copy" above) may be newer than the newest tag: depend on a commit with `revision:` only for that. Steps: "Switchable engines" in [`skills/README.md`](skills/README.md).

## Integrate with the agent skills, step by step

The skill in `skills/cylcurlnetworking` tells your coding agent how to add CYLCURLNetworking to an app: iOS, Android, Flutter, React Native, WeChat mini programs, HarmonyOS, and the WebView proxy. Use the **same tag** for the library and the skill.

1. **Prepare.** You need an HTTPDNS service or SDK whose answers (`host -> IP`) your app can read; the library does not query HTTPDNS. Use the platform's tools: Xcode with Swift tools 6.1 (iOS 15+), Gradle with `minSdk` 24 and Java 17 (Android), Flutter with Dart 3.13+, React Native 0.75+, DevEco Studio (HarmonyOS NEXT). Mini programs cannot connect to an IP.
2. **Install the skill in Claude Code.**

   ```sh
   claude plugin marketplace add ChenYilong/CYLCURLNetworking-Swift#<a tag of this mirror>
   claude plugin install cylcurlnetworking-skills@cylcurlnetworking
   claude plugin list
   ```

   Restart the session. Ask "Which skills do you have for CYLCURLNetworking?" to check. Other agents: copy `skills/cylcurlnetworking` from the same tag into the app (`.claude/skills/` for the team, `~/.claude/skills/` for you).
3. **Open the agent in your app's repository on a new branch** and say the platform, which traffic needs HTTPDNS (native API, WebView, or both), where the IP answers come from, and the tag.
4. **Ask**, naming the skill (Claude Code shows it as `/cylcurlnetworking-skills:cylcurlnetworking`):

   | Task | Skill | Example request |
   | --- | --- | --- |
   | Add Cronet with IP direct connection (HTTPDNS) on iOS, Android, Flutter, React Native, mini programs or HarmonyOS, or a WebView proxy | `cylcurlnetworking` | "Integrate CYLCURLNetworking into this app with HTTPDNS." |
   | iOS with Alamofire's names | `cylcurlnetworking` | "Add CYLCURLNetworking at <tag> and replace our Alamofire calls with `AF.request`, feeding HTTPDNS answers into the host mappings." |
   | WebView pages | `cylcurlnetworking` | "Make the WKWebView and Android WebView use CYLLocalProxy." |
5. **Follow what the agent does:** it checks the newest version, inspects the project, adds the dependency at the exact version, calls `start` once with the first HTTPDNS answers, routes requests with `https://host/...` (never an IP in the URL), updates the mappings only when answers change, and applies the proxy to WebViews.
6. **Check the result:** no IP in any URL and no HTTPDNS key in code; the app builds; mapping a host to an IP that serves it works and to one that does not fails (restore it); WebView pages load through the proxy. Real devices are not yet verified.
7. **Update** when you change versions: `claude plugin marketplace update cylcurlnetworking` then `claude plugin update cylcurlnetworking-skills@cylcurlnetworking`; remove with `claude plugin uninstall cylcurlnetworking-skills@cylcurlnetworking`.

The full guide, with example requests per platform, a checklist and the known limits, is [`skills/README.md`](skills/README.md). If something fails, the agent should read `skills/cylcurlnetworking/references/troubleshooting.md` first. The skill is guidance for an agent; check what it does against the source repository's README and `docs/`.
