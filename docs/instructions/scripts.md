# Scripts (tag: `scripts`)

**Read this file in full before running, writing, changing or deleting any script.** English only.

## Rules

1. Every script used for this project lives in [`scripts/`](../../scripts) at the repository root. Do not keep
   project scripts in a temporary folder or type a reusable one inline.
2. Before writing a script, read the catalog below and `ls scripts/*` for one that already does the job. Extend it
   (for example with a parameter) rather than adding a second one.
3. A new or changed script gets its catalog row in the same commit: purpose, when to use it, parameters, how to
   change it.
4. After the task that needed a script, decide: keep or delete. Keep it only when a later task (CI, testing, a version
   upgrade, a release) has a concrete use for it, and write that use in the catalog first. Otherwise delete it.
5. No local paths, user names, e-mail addresses, device identifiers or credentials in a script: the repository is
   public. Take them as arguments or environment variables.

## Catalog

All `run.sh` files copy the repository into a new `/tmp/cylverify.*` folder and print that folder at the end. Delete old
ones with `rm -rf /tmp/cylverify.*` once their logs are no longer needed. The simulator ones install a throwaway test
root certificate: use your own simulator, booted.

| Script | Purpose | Use it when | Parameters | To change it |
|:---|:---|:---|:---|:---|
| `verify-ios/run.sh` | Cronet IP direct connection, the CYLCURLNetworking API with its SNI headers and local proxy on a simulator; 8 parser tests; Objective-C names; builds the demo app and sends one request from it | `ios/` or `Package.swift` changed; a new Cronet iOS build; CI for iOS | `<simulator UDID>` | Add assertions to `VerifyTests.swift`, `VerifySessionTests.swift` or `VerifyObjCTests.m` |
| `verify-ios/server.py` | Local TLS server: answers `A:<body length>` on 127.0.0.1, `B:…` on ::1, logs every SNI; routes for JSON, echo, cookies, gzip, 404, 503, slow; logs `LEAK` if a `resolve` / `connectTo` header arrives. Used by the other `run.sh` files | A check needs another response | `<port> <cert> <key> <log file>` | `do_GET` handles all methods; a path containing `close` closes the connection |
| `verify-ios/make-cert.sh` | Test root and server certificate in the current folder | A new test host name | none | Add the name to `subjectAltName` |
| `verify-android/run.sh` | Unit tests, then Cronet, the WebView proxy and the OkHttp, libcurl and Cronet engines on an emulator | `android/` or `Binaries/android` changed; CI for Android | `<emulator serial>`, or `--compile-only` on a machine without an emulator (builds the unit and instrumented tests, runs the unit tests); env `ANDROID_HOME`, `JAVA_HOME` (17), `GRADLE` (8.14) | Edit `CronetVerifyTest.kt`, `ProxyVerifyTest.kt`, `EngineVerifyCases.kt` (cases shared by the three engines), `OkHttpEngineVerifyTest.kt`, `CurlEngineVerifyTest.kt`, `CronetEngineVerifyTest.kt` |
| `verify-android/curl-host.sh` | Builds the libcurl engine's JNI bridge against this computer's libcurl and runs `:cylnetworking-curl` unit tests with it (no emulator; not the Android binary) | `android/cylnetworking-curl` or `android/cylnetworking` changed | env `ANDROID_HOME`, `JAVA_HOME` (17+), `GRADLE` (8.14); needs a C compiler and libcurl headers (`libcurl4-openssl-dev`); the test host names `*.cyl.test` bypass any `https_proxy` | Edit `CYLCurlEngineTest.kt` |
| `verify-flutter/run.sh` | Flutter plugin in a new app on a simulator | `packages/flutter` or the iOS wrapper changed | `<simulator UDID>`; env `FLUTTER` | Edit `verify_test.dart` |
| `verify-react-native/run.sh` | React Native module in a new app (current React Native) on a simulator | `packages/react-native` or the iOS wrapper changed | `<simulator UDID>`; needs Node, npm access | Edit `App.tsx` and the expected `rn-result-…` path at the end of `run.sh` |
| `verify-harmonyos/run.sh` | Compile and package the HarmonyOS HAR | `packages/harmonyos` changed; a new DevEco Studio | env `DEVECO` (its `Contents` folder) | SDK versions are in the generated `build-profile.json5` |
| `release/run.sh` | `prepare`: write the version everywhere (manifests, iOS pins, skills, `plugin.json`) and publish the Android AARs; `publish`: tag `master` and create the GitHub release with the React Native, mini program and HarmonyOS packages | Releasing a version | `prepare <version>` (env `JAVA_HOME`, `ANDROID_HOME`, `GRADLE`); `publish <version> [--yes]`; `release/bump.py --check <version> [<root>]` only checks that every `RULES` file has the version | A new manifest or pinned form goes into `RULES` / `PINS` of `release/bump.py` |
| `release/check-version-floor.py` | Fail unless a version is >= `s.version` of CYLTabBarController's `master` podspec (fails closed when the page is unreadable) | Called by `release/run.sh` and the first job of `publish-registries.yml`; run it by hand before choosing a version | `<x.y.z>`; env `CYL_FLOOR_PODSPEC_URL` (a `file://` URL for tests) | The address and the line search are at the top of the script |
| `release/central.sh` | Sign the Maven artifacts of a release and upload them to Maven Central (published by hand on the portal) | After `release/run.sh publish` | `<version> [--bundle-only]`; env `MAVEN_CENTRAL_USERNAME`, `MAVEN_CENTRAL_PASSWORD`, optional `SIGNING_PASSWORD`; GPG key. Also run by `publish-registries.yml` | The artifact list is in the loop |
| `sync-spm-mirror.sh` | Copy the Swift package files, `skills/` and `.claude-plugin/` of a pushed branch into `ChenYilong/CYLCURLNetworking-Swift` (replaces everything there except `.git`); never forces a push | After a merge that changes the package, the skill or the plugin; a release ([learn-codebase guide](../learn-codebase/README.md), section 9) | `[<branch>]`; env `CYL_MIRROR_BRANCH` (mirror branch to write when it differs from the source branch), `CYL_MIRROR_URL` (a local bare repository for a dry run), `CYL_MIRROR_TOKEN`, `CYL_MIRROR_TAG` (the source must have the same tag on the copied commit). Every sync requires every `bump.py` `RULES` file (commits from 2026-12-18 on; older ones: only `plugin.json` and the skill), `plugin.json` and the skill to carry the code version | Paths are in `PATHS`; the mirror front page is `spm-mirror-README.md` |
| `build-libcurl.sh` | Build `Binaries/ios/libcurl-HTTP2.xcframework` from curl (plus EMASCurl's Secure Transport patch) and nghttp2 sources; fails if local paths or no TLS | Upgrading or rebuilding libcurl | `<work dir>` (emptied); needs cmake | `CURL_REF`, `NGHTTP2_REF`, `PATCH_URL`, `IOS_MIN` at the top |
| `build-libcurl-android.sh` | Build `Binaries/android/libcurl` (`libcylcurl.so` for arm64-v8a, armeabi-v7a, x86_64, plus headers) from curl, nghttp2 and OpenSSL sources; fails without TLS or HTTP/2, or with local paths | Upgrading or rebuilding the Android libcurl | `<work dir>` (its build folders are emptied); env `ANDROID_NDK_HOME` (r27+); needs cmake, make, perl | `CURL_REF`, `NGHTTP2_REF`, `OPENSSL_REF`, `API`, `ABIS` at the top |
| `cronet-ios/list_versions.py` | List the Cronet iOS builds in Google's public bucket with their upload dates | "Is our Cronet the newest?"; before upgrading | `--platform ios\|android`, `--last N` | `REQUIRED` names the folder that proves a build has binaries |
| `cronet-ios/package_prebuilt.py` | Repackage one Google build (M108 or older) into XCFrameworks | Only to redo the old 107 artifacts | `--version`, `--out`, `--with-dsym` | Slices are listed in `VARIANTS` and `build_xcframework` |
| `cronet-ios/build_from_source.sh` | Compile Cronet for iOS from the naiveproxy source and package `Cronet.xcframework` | Upgrading or rebuilding the iOS binary ([cronet-ios.md](../cronet-ios.md)) | `<work dir> [device\|sim-arm64\|sim-x64\|package]`; env `NAIVE_REF`, `IOS_TARGET` | GN arguments are in the loop at the end; needs about 15 GB, run outside the vault |
