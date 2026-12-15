# Skills for integrating CYLCURLNetworking

[EN] An [Agent Skill](https://docs.claude.com/en/docs/agents-and-tools/agent-skills/overview) that walks a coding agent (Claude Code, or any agent that reads `SKILL.md`) through adding CYLCURLNetworking to an app: Cronet with IP direct connection (HTTPDNS) on iOS and Android, the Flutter / React Native / mini program / HarmonyOS wrappers, and `CYLLocalProxy` for WebView HTTPDNS.

[CN] 供第三方集成方使用的 Agent Skill：让编码 Agent（Claude Code 或任何读取 `SKILL.md` 的 Agent）按步骤把 CYLCURLNetworking 集成进 App。

## Install / 安装

Copy the `cylcurlnetworking` folder into the app's repository (shared with the team) or into your user skills folder:

```bash
# in the app's repository / 放进 App 仓库（团队共享）
mkdir -p .claude/skills
git clone --depth 1 -b claude/focused-hypatia-nx219r https://github.com/ChenYilong/CYLCURLNetworking.git /tmp/cylcurl
cp -R /tmp/cylcurl/skills/cylcurlnetworking .claude/skills/

# or for yourself only / 或只给自己用
cp -R /tmp/cylcurl/skills/cylcurlnetworking ~/.claude/skills/
```

Then ask the agent, for example: "Integrate CYLCURLNetworking into this app with HTTPDNS" / "用 CYLCURLNetworking 给这个 App 接入 HTTPDNS".

Other agents: point them at `cylcurlnetworking/SKILL.md`; it links to one reference file per platform.

## Contents

| File | Covers |
| --- | --- |
| `cylcurlnetworking/SKILL.md` | What to use where, the decision steps, rules that apply to every platform |
| `references/ios.md` | SPM, `CYLCronet`, raw `Cronet`, CYLWebViewController hook |
| `references/android.md` | Gradle repository, `cylcronet`, ABI splits |
| `references/webview-proxy.md` | `CYLLocalProxy` on iOS 17+ and Android WebView |
| `references/flutter.md` | `cyl_cronet` plugin |
| `references/react-native.md` | `react-native-cyl-cronet` |
| `references/miniprogram.md` | WeChat mini program package (no IP direct connection) |
| `references/harmonyos.md` | HarmonyOS NEXT package (RCP, not compiled) |
| `references/troubleshooting.md` | Known build and runtime problems |
