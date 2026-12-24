# CI and CD (tag: `ci-cd`)

**Read this file in full before any CI or CD operation** (a local CI dry run, waiting for checks, a release, a mirror sync). English only. `publish-registries.yml` publishes a release; `ci.yml` runs on every pull request, and on a push to `master` only the `android` job (it writes the Gradle cache, see below). Linux: shellcheck and compile of `scripts/`, the version-floor script, the one-version check (`bump.py --check`), HarmonyOS `verify-harmonyos/host-check.sh`, the Android unit tests (`:cylnetworking`, `:cyllocalproxy` with its release build and lint, and `:cylnetworking-curl` through `verify-android/curl-host.sh`), and `verify-android/run.sh` on an x86_64 and an x86 emulator (KVM). macOS: `verify-ios/link.sh` (device and x86_64 simulator link), then `verify-ios/unit.sh` and `verify-ios/run.sh` on a simulator of the runner's newest iOS runtime, against local servers only. HarmonyOS compile and device tests stay local: DevEco Studio is a manual download and its emulator needs a desktop session. SonarCloud analyzes pull requests.

When a task needs build or test results, use these in order; GitHub CI is the last choice (owner, 2026-12-01):

1. **Build on this machine** (see [`macos.md`](macos.md) and [`testing.md`](testing.md)); record OS and tool versions.
2. **Ask a related session** for what cannot be built here, with the exact commit SHA: iOS to a session whose name
   begins with `mac`, other platforms to one beginning with `win`. A peer's result is evidence, never an approval.
3. **Wait for remote results** (SonarCloud, or a workflow once one exists) only when nothing above can replace them.

- **Gradle cache of the Android jobs.** `setup-gradle` writes its cache only from the default branch, and a pull request can read only its own branch and the default branch. Before 2026-12-24 `ci.yml` ran only on pull requests, so the repository had no saved cache and every job loaded Gradle and all libraries from the network (the `android-emulator (30, x86)` job of #32 failed with a bare `BUILD FAILED` after 3 minutes, most likely a library that could not be loaded; the log did not say, see below). Now the `android` job also runs on a push to `master` and, there only, runs `verify-android/load-dependencies.sh`, so the cache holds the emulator tests' libraries too. The cache key is `Linux | <job id>[<matrix hash>] | <sha>`, with restore keys for the same job, then for the same OS: the `android` job reads its own entry, and `android-emulator (34, x86_64)` and `(30, x86)` have no entry of their own on master (they do not run there), so they read the newest Linux entry, the `android` job's. The `scripts` and `ios` jobs do not use Gradle. The first cache exists after the first push to `master` that follows this change.
- **Libraries may be loaded again, tests may not.** The emulator job loads the libraries in a step of its own (`verify-android/load-dependencies.sh` = `run.sh --load-only`: it compiles the unit tests and the instrumented tests, resolves the unified test platform libraries that `connectedDebugAndroidTest` needs, and starts no test task) before the emulator starts. It tries up to 3 times, and only when Gradle's own `What went wrong` text names a download problem. `run.sh` runs once and reuses the folder and the build output of the load step (`CYL_VERIFY_WORK`), so it does not compile again. When Gradle fails, `run.sh` and `curl-host.sh` print the `What went wrong` text (`verify-android/gradle-failure.sh`), so the cause is in the log.
- **The `ios` job runs on `macos-26-intel`** (GitHub had no free arm64 Mac for this repository on 2026-12-24), so CI tests the x86_64 simulator slice only; the arm64 slice is tested on the maintainer's Mac, and `macos-latest` can come back when arm64 Macs are available.
- **Two iOS checks are done by hand, not in CI (decided 2026-12-24, the owner may change it).**
  1. Thread Sanitizer: before pushing a change under `ios/Sources`, run `scripts/verify-ios/unit.sh "$UDID" -enableThreadSanitizer YES` and read its `WARNING: ThreadSanitizer` lines (none is accepted). Suggestion if the owner wants it in CI: a second `unit.sh` step in the `ios` job only when `ios/Sources/**` changed; it runs the unit tests again (113 on 2026-12-24), so it adds the duration of one `unit.sh` run on a runner that is already hard to get, which is why it is not added now.
  2. The committed `Binaries/ios/libcurl-HTTP2.xcframework` comes from `scripts/build-libcurl.sh`: before a release, run `scripts/build-libcurl.sh <empty work dir>` on a Mac and compare the member lists (`ar -t` of each slice's `libcurl.a`) with the committed ones. Suggestion for CI: a manual (`workflow_dispatch`) job that does the same; it builds curl and nghttp2 for every slice, which is slow (not timed), so it would not run on a pull request.
- **The iOS bridges (React Native, Flutter) are built by hand, not in CI (decided 2026-12-24, the owner may change it; RN-CI-IOS stays open).** A compile of both bridges is not cheap: `verify-react-native/run.sh` and `verify-flutter/run.sh` each create a new app (`npm install`, `flutter create`) and build it with Xcode, once per engine, so four app builds. On the maintainer's Mac a React Native run took 7 to 12 minutes while the Mac was very loaded, and a Flutter run 1 to 3 minutes once it was not (a first run also loads npm or pub packages; not timed on a runner; the `ios` job is on `macos-26-intel` and already runs `link.sh`, `unit.sh` and `run.sh`). That is more than a pull request should wait for. Suggestion if the owner wants it: (1) add `scripts/verify-bridges/pin.sh` as a step of the `ios` job; it needs no Xcode build, only `swift package resolve` of the four manifests and a clone from GitHub, about 1 minute (measured once on the maintainer's Mac); it catches a pin to a commit without `CYLBridgeClient`. (2) A separate job, only when `packages/react-native/**`, `packages/flutter/**` or `ios/Sources/CYLBridgeClient/**` changed (a `paths` filter, or `workflow_dispatch`), that runs the two `run.sh` files on one engine each. Until then run both scripts on both engines before pushing such a change; `MODE=reload` and `MODE=restart` (see [scripts.md](scripts.md)) are local checks too.
- **Local CI dry run on a simulator (iOS).** Prefer `simslim` from the MobAI tap, for simulator debugging and screenshots:
  1. Install it once with the native Homebrew on Apple silicon: `/opt/homebrew/bin/brew install mobai-app/tap/simslim`
     (it needs the tap trusted: `brew trust --formula mobai-app/tap/simslim`; the `brew` in `/usr/local` runs under Rosetta and
     refuses it). If it is already installed, do not reinstall.
  2. Create your own simulator, slim only that one with `simslim on <udid>`, and run the dry run on it
     (`scripts/verify-ios/run.sh <udid>`). `simslim` slims simulators; it takes no screenshots, so use
     `xcrun simctl io <udid> screenshot <file>` for them. Never slim or shut down a simulator you did not create.
  3. If `simslim` cannot be installed, say why and fall back to `xcrun simctl` on your own simulator.
- Query pull request and check status through the GitHub MCP, not unauthenticated `curl`. An answer without the expected
  field is UNKNOWN, never "green".
- Never add a skip marker to a commit message.
- **Release version floor.** A release version must be greater than or equal to `s.version` in
  `CYLTabBarController.podspec` on the `master` branch of `ChenYilong/CYLTabBarController` (line 3 today; for example
  `1.101.2` means the next release is `1.101.2` or higher). One version covers every platform (iOS, Android, HarmonyOS,
  mini program, Flutter, React Native) because `scripts/release/bump.py` writes it everywhere. Before releasing, read that
  line; `run.sh prepare`, `run.sh publish` and the first job of `publish-registries.yml` run
  `scripts/release/check-version-floor.py <version>` and fail below it, also when the page cannot be read. Change the
  rule only when the owner says so.
- **One version everywhere (owner, 2026-12-17).** The code repository, the source mirror `CYLCURLNetworking-Swift`, and
  the skills and plugin in both carry the same version, and the floor above applies to it:
  - `.claude-plugin/plugin.json` `version` and the version lines in `skills/cylcurlnetworking/SKILL.md` are written
    by `bump.py` (a release) and checked by `run.sh publish`.
  - When a skill changes, its version line and `plugin.json` must still equal the code version. A new number comes
    from `run.sh prepare <version>`, not from a hand edit.
  - iOS (source mirror): every `scripts/sync-spm-mirror.sh` run refuses a source where the three differ, and a mirror
    tag needs the same release tag on the copied commit.
- Merging, tags, releases and publishing stay with the owner.
