# Release / 发布

合并、打标签、发布由仓库所有者决定。 / Merging, tagging and publishing are
the owner's decisions.

Cronet 层：Android 的 `cylcronet`、`cyllocalproxy` 0.1.0 在 `Binaries/android/maven`；iOS 通过 SPM 按分支引用；没有 git tag。
Cronet: Android 0.1.0 artifacts are in `Binaries/android/maven`; iOS is taken by branch through SPM; there is no git tag.

**旧 libcurl 层不可发布。 / The legacy libcurl layer is not releasable.**

旧层发布前 / Before releasing the legacy layer:

1. 编译和测试通过（[Test-Handoff.md](Test-Handoff.md)）。 / Build and tests pass.
2. 添加 `LICENSE`，并确认第三方二进制可分发。 / Add a license; check the vendored binaries.
3. 移除写死的账号 ID 和基地址（[Issues.md](Issues.md) D3、D6）。 / Remove hard-coded IDs and base URL.
4. 更新 [CHANGELOG.md](../CHANGELOG.md)。 / Update the changelog.
