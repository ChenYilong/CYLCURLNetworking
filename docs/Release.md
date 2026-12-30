# Release / 发布

合并、打标签、发布由仓库所有者决定。 / Merging, tagging and publishing are the owner's decisions.

最新版本 / Newest version: https://github.com/ChenYilong/CYLCURLNetworking/releases/latest

```sh
scripts/release/run.sh prepare X.Y.Z        # 写版本号、生成 Android AAR / bump manifests, build the AARs
# 写 CHANGELOG 的 "## X.Y.Z"，跑 verify 脚本，合并到 master / changelog, verify, merge
# 更新 docs/instructions/skills/ 与 README.md：版本里已有的部分不再写作未发布 / update docs/instructions/skills/ and README.md: what the release holds is no longer unreleased
scripts/release/run.sh publish X.Y.Z --yes  # 打 tag、建 GitHub Release / tag and release
```

`publish` 在 `docs/instructions/skills/` 或 `README.md` 仍含 "no release contains"、"unreleased" 或 "not released" 时停止：先把该版本包含的引擎改写为已发布，并更新固定的提交。
`publish` stops while `docs/instructions/skills/` or `README.md` still contains "no release contains", "unreleased" or "not released": first describe the
engines that the version holds as released, and update the pinned commit.

版本号必须不低于 CYLTabBarController `master` 分支 `CYLTabBarController.podspec` 的 `s.version`（目前 1.101.2）；`run.sh` 和工作流会检查。
The version must be at least `s.version` of `CYLTabBarController.podspec` on that project's `master` (1.101.2 today); `run.sh` and the workflow check it.

代码库、镜像库、两处的 skills 与 `.claude-plugin/plugin.json` 使用同一个版本号，只由 `run.sh prepare` 写入；镜像标签必须与之相同。
The code repository, the mirror, the skills in both and `.claude-plugin/plugin.json` share one version, written only by `run.sh prepare`; a mirror tag must equal it.

标签不能移动：出错就发下一个版本。pub.dev、Swift 镜像库、npm（两个包）与 Maven Central（五个构件）自 2026-12-25 起都提供 1.101.2；ohpm 尚未发布，目前也不向它发布。
A tag never moves; release a newer version instead. pub.dev, the Swift mirror, npm (both packages) and Maven Central (all five artifacts) serve 1.101.2 since 2026-12-25; ohpm has nothing, and nothing goes there for now.

已发布版本的 Android 文件（`Binaries/android/maven` 里每个版本标签对应的文件）不得改动或删除，只有 `maven-metadata.xml` 可以变；CI 的 `scripts` 任务运行 `scripts/release/run.sh check-frozen`，按 git 对象编号与标签比较。
The Android files of a released version (every file in `Binaries/android/maven` at a version tag) must not change or disappear; only `maven-metadata.xml` may. The `scripts` CI job runs `scripts/release/run.sh check-frozen`, which compares git object ids with the tags.

发布前查看 curl 安全公告（https://curl.se/docs/security.html）：iOS 上移植的 Secure Transport 后端（`scripts/libcurl-sectransp.patch`）得不到 curl 的修复，公告涉及该后端或已打补丁的文件时，先在本仓库修复或在发布说明中写明。
Before each release read the curl advisories (https://curl.se/docs/security.html): the ported Secure Transport backend of iOS (`scripts/libcurl-sectransp.patch`) gets no fixes from curl, so when an advisory touches that backend or a patched file, fix it here or say so in the release notes.

Swift 包要求 Swift tools 6.1（旧版工具链的使用者会受影响）：1.101.2 的发布说明已写明，之后的版本不必重复。
The Swift package needs Swift tools 6.1, which breaks consumers on older tools: the 1.101.2 notes say so, later versions need not repeat it.

## 桥接的引擎 / Engines of the bridges

React Native 与 Flutter 的 `createClient` / `CylHttpClient` 需要引擎。发布前它们靠一个固定的提交和 `mavenLocal()`；`run.sh prepare` 把这些换成该版本：两个 iOS 清单（`packages/react-native/ios/Package.swift`、`packages/flutter/cyl_cronet/ios/cyl_curl_networking/Package.swift`）的 `revision: "<提交>"` 变成 `exact: "X.Y.Z"`，两个 Android 构建文件里的 `mavenLocal()` 删除（引擎 AAR 由 `prepare` 发到 `Binaries/android/maven`，桥接本来就读那里）。用法文档里"不在 0.3.0 发布版里"之类的话要手工改；`publish` 在清单仍有 `revision:`、`mavenLocal()` 或这些话时停止。之后新建的应用只靠这个版本就能得到引擎：iOS 设 `CYL_NETWORKING_ENGINES`，Android 设 `cylEnginesVersion=X.Y.Z`。
React Native `createClient` and Flutter `CylHttpClient` need the engines. Before a release they rely on a pinned commit and `mavenLocal()`; `run.sh prepare` replaces both with the version: in the two iOS manifests (`packages/react-native/ios/Package.swift`, `packages/flutter/cyl_cronet/ios/cyl_curl_networking/Package.swift`) `revision: "<commit>"` becomes `exact: "X.Y.Z"`, and `mavenLocal()` is removed from the two Android build files (`prepare` publishes the engine AARs into `Binaries/android/maven`, which the bridges already read). Texts such as "not in release 0.3.0" in the Usage files, the Flutter README, the two skill pages and the manifest comments are changed by hand; `publish` stops while a manifest still has `revision:`, a build file has `mavenLocal()` or one of those texts is left. After that a new app gets the engines from the release alone: iOS sets `CYL_NETWORKING_ENGINES`, Android sets `cylEnginesVersion=X.Y.Z`. Until then `scripts/verify-bridges/pin.sh` shows that both manifests resolve their pin from GitHub with `libcurl` and `cronet`.

## GitHub Actions

npm 和 Maven Central 由 `publish-registries.yml` 发布（只在手动运行时，输入已发布的标签，需在 `release` 环境批准）；Central 上传后仍要在网站点
Publish。仓库 secret：`NPM_TOKEN`、`MAVEN_CENTRAL_USERNAME`、`MAVEN_CENTRAL_PASSWORD`、`SIGNING_KEY`、`SIGNING_PASSWORD`、`SWIFT_MIRROR_TOKEN`（对镜像库有写权限；CI 的截图任务还需要它对 `ChenYilong/ChenYilong` 有 Contents 写权限）。
`publish-registries.yml` publishes npm and Maven Central (only on a manual start with a released tag, approved in the `release`
environment); the Central upload is still published by hand on the portal. Secrets: the five above and `SWIFT_MIRROR_TOKEN` (write access to the mirror; the screenshot job of CI also needs Contents write on `ChenYilong/ChenYilong`).

**Swift 镜像库 / Swift mirror.** 发布 GitHub Release 会自动启动该工作流，只运行版本下限检查和 `swift-mirror` 任务（`scripts/release/mirror.sh <tag>`）。镜像复制的是 `master`，所以它必须紧接着 `publish` 运行：在此之前又合并了别的提交时任务失败，什么也不推送。镜像已有该标签且指向同一发布提交时为绿色，指向别的提交时为红色；标签永不移动。
Publishing the GitHub release starts the workflow by itself; then only the version floor and the `swift-mirror` job run (`scripts/release/mirror.sh <tag>`). The mirror copies `master`, so the run comes directly after `publish`: when something else was merged in between, the job fails and pushes nothing. A mirror tag that is there for the same release commit is green, one for another commit is red; a tag is never moved.
检查令牌（什么也不发布） / Check the token (publishes nothing): `gh workflow run publish-registries.yml -f mirror_check=true`.

```sh
gh workflow run publish-registries.yml -f tag=X.Y.Z
```

发布前在最终提交上手动运行一次 CI：只有手动运行会在 x86_64 模拟器上跑 Android 的联网 HTTP/3 测试；把提交与结果记在任务日志里。
Before each release run CI by hand on the final commit: only a manual run does the live HTTP/3 test of Android, on the
x86_64 emulator. Record the commit and the result in the task log.

```sh
gh workflow run ci.yml --ref <branch>
```

鸿蒙 libcurl 引擎的 HAR（`CYL_RELEASE_CURL_HAR=1`）在 arm64 真机上运行过之前不附到发布里。
The HarmonyOS libcurl engine HAR (`CYL_RELEASE_CURL_HAR=1`) is not attached to a release before it has run on a real arm64 phone.

## 包名 / Package names

按仓库所有者 2026-12-08 的统一命名规则：以仓库名的 kebab / snake 形式为基名；改回短名需所有者说明。
The owner's naming rule of 2026-12-08: the base is the repository name in kebab or snake case.

| Registry | Name |
|:---|:---|
| SwiftPM | products `CYLNetworkEngine`, `CYLCurl`, `CYLCURLNetworking`, `Cronet`, `CYLCronet`, `CYLLocalProxy` (`Package.swift`) |
| pub.dev | `cyl_curl_networking` |
| npm | `cyl-curl-networking-react-native`, `cyl-curl-networking-miniprogram` |
| ohpm | `cyl-curl-networking` (`packages/harmonyos/cyl_cronet`), `cyl-curl-networking-engine-curl` (`packages/harmonyos/cyl_curl`, the engine HAR) |
| Maven | `io.github.chenyilong:` `cyl-curl-networking-cronet`, `cyl-curl-networking-local-proxy`, `cyl-curl-networking`, `cyl-curl-networking-engine-curl`, `cyl-curl-networking-engine-cronet` (the five of `scripts/release/central.sh`) |

代码内的类名、Kotlin 包名、仓库目录不随包名改。 / Class names, Kotlin packages and folders keep their names.

发布到仓库 / Publishing to registries, from the release tag:

```sh
(cd packages/flutter/cyl_cronet && flutter pub publish --dry-run && flutter pub publish)
npm publish <release asset .tgz> --access public    # 先 npm login / after npm login
ohpm publish cyl-curl-networking-X.Y.Z.har          # 目前不发布 / not for now; 需 ohpm publish_id 与密钥 / needs ohpm's publish_id and key
ohpm publish cyl-curl-networking-engine-curl-X.Y.Z.har   # 之后发布（依赖上一个同版本）/ after it: it depends on the same version of the first
                                                           # 仅当 GitHub 发布时设置了 CYL_RELEASE_CURL_HAR=1，发布产物里才有此文件 / the release has this file only if it was published with CYL_RELEASE_CURL_HAR=1
scripts/release/central.sh X.Y.Z                    # 需 Central 令牌和 GPG 密码 / Central token and GPG passphrase
```
