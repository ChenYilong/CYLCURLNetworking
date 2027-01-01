> Commit read: ab4ca52. Date: 2026-12-17. Status: unverified (AI-generated; not reviewed by the maintainer).

# Notes: scripts, CI, instructions, release and project docs

Evidence labels are given per section. Nothing was reproduced: no script, build or test was run.

## 1. Area overview

Evidence: checked-in-source.

This area is everything that is not library code: the shell/Python/Kotlin/Swift verification harnesses in `scripts/`, the release tooling, the one GitHub workflow, the agent rules in `docs/instructions/`, and the top-level docs (README, CHANGELOG, Release, Test-Handoff, feasibility). There is **no build or test CI**; verification is local (`docs/instructions/testing.md`, `ci-cd.md`). The single workflow checks the release version floor, then publishes an already-released tag to npm and Maven Central.

Common pattern of every `verify-*/run.sh`: copy the repo into a fresh `/tmp/cylverify.*` folder (excluding `._*`, `.git`, build output), inject test sources, generate a throwaway test CA (`verify-ios/make-cert.sh`), start `verify-ios/server.py` on port 18443, run the platform tests, print a server-log summary and the work folder, exit non-zero on failure. Test hosts: `api.cyl.test`, `proxy.cyl.test`, `nomap.cyl.test` (all in the leaf certificate), `wrong.cyl.test` (mapped but NOT in the certificate, to prove the name check).

Skipped: `Binaries/` (prebuilt xcframeworks, `libcylcurl.so`, Maven repository), `third-party-licenses/` (verbatim licenses), `cacert.pem` (vendored CA bundle), `gradle.lockfile` files (generated), `docs/assets/` (image), `docs/instructions/learn-codebase/notes/` (readers' output). Every other file under `scripts/`, `.github/`, `docs/` and `README.md`, `CHANGELOG.md`, `AGENTS.md` was read in full.
New since 5d34ac7 in this area: `build-libcurl.sh`, `build-libcurl-android.sh`, `release/check-version-floor.py`, `verify-android/{CronetEngineVerifyTest.kt,CurlEngineVerifyTest.kt,curl-host.sh}`, `docs/Network-Engine*.md`.

## 2. File-by-file map

Evidence: checked-in-source (script behaviour read from source; documented run results are read-only).

### scripts/ (top level)
- `scripts/sync-spm-mirror.sh [branch]`: from `origin/<branch>` (`git archive`) copies `Package.swift`, `LICENSE`, `ios/Sources`, `ios/Tests`, `Binaries/ios`, `third-party-licenses` (listed unconditionally) plus `skills/` and `.claude-plugin/` when present, into the same branch of the mirror `CYLCURLNetworking-Swift`; deletes everything else there except `.git`; writes the mirror README from the template (`@SHA@`, `@BRANCH@`); never force-pushes. Env: `CYL_MIRROR_URL`, `CYL_MIRROR_TOKEN` (header, not URL), `CYL_MIRROR_TAG` (any existing tag is an error).
- `scripts/build-libcurl.sh <work dir>`: macOS. Pinned curl 8.24.0 and nghttp2 1.71.0 commits plus the local `scripts/libcurl-sectransp.patch`, iOS 15, slices device arm64 and simulator arm64/x86_64; fails without https or with local paths; replaces `Binaries/ios/libcurl-HTTP2.xcframework`. No HTTP/3.
- `scripts/build-libcurl-android.sh <work dir>`: needs `ANDROID_NDK_HOME` (r27+), cmake, make, perl. curl 8.24.0, OpenSSL 3.5.10, nghttp2, and, with the default `HTTP3=1`, ngtcp2 1.27.0 and nghttp3 (HTTP/3, pinned commits), NDK zlib; API 24; ABIs arm64-v8a, armeabi-v7a, x86_64, x86; one `libcylcurl.so` with hidden static deps and 16 KB pages; fails without TLS or HTTP/2 or with local paths; replaces `Binaries/android/libcurl`.
- `scripts/spm-mirror-README.md`: front page template of the mirror (SPM snippet, plugin install, update commands). States iOS 15+, Swift tools 5.6+, `CYLLocalProxy` iOS 17.

### scripts/cronet-ios/
- `list_versions.py [--platform ios|android] [--last N]`: lists versions in the public `chromium-cronet` GCS bucket with upload dates (version number alone does not give recency); retries 6 times; a version counts only if `Release-iphoneos` (ios) or `api` (android) has files.
- `package_prebuilt.py [--version 107.0.5304.114] [--out out] [--with-dsym]`: downloads Google's M107 iOS builds, thins and re-merges simulator slices with `lipo`/`llvm-lipo`, writes `Cronet.xcframework.zip`, `Cronet-Static.xcframework.zip`, `checksums.txt` (SHA-256, deterministic zip timestamps). `inside()` refuses paths outside the cwd. Legacy: only for the old 107 artifacts.
- `build_from_source.sh <work dir> [device|sim-arm64|sim-x64|package ...]`: builds Cronet iOS from `SagerNet/naiveproxy` pinned to a commit (default `7078e4c...`, Chromium 154.0.8037.49; override `NAIVE_REF`), deployment target `IOS_TARGET` (default 15.0). Downloads ninja 1.13.1 with a SHA-256 check, runs `get-clang.sh`, patches `base/features.cc` with `sed` (upstream link defect: `MessagePumpKqueue::InitializeFeatures` on iOS) and aborts if the patch pattern no longer matches, runs `gn gen` + `ninja cronet_static` per slice, then `package`: links each static slice into a dylib exporting only `_Cronet_*`, lipo-merges simulator slices, builds frameworks (headers, module map, Info.plist, aggregated third_party licenses) and `xcodebuild -create-xcframework`. Output `<work>/out/Cronet.xcframework`. macOS-only (`sed -i ''`, `xcrun`, `plutil`).

### scripts/release/
- `run.sh prepare <X.Y.Z>`: first runs `check-version-floor.py` (also for `publish`); needs `JAVA_HOME`, `ANDROID_HOME` (NDK 27.2.12479018), `GRADLE`; refuses if the `cyl-curl-networking-cronet` version folder exists; runs `bump.py`; builds in a `/tmp/cylrelease.*` copy and publishes five modules (`cylcronet`, `cyllocalproxy`, `cylnetworking`, `-curl`, `-cronet`) into `Binaries/`; checks `<release>` for all five and the two permissions in the cronet AAR.
- `run.sh publish <X.Y.Z> [--yes]`: must be on clean `master` equal to `origin/master`, tag absent, RN `package.json` has the version, AAR exists, CHANGELOG has a `## X.Y.Z` section (extracted with awk as release notes); `npm pack` of `packages/react-native` and `packages/miniprogram` from copies; runs `verify-harmonyos/run.sh` and takes the HAR from its "work folder:" line; dry run unless the third argument is exactly `--yes`; then annotated tag, push of the tag to a hard-coded GitHub URL, `gh release create ... --verify-tag`.
- `bump.py <version>`: `RULES` (15 required patterns, now including the three new Android modules) fail when nothing matches; `PINS` (10, optional) rewrite pinned forms, `-engine-curl` / `-engine-cronet` coordinates included, in the skill files, `skills/README.md`, `README.md` and six `docs/` files.
- `check-version-floor.py <x.y.z>`: the version must be >= `s.version` of CYLTabBarController `master` podspec (first 20 lines); fails closed; `CYL_FLOOR_PODSPEC_URL` overrides for tests. `docs/Release.md` says the floor is 1.101.2 today, so 0.3.0 is below it (read-only; page not fetched).
- `central.sh <version> [--bundle-only]`: bundles five artifacts (aar, pom, module, sources, javadoc, md5/sha1) from the local Maven folder, GPG-signs, uploads as `USER_MANAGED` (token through `curl -K -`); publish by hand on the portal.

### scripts/verify-ios/
- `run.sh <UDID>`: copies repo, appends two test targets to the copy's `Package.swift` (`CYLVerifyObjCTests`, `CYLVerifyTests`), makes certs, installs the CA in the simulator keychain, starts server, `xcodebuild test -scheme CYLCURLNetworking-Package`, then rewrites the demo project's remote package reference to a local one (in the copy), builds and launches the demo with `-url ... -resolve ...` and waits for `CYLDEMO HTTP 200`. Final asserts on server log: demo request arrived, `sni=wrong.cyl.test` seen, default UA `Cronet/154`, no `LEAK`.
- `make-cert.sh`: 30-day root and leaf (SAN: api/proxy/nomap.cyl.test, localhost, IP 10.0.2.2 and 127.0.0.1) and an expired leaf (`expired.pem`) in the current folder; env `CYL_ROOT_CN` sets the root's name.
- `server.py <port> <cert> <key> <log>`: TLS servers on 127.0.0.1 ("A") and ::1 ("B"); answers `A:<len>`; routes `/json /digest /multipart /get-cookie /redirect /h2login /login /status503 /status404 /big /gzip /set-cookie /lower /slow`; `close` in path sends `Connection: close`; logs SNI and `LEAK` if a `resolve`/`connectTo` header reaches the server. Request body is never echoed.
- `VerifyTests.swift` (class `CYLCronetVerifyTests`): before-start error, `hostResolverRules(for:)` formatting and invalid-char rejection, start with mappings, POST, redirect + final URL, cert name check (-1202), unmapped host (-1003), engine version prefix `154.`, runtime remap to IPv6, cancel, 1 MB body, 40 parallel requests while remapping; `testProxyWithWKWebView` for `CYLLocalProxy`. `run.sh` uses the default trait, so the scheme also runs `CYLCurlTests` (live example.com / httpbin.org, per `Package.swift`); no script exercises the `Cronet` trait.
- `VerifySessionTests.swift`: `CYLSessionVerifyTests` (Alamofire-style API: decode, `URLRequestConvertible`, JSON/form/upload/multipart bodies, download, validation/redirect/gzip, retry/adapter, cookies including 302 login and lower-case HTTP/2 `set-cookie`, wrapper task cancel, timeout, SNI headers `resolve`/`connectTo` incl. string form and invalid value -> `NSURLErrorBadURL`, cert name check with `chromiumErrorCode -200`) and `CYLAutoStartVerifyTests` (request before `start` auto-starts defaults; later `start(options:)` mappings must apply).
- `VerifyObjCTests.m`: Objective-C names (`CYLCronetOptions`, `hostResolverRulesForMappings:`, `errorDomain`, selectors). One of the three allowed Objective-C files (code.md).

### scripts/verify-android, verify-flutter, verify-react-native, verify-harmonyos
- `verify-android/run.sh <serial>`: needs `ANDROID_HOME`, `JAVA_HOME`, `GRADLE`; injects `androidTest` sources into four modules (test CA in a network security config, runner deps, `targetSdk = 35`, dependency locking deactivated), runs `testDebugUnitTest connectedDebugAndroidTest` with `serverIp=10.0.2.2`. `CronetVerifyTest.kt`: mappings, POST, redirect, certificate and unmapped-host errors, remap. `ProxyVerifyTest.kt`: WebView through `CYLLocalProxy`. `CurlEngineVerifyTest.kt`: `CYLCurlEngine(ca)` gets `A:0` from `https://10.0.2.2`, the default engine refuses the test root (message contains "certificate"). `CronetEngineVerifyTest.kt`: `CYLCronet.start` with a mapping, then `CYLCronetEngine`.
- `verify-android/curl-host.sh`: compiles `cyl_curl_jni.c` against the host libcurl (macOS: falls back to `-lcurl` when `curl-config` prints placeholders) and runs `:cylnetworking-curl:testDebugUnitTest -PcylCurlHostLib=...`. Without that property the request tests are skipped. Not a test of the Android binary.
- `verify-flutter/run.sh <UDID>` (+ `verify_test.dart`): rewrites the plugin's iOS `Package.swift` dependency to a local path in the copy, `flutter create` a throwaway app, enables Swift Package Manager, runs an integration test (not_started error, POST `A:0`, remap to ::1 gives `B:0`).
- `verify-react-native/run.sh <UDID>` (+ `App.tsx`): builds a git repo from the copy, rewrites the RN iOS `Package.swift` dependency to `file://`, `npx @react-native-community/cli@latest init`, `npm pack` the module, `react-native spm add --deintegrate`, Release build, launches app; the app reports by requesting `/rn-result-<steps>-close`; passes when the server log contains `rn-result-not_started_200_QToy_Qjow-close` (base64 of `A:2` and `B:0`).
- `verify-harmonyos/run.sh`: builds a throwaway DevEco project around `packages/harmonyos/cyl_cronet` (compatibleSdk 5.1.0(18), target 6.0.1(21)) and runs `hvigorw assembleHar`; compile only; prints "work folder:".

### .github/
- `.github/workflows/publish-registries.yml`: `workflow_dispatch` with input `tag`; `contents: read`. Job `version-floor` runs the floor check first; `npm` and `maven-central` need it and run in environment `release`. `npm` publishes the release `*.tgz` assets not yet on npm; `maven-central` skips when the `cyl-curl-networking-cronet` version folder is on Central, else imports the key and runs `central.sh`.

### docs/instructions/ (tags in AGENTS.md)
`behavioral.md` (4 guidelines, read first), `task-workflow.md` (TODO in `docs/task-log.md`, rubric 100/60), `documentation.md` (bilingual; index row in docs/README; images go to the separate image repo; pre-commit grep), `code.md` (Swift/SPM only; 3 permitted Objective-C/bridging files), `macos.md` (build from APFS copy under `/tmp/xpr`, new derived data, own simulator), `testing.md`, `ci-cd.md` (order: local, related session, remote last; GitHub MCP not curl), `scripts.md` (catalog, keep-or-delete rule, no personal data in scripts), `git.md` (commitizen + author line, `touch .git/NO_AUTO_SYNC`, branch policy, owner owns merge/tag/release), `docs-lookup.md`, `reply-greeting.md`.

### Top-level docs
`docs/README.md` index; `docs/Release.md` release steps, GitHub Actions use, package-name table, registry publish commands; `docs/Test-Handoff.md` commands + dated record (2026-12-15); `docs/cross-platform-feasibility.md` (Chinese) feasibility table, unified API, repo layout, verification log, risks; `README.md` platform table and install snippets; `CHANGELOG.md` (0.2.0, 0.3.0 breaking renames; "Unreleased" lists the Android client only); `skills/README.md`, `skills/cylcurlnetworking/SKILL.md` (not owned).

- `docs/Network-Engines.md`: the iOS engine switch by trait, origin and licenses (EMASCurl), Swift port, open items. `docs/Network-Engine-Protocols.md`: protocol layer, 21-row coverage table per engine, verification record. `docs/Network-Engines-Android.md`: the OkHttp-style client, engine comparison, behaviour, libcurl binary, verification.
- `docs/task-log.md`: task entries with prompts, rubrics and status. `docs/chromium-cronet-research.md`, `docs/webview-local-server-research.md`, `docs/cronet-ios-cylwebviewcontroller-validation.md`: dated research (parts superseded, as their own notes say). `docs/cronet-ios.md`, `docs/cyllocalproxy.md`: binary and proxy usage. `docs/Usage-*.md`, `Cross-Platform-API.md`, `Lifecycle-Callbacks.md`: per-platform usage and API map.

## 3. Data / control flow

Evidence: checked-in-source.

- Release: version-floor check, then `run.sh prepare` (bump.py + Maven publish into `Binaries/`) -> review/CHANGELOG/verify scripts/merge -> `run.sh publish --yes` (tag, GitHub release with RN tgz, miniprogram tgz, HarmonyOS har) -> manual pub.dev/ohpm; npm + Maven Central either manual or via `publish-registries.yml` (npm reads the release's tgz assets) -> Central portal "Publish" by hand. After a merge/release: `sync-spm-mirror.sh`.
- Verification: simulator/emulator test process -> TLS to host-side `server.py` (port 18443) -> server log is the oracle (SNI, Host, UA, LEAK, path-encoded results).
- Android reaches the host at `10.0.2.2`; iOS maps names to 127.0.0.1 / ::1; A vs B responses prove which IP was used.

## 4. Platform requirements (from manifests and scripts)

Evidence: checked-in-source.

`Package.swift` on this tree: swift-tools **6.1** with traits (`libcurl` default, `Cronet`), iOS 15, macOS 10.15 listed but no macOS binary slice; the 0.3.0 tag has no `CYLNetworkEngine` or `CYLCurl`. Android: `cylcronet` and the three `cylnetworking` modules minSdk 24; `cylnetworking-curl` pins NDK 27.2.12479018 and CMake 3.22.1; repo builds with AGP 8.13.2, Kotlin 2.1.21, Java 17; verify scripts want Gradle 8.14. RN verify: Node, npm, CLI `@latest`. HarmonyOS: DevEco Studio. Python scripts are standard library only. `build_from_source.sh`: macOS, about 15 GB (per scripts.md).

## 5. How an integrator uses it

Evidence: checked-in-source (tags and `origin/master` as fetched).

Integrators do not run these scripts. Releases (0.2.0, 0.3.0) give the Cronet packages. The engine switch (`CYLNetworkEngine`, `cylnetworking*`) is in no release: `origin/master` (4135ac9 as fetched in this checkout) has it; SPM by pinned revision, Android by including the modules from a full checkout. The mirror `CYLCURLNetworking-Swift` is an SPM-only consumer view.

## 6. Gotchas

Evidence: checked-in-source.

- `verify-ios` asserts Cronet 154 twice; an upgrade breaks both until edited. SKILL.md names a Cronet 155 library file that `bump.py` does not rewrite.
- XCTest class order matters (`CYLAutoStartVerifyTests` before `CYLCronetVerifyTests` before `CYLSessionVerifyTests`) with one process-wide Cronet.
- iOS verify scripts install a throwaway root CA into the simulator keychain; use your own simulator.
- `sed -i ''` forms are macOS-only; `verify-android/run.sh` uses `sed -i.bak`.
- Release scripts and verify copies go to `/tmp` because exFAT `._*` files break Gradle and Xcode.
- Tags never move. `bump.py` fails on a vanished RULES pattern; PINS silently do nothing.
- Script modes: the git index has all `run.sh`, release and build scripts as 100755.

## 7. Defects and doc/code mismatches (checked-in-source unless said)

Evidence: checked-in-source; none reproduced.

1. `docs/Network-Engines-Android.md:30-32` shows `0.3.0` coordinates for three artifacts that are not in `Binaries/android/maven` (the note at line 35 says not published).
2. `docs/Network-Engines-Android.md:72` says errors are `IOException`, but `CYLCronetEngine.kt:41` calls `CYLCronet.engine()`, which throws `IllegalStateException` (`CYLCronet.kt:67`); `CYLHttpClient.kt:130` catches only `IOException` in `enqueue` (read, not reproduced).
3. `CYLHttpClient.kt:18` KDoc shows `CYLCurlEngine(context)`; the constructor takes PEM bytes or nothing.
4. `docs/cross-platform-feasibility.md:12` and `:97` say a React Native iOS app must add `Cronet` to the App target; `:170` says SwiftPM embeds it and that is no longer needed.
5. `docs/instructions/testing.md` forbids tests that depend on live hosts; `CYLCurlTests` sends to example.com and httpbin.org (`Package.swift` comment) and `verify-ios` runs it.
6. Resolved: `scripts/spm-mirror-README.md` line 7 now says Swift tools 6.1+, as `Package.swift:1` does. The guide at the time of this run (its line 350) said 5.6.
7. `CHANGELOG.md` "Unreleased" lists only the Android client: no iOS `CYLNetworkEngine` / `CYLCurl`, no Swift tools 6.1 break.
8. `docs/Release.md:40` and `:44` package table lacks `CYLNetworkEngine`, `CYLCurl` and the three new Maven artifacts.
9. `docs/instructions/scripts.md:29` (verify-android) and `docs/Test-Handoff.md:11` do not mention the NDK and CMake the curl module now needs; `docs/task-log.md` says a run used NDK 28.2 (read-only).
10. `scripts/build-libcurl.sh:4` and `build-libcurl-android.sh:4` say the work dir is emptied; only named subfolders are removed.
11. `docs/SPM-Support.md:15` still asks to fix the removed layer's build blockers; `docs/Observing-and-Debugging.md:5` documents `ALNLogger` from that layer.
12. `scripts/release/bump.py` is mode 100755 without a shebang (it is run through `python3 -I`).
13. `AGENTS.md:39` says "There is no CI"; `docs/instructions/testing.md:3` and `ci-cd.md:3` say SonarCloud analyzes pull requests (consistent only if read as no build or test CI).

Fixed since the previous note: the existing-tag comment of `sync-spm-mirror.sh`, the `docs/README.md` `Usage-iOS.md` row. The worktree also held uncommitted edits by other readers (README.md, mirror README template, skills) that already correct the README "not run" rows.

## 8. Skill edits made (owned: skills/cylcurlnetworking/references/troubleshooting.md)

Evidence: checked-in-source.

Added the section "Switchable engines (master branch only, in no release)". Each row is checked-in-source, none reproduced:
- product missing in releases (`git show 0.3.0:Package.swift`); tools 6.1 (`Package.swift:1`).
- Cronet trait: `unsupported` for a plain `CYLNetworkConfiguration()` (`CYLNetworkEngineProtocol.swift:121,134`); `alreadyStarted` (`CYLCronetEngine.swift:49`, resolver stored after it at 54); send-only requirements (`CYLSendOnlyNetworkEngine.swift`).
- libcurl: 2.5 s connect timeout; resolver skipped with a proxy (`CYLCurlProtocol.swift:1195`).
- Android: artifacts absent; NDK/CMake pins and relative `Binaries` path; PEM instead of user CAs; no host mapping; `IllegalStateException` before `CYLCronet.start`; no Cronet connect timeout.

Earlier rows from the previous run are unchanged.

## 9. HAND-OFFs

Evidence: read-only.

- The previous hand-offs about SKILL.md and `skills/README.md` are with their owners; in this run's worktree SKILL.md, `skills/README.md`, `ios.md` and `android.md` already describe the unreleased engines and pin 4135ac9 (read in the diff).
- HAND-OFF: `bump.py` will not rewrite "in no release" / "not released" wording or the pinned commit at the next release; skills and troubleshooting need a manual edit then.
- HAND-OFF: run report/CHANGES.md entry for this run is not written by this reader; record the troubleshooting.md edit there.

## 10. Leads (read-only, not verified)

- `CYLCurlProtocol.swift:1156` sets the bundled `cacert.pem` only when libcurl supports HTTP/3. From `build-libcurl.sh` (not the binary) the shipped build has none, so the system trust store would apply; `docs/Network-Engines.md:41` does not say this.

- Including the Android modules in another Gradle project with their `lockAllConfigurations()` lockfiles may fail resolution if the app's versions differ.
- A 32-bit x86 install would raise a load error from `CYLCurlNative`, not an `IOException`.
- `docs/Release.md` says pub.dev and npm have 0.3.0 and Maven Central waits for Publish; no registry was queried. No ohpm release.
- SonarCloud has no config file in the repository.
- `publish-registries.yml` checks only the cronet artifact before skipping the whole Central upload, so a partly published version would be skipped.
- Whether the engines were exercised on real devices: documents say no.

Updated 2026-12-24 at `1dd48b1` (after #29 to #31): the libcurl build line now names ngtcp2 and nghttp3 (HTTP/3); the rest was not reread.
