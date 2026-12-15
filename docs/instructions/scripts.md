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
| `verify-ios/run.sh` | Cronet IP direct connection, the CYLCURLNetworking API with its SNI headers and local proxy on a simulator; 8 parser tests; Objective-C names | `ios/` or `Package.swift` changed; a new Cronet iOS build; CI for iOS | `<simulator UDID>` | Add assertions to `VerifyTests.swift`, `VerifySessionTests.swift` or `VerifyObjCTests.m` |
| `verify-ios/server.py` | Local TLS server: answers `A:<body length>` on 127.0.0.1, `B:…` on ::1, logs every SNI; routes for JSON, echo, cookies, gzip, 404, 503, slow; logs `LEAK` if a `resolve` / `connectTo` header arrives. Used by the other `run.sh` files | A check needs another response | `<port> <cert> <key> <log file>` | `do_GET` handles all methods; a path containing `close` closes the connection |
| `verify-ios/make-cert.sh` | Test root and server certificate in the current folder | A new test host name | none | Add the name to `subjectAltName` |
| `verify-android/run.sh` | Unit tests, then Cronet and the WebView proxy on an emulator | `android/` or `Binaries/android` changed; CI for Android | `<emulator serial>`; env `ANDROID_HOME`, `JAVA_HOME` (17), `GRADLE` (8.14) | Edit `CronetVerifyTest.kt`, `ProxyVerifyTest.kt` |
| `verify-flutter/run.sh` | Flutter plugin in a new app on a simulator | `packages/flutter` or the iOS wrapper changed | `<simulator UDID>`; env `FLUTTER` | Edit `verify_test.dart`; drop the SDK-constraint `sed` once the local Dart is 3.14.3 or newer |
| `verify-react-native/run.sh` | React Native module in a new app (current React Native) on a simulator | `packages/react-native` or the iOS wrapper changed | `<simulator UDID>`; needs Node, CocoaPods, npm access | Edit `App.tsx` and the expected `rn-result-…` path at the end of `run.sh` |
| `verify-react-native/add_cronet_to_app.rb` | Add the `Cronet` product to an app target so it is embedded | A React Native app stops at launch with `Library not loaded: @rpath/Cronet.framework` | `<App.xcodeproj> <Git URL> [branch]` | Needs the `xcodeproj` gem that comes with CocoaPods |
| `verify-harmonyos/run.sh` | Compile and package the HarmonyOS HAR | `packages/harmonyos` changed; a new DevEco Studio | env `DEVECO` (its `Contents` folder) | SDK versions are in the generated `build-profile.json5` |
| `cronet-ios/list_versions.py` | List the Cronet iOS builds in Google's public bucket with their upload dates | "Is our Cronet the newest?"; before upgrading | `--platform ios\|android`, `--last N` | `REQUIRED` names the folder that proves a build has binaries |
| `cronet-ios/package_prebuilt.py` | Repackage one Google build (M108 or older) into XCFrameworks | Only to redo the old 107 artifacts | `--version`, `--out`, `--with-dsym` | Slices are listed in `VARIANTS` and `build_xcframework` |
| `cronet-ios/build_from_source.sh` | Compile Cronet for iOS from the naiveproxy source and package `Cronet.xcframework` | Upgrading or rebuilding the iOS binary ([cronet-ios.md](../cronet-ios.md)) | `<work dir> [device\|sim-arm64\|sim-x64\|package]`; env `NAIVE_REF`, `IOS_TARGET` | GN arguments are in the loop at the end; needs about 15 GB, run outside the vault |
