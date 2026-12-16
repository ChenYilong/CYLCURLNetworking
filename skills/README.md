# Agent skill for integrating CYLCURLNetworking

An [Agent Skill](https://docs.claude.com/en/docs/agents-and-tools/agent-skills/overview) that guides a coding agent (Claude Code, or any agent that reads `SKILL.md`) through adding CYLCURLNetworking to an app: Cronet with IP direct connection (HTTPDNS) on iOS and Android, the Flutter, React Native, mini program and HarmonyOS wrappers, and `CYLLocalProxy` for WebView HTTPDNS.

## Install

Copy the `cylcurlnetworking` folder into the app's repository (shared with the team) or into your own skills folder:

```bash
git clone --depth 1 https://github.com/ChenYilong/CYLCURLNetworking.git /tmp/cylcurl

# in the app's repository
mkdir -p .claude/skills && cp -R /tmp/cylcurl/skills/cylcurlnetworking .claude/skills/

# or for yourself only
mkdir -p ~/.claude/skills && cp -R /tmp/cylcurl/skills/cylcurlnetworking ~/.claude/skills/
```

Then ask the agent, for example: "Integrate CYLCURLNetworking into this app with HTTPDNS."

Other agents: point them at `cylcurlnetworking/SKILL.md`. It links one reference file per platform.

## Integrate with the agent skills (Claude Code plugin)

This repository is also a Claude Code plugin marketplace (`.claude-plugin/`). Pin a tag whose commit contains `.claude-plugin/` (the first release after 0.3.0; 0.3.0 itself has none), and add the package at the same tag:

```bash
claude plugin marketplace add ChenYilong/CYLCURLNetworking#<tag>
claude plugin install cylcurlnetworking-skills@cylcurlnetworking
claude plugin list
# after upgrading the library
claude plugin marketplace update cylcurlnetworking
claude plugin update cylcurlnetworking-skills@cylcurlnetworking
claude plugin uninstall cylcurlnetworking-skills@cylcurlnetworking
```

Restart the session; the skill appears as `/cylcurlnetworking-skills:cylcurlnetworking`. Without the plugin, copy the folder as shown under Install, from the same tag.

| Skill | Example request |
| --- | --- |
| `cylcurlnetworking` | "Integrate CYLCURLNetworking into this app with HTTPDNS." |

Minimum versions (from `Package.swift` and `android/*/build.gradle.kts`): iOS 15 and Swift tools 5.6 (`CYLLocalProxy` on WKWebView needs iOS 17); Android `minSdk` 24 for `cylcronet`, 21 for `cyllocalproxy`. Not yet verified: installing from GitHub on another machine, and the `#<tag>` pin.

## Contents

| File | Covers |
| --- | --- |
| `cylcurlnetworking/SKILL.md` | Which product to use, the steps, rules for every platform, verification |
| `references/ios.md` | SPM, the Alamofire-style `CYLCURLNetworking` API, `CYLCronet` |
| `references/android.md` | Gradle repository, `cylcronet`, permissions, ABI size |
| `references/webview-proxy.md` | `CYLLocalProxy` for WKWebView (iOS 17+) and Android WebView |
| `references/flutter.md` | `cyl_curl_networking` plugin |
| `references/react-native.md` | `cyl-curl-networking-react-native` |
| `references/miniprogram.md` | WeChat mini program package (no IP direct connection) |
| `references/harmonyos.md` | HarmonyOS NEXT package (RCP, ran on an emulator) |
| `references/troubleshooting.md` | Known build and runtime problems |

The skill follows the `master` branch. Its facts come from the documents in [`docs/`](../docs/README.md); when they disagree, the documents and the code win.
