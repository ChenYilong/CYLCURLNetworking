# Release / 发布

合并、打标签、发布由仓库所有者决定。 / Merging, tagging and publishing are the owner's decisions.

最新版本 / Newest version: https://github.com/ChenYilong/CYLCURLNetworking/releases/latest

```sh
scripts/release/run.sh prepare X.Y.Z        # 写版本号、生成 Android AAR / bump manifests, build the AARs
# 写 CHANGELOG 的 "## X.Y.Z"，跑 verify 脚本，合并到 master / changelog, verify, merge
scripts/release/run.sh publish X.Y.Z --yes  # 打 tag、建 GitHub Release / tag and release
```

标签不能移动：出错就发下一个版本。pub.dev 已发布 0.3.0；npm、ohpm、Maven Central 尚未发布。
A tag never moves; release a newer version instead. pub.dev has 0.3.0; nothing is on npm, ohpm or Maven Central yet.

## 包名 / Package names

按仓库所有者 2026-12-08 的统一命名规则：以仓库名的 kebab / snake 形式为基名；改回短名需所有者说明。
The owner's naming rule of 2026-12-08: the base is the repository name in kebab or snake case.

| Registry | Name |
|:---|:---|
| SwiftPM | product `CYLCURLNetworking`, `CYLCronet`, `CYLLocalProxy` |
| pub.dev | `cyl_curl_networking` |
| npm | `cyl-curl-networking-react-native`, `cyl-curl-networking-miniprogram` |
| ohpm | `cyl-curl-networking` |
| Maven | `io.github.chenyilong:cyl-curl-networking-cronet`, `…:cyl-curl-networking-local-proxy` |

代码内的类名、Kotlin 包名、仓库目录不随包名改。 / Class names, Kotlin packages and folders keep their names.

发布到仓库 / Publishing to registries, from the release tag:

```sh
(cd packages/flutter/cyl_cronet && flutter pub publish --dry-run && flutter pub publish)
npm publish <release asset .tgz> --access public    # 先 npm login / after npm login
ohpm publish cyl-curl-networking-X.Y.Z.har          # 需 ohpm publish_id 与密钥 / needs ohpm's publish_id and key
scripts/release/central.sh X.Y.Z                    # 需 Central 令牌和 GPG 密码 / Central token and GPG passphrase
```
