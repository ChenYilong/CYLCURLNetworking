# Release / 发布

合并、打标签、发布由仓库所有者决定。 / Merging, tagging and publishing are the owner's decisions.

最新版本 / Newest version: https://github.com/ChenYilong/CYLCURLNetworking/releases/latest

```sh
scripts/release/run.sh prepare X.Y.Z        # 写版本号、生成 Android AAR / bump manifests, build the AARs
# 写 CHANGELOG 的 "## X.Y.Z"，跑 verify 脚本，合并到 master / changelog, verify, merge
scripts/release/run.sh publish X.Y.Z --yes  # 打 tag、建 GitHub Release / tag and release
```

标签不能移动：出错就发下一个版本。npm、pub.dev、ohpm、Maven Central 尚未发布。
A tag never moves; release a newer version instead. Nothing is on npm, pub.dev, ohpm or Maven Central.

**旧 libcurl 层不可发布。 / The legacy libcurl layer is not releasable.**

旧层发布前 / Before releasing the legacy layer:

1. 编译和测试通过（[Test-Handoff.md](Test-Handoff.md)）。 / Build and tests pass.
2. 添加 `LICENSE`，并确认第三方二进制可分发。 / Add a license; check the vendored binaries.
3. 移除写死的账号 ID 和基地址（[Issues.md](Issues.md) D3、D6）。 / Remove hard-coded IDs and base URL.
4. 更新 [CHANGELOG.md](../CHANGELOG.md)。 / Update the changelog.
