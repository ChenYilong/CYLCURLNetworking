# Release / 发布

**现在不可发布。 / Not releasable yet.** 合并、打标签、发布由仓库所有者决定。 / Merging, tagging and publishing are
the owner's decisions.

没有版本号、标签、podspec、`Package.swift` 或发布脚本。
There is no version, tag, podspec, `Package.swift` or release script.

发布前 / Before a first release:

1. 编译和测试通过（[Test-Handoff.md](Test-Handoff.md)）。 / Build and tests pass.
2. 添加 `LICENSE`，并确认第三方二进制可分发。 / Add a license; check the vendored binaries.
3. 移除写死的账号 ID 和基地址（[Issues.md](Issues.md) D3、D6）。 / Remove hard-coded IDs and base URL.
4. 更新 [CHANGELOG.md](../CHANGELOG.md)。 / Update the changelog.
