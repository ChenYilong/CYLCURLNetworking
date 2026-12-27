# Agent skill for integrating CYLCURLNetworking

An [Agent Skill](https://docs.claude.com/en/docs/agents-and-tools/agent-skills/overview) that guides a coding agent (Claude Code, or any agent that reads `SKILL.md`) through adding CYLCURLNetworking to an app: Cronet with IP direct connection (HTTPDNS) on iOS and Android, the Flutter, React Native, mini program and HarmonyOS wrappers, and `CYLLocalProxy` for WebView HTTPDNS.

This page is the step-by-step guide for **integrators**: how to install the skill, what to tell the agent, what the agent will do, how to check its work, and how to update. The skill itself is `cylcurlnetworking/SKILL.md`.

## What the library does, in one minute

- Your app asks an HTTPDNS service for the IP of a host. This library does **not** query HTTPDNS; you pass the answers in as `host -> IP`.
- A request still uses `https://host/...`. The library connects to the mapped IP but keeps the host name for TLS SNI, the certificate check and cookies. The server at that IP must hold a certificate for the host.
- Native API traffic goes through Cronet (the Chromium network stack). WebView traffic cannot, so `CYLLocalProxy` is a local proxy that relays WebView connections to the mapped IP.
- Mini programs cannot connect to an IP at all; their wrapper only gives the same API over `wx.request`.

## Switchable engines (release 1.101.2 and later)

Release 1.101.2 is the first that has these; 0.3.0 and older do not. Use the release number, never a commit or the `master` branch.

| Platform | What you get | How to take it |
| --- | --- | --- |
| iOS | `CYLNetworkEngine`: libcurl (default) or Cronet behind one protocol | SwiftPM `from: "1.101.2"` (or a later tag); add `traits: ["Cronet"]` for Cronet. Needs Swift tools 6.1 |
| Android | `CYLHttpClient`, OkHttp-style, with OkHttp, libcurl or Cronet engines | Gradle: `io.github.chenyilong:cyl-curl-networking:1.101.2` (the client, OkHttp engine), plus `io.github.chenyilong:cyl-curl-networking-engine-curl:1.101.2` and/or `io.github.chenyilong:cyl-curl-networking-engine-cronet:1.101.2` for the other engines, from the same Maven repository as `cyl-curl-networking-cronet` (see `references/android.md`) |

```swift
.package(url: "https://github.com/ChenYilong/CYLCURLNetworking.git",
         from: "1.101.2",
         traits: ["Cronet"])   // leave out for libcurl
```

1. Ask the agent: "Add CYLNetworkEngine from CYLCURLNetworking 1.101.2, using the libcurl engine (or Cronet). Tell me what that engine does not support before you change code."
2. Read its list of unsupported settings. Cronet throws `unsupported` for connect timeout, proxy, pinning, custom CA, cache, metrics and request interception.
3. Limits: Android libcurl HTTPDNS (`hostMappings`) has run on the API 30, 34 and 35 emulators; libcurl on iOS has a 2.5 s default connect timeout; no real device has been tested. Tested on an iOS 26.1 simulator and an API 35 emulator.

## Step 0: what you need first

| You have | Needs | Notes |
| --- | --- | --- |
| Native iOS app | Xcode, Swift Package Manager, iOS 15+ deployment target (iOS 17+ for `CYLLocalProxy` on WKWebView) | Swift Package Manager only; there is no CocoaPods |
| Native Android app | Gradle, `minSdk` 24 (`cylcronet`) or 21 (`cyllocalproxy`), Java 17 | The Cronet native code adds a lot of size for four ABIs; plan ABI splits or an App Bundle |
| Flutter app | Dart `^3.13.0`, Flutter 3.3 or newer | Android and iOS |
| React Native app | React Native 0.75+; iOS needs 0.87+ with Swift Package Manager | Installed from the release tarball |
| WeChat mini program | The mini program developer tools | No IP direct connection is possible |
| HarmonyOS NEXT app | DevEco Studio | Ran on an emulator only |
| An HTTPDNS service or SDK | Its answers as `host -> IP` | Never put its account ID or key into code the agent writes; the agent reads them from your existing configuration |

## Step 1: pick the version

Use a release tag, never the `master` branch (the engines above are in release 1.101.2 and later). The newest one is on the [Releases page](https://github.com/ChenYilong/CYLCURLNetworking/releases/latest). The agent checks it too (`SKILL.md`, section 0). Use one version for every platform of your app. The library, its mirror, this skill and the plugin are released under that same version.

## Step 2: install the skill

**Option A, Claude Code plugin (recommended).** The plugin carries only the integrator skill.

```bash
# once; add "#<tag>" to pin a tag that contains .claude-plugin/ (1.101.2 is the first)
claude plugin marketplace add ChenYilong/CYLCURLNetworking
claude plugin install cylcurlnetworking-skills@cylcurlnetworking
claude plugin list        # the plugin must be listed and enabled
```

Restart Claude Code. The skill is `/cylcurlnetworking-skills:cylcurlnetworking`; Claude also picks it when your request mentions HTTPDNS, Cronet, IP direct connection or `CYLLocalProxy`. To check, ask: "Which skills do you have for CYLCURLNetworking?"

**Option B, copy the folder** (any agent that reads `SKILL.md`; use the same tag as the library):

```bash
git clone --depth 1 --branch <tag> https://github.com/ChenYilong/CYLCURLNetworking-Swift.git /tmp/cylcurl

# shared with the team: in the app's repository
mkdir -p .claude/skills && cp -R /tmp/cylcurl/skills/cylcurlnetworking .claude/skills/

# or for yourself only
mkdir -p ~/.claude/skills && cp -R /tmp/cylcurl/skills/cylcurlnetworking ~/.claude/skills/
```

Other agents: point them at `cylcurlnetworking/SKILL.md`. It links one reference file per platform.

## Step 3: tell the agent what to do

Open the agent **in your app's repository**, on a new branch. Say which platform, which traffic needs HTTPDNS, and where the IP answers come from. Examples (change the bracketed parts):

| Goal | Example request |
| --- | --- |
| Any app | "Integrate CYLCURLNetworking into this app with HTTPDNS." |
| iOS, Alamofire-style API | "Add CYLCURLNetworking to this iOS app with Swift Package Manager at <tag>. Replace the Alamofire calls in `NetworkClient.swift` with `AF.request`, and feed the host-to-IP answers from our HTTPDNS SDK into the host mappings." |
| iOS, small API | "Use CYLCronet in this iOS app: `start` at launch with the first HTTPDNS answers, `setHostMappings` when they change." |
| Android | "Add `cyl-curl-networking-cronet:<tag>` to this Android app, start it in `Application`, and send our API calls through it with HTTPDNS mappings." |
| WebView pages | "Make the WKWebView and the Android WebView use CYLLocalProxy so page loads use HTTPDNS IPs." |
| Flutter | "Add the `cyl_curl_networking` package as a git dependency (path `packages/flutter/cyl_cronet`, ref <tag>) and route our API client through it." |
| React Native | "Install the React Native tarball from the <tag> release and call `start` / `request` from our API layer." |
| Mini program | "Add the mini program package and use its `request`; tell me what it cannot do." |
| HarmonyOS | "Add the HarmonyOS `.har` from the <tag> release and use `CylCronet`." |

Useful details to include: the version tag; which traffic (native API, WebView, or both); the file or class that makes requests today; how HTTPDNS answers reach the app (SDK, callback, cached value); whether the app must keep its current minimum OS versions.

## Step 4: what the agent will do

The skill makes the agent follow this order. You can follow along and answer its questions.

1. **Check the newest version** and use that number everywhere.
2. **Inspect the project** (`*.xcodeproj` / `Package.swift`, `build.gradle`, `pubspec.yaml`, `package.json`, `app.json`, `oh-package.json5`) and read the matching reference file. It asks only what the project cannot tell it.
3. **Add the dependency** at the exact version, with the platform's mechanism (SwiftPM package, Gradle repository and artifact, Flutter git dependency on the tag, release tarball, `.har`). npm, pub.dev and Maven Central can be behind the GitHub release: use the forms of the release unless the registry has that version.
4. **Start once, early**, with the first HTTPDNS answers in `hostMappings` (on iOS, `setHostMappings` before `start` does nothing).
5. **Route requests** through the library, keeping `https://host/...` in the URL and never an IP.
6. **Update mappings** when the HTTPDNS answers change, not on every request.
7. **For WebViews**, start `CYLLocalProxy` and apply it to the WebView (iOS 17+: `WKWebsiteDataStore.proxyConfigurations`; Android: `CYLLocalProxyWebView.apply` on the main thread).
8. **Verify** (step 5 below) and report each check as passed, failed with output, or not possible here.

## Step 5: check the result yourself

The agent should have done these; confirm them in the diff and on a device:

- [ ] No IP address in any URL, and no HTTPDNS account ID or key in code.
- [ ] `start` is called once, before the first request, with real mappings.
- [ ] Mapping an HTTPS host to an IP that serves it works; mapping it to an IP that does not serve it fails. That proves the mapping is used. Restore it afterwards.
- [ ] iOS: packages resolve (`xcodebuild -resolvePackageDependencies`) and the app builds for a simulator. The Cronet binary has iOS and iOS simulator slices only.
- [ ] Android: `./gradlew :app:assembleDebug` passes and the APK contains `lib/<abi>/libcronet.<version>.so`.
- [ ] Flutter: `flutter pub get`, `flutter analyze`, a debug build. React Native: type check, Android and iOS builds.
- [ ] WebView: one page loads through the proxy; on iOS the proxy is applied to every `WKWebsiteDataStore` the app uses.
- [ ] The app's minimum OS versions, Gradle repository mode and release splits are unchanged unless you agreed.

Known limits (state them to your team): no certificate pinning, no HTTP cache, no streaming bodies, no WebSocket, no background sessions in the Cronet APIs; the iOS Cronet binary is built by this project, so security updates depend on its rebuilds; real devices are not yet verified (a simulator and an emulator were).

## Step 6: update or remove

```bash
claude plugin marketplace update cylcurlnetworking
claude plugin update cylcurlnetworking-skills@cylcurlnetworking
claude plugin uninstall cylcurlnetworking-skills@cylcurlnetworking
```

When you move to a new library version, update the skill with it (copy option: copy the folder again from the new tag), then ask the agent: "Upgrade CYLCURLNetworking to <tag> and read its release notes for changed steps."

## When something fails

Ask the agent to read `cylcurlnetworking/references/troubleshooting.md` first. It lists the errors seen so far: a request before `start`, a host in no mapping, a certificate error at the mapped IP, a WebView that ignores the proxy, the proxy answering 502, a macOS link failure, app size.

## Contents

| File | Covers |
| --- | --- |
| `cylcurlnetworking/SKILL.md` | Which product to use, the steps, rules for every platform, verification |
| `references/ios.md` | SPM, the Alamofire-style `CYLCURLNetworking` API, `CYLCronet`, `CYLNetworkEngine` |
| `references/android.md` | Gradle repository, `cylcronet`, permissions, ABI size, the OkHttp-style client |
| `references/webview-proxy.md` | `CYLLocalProxy` for WKWebView (iOS 17+) and Android WebView |
| `references/flutter.md` | `cyl_curl_networking` plugin |
| `references/react-native.md` | `cyl-curl-networking-react-native` |
| `references/miniprogram.md` | WeChat mini program package (no IP direct connection) |
| `references/harmonyos.md` | HarmonyOS NEXT package (RCP, ran on an emulator) |
| `references/troubleshooting.md` | Known build and runtime problems |

The skill follows the facts in [`docs/`](https://github.com/ChenYilong/CYLCURLNetworking/blob/master/docs/README.md) and the code; when they disagree, the code wins.
