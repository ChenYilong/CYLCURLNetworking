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
| `references/harmonyos.md` | HarmonyOS NEXT package (RCP, compiles, never run) |
| `references/troubleshooting.md` | Known build and runtime problems |

The skill follows the `master` branch. Its facts come from the documents in [`docs/`](../docs/README.md); when they disagree, the documents and the code win.
