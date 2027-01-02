# Testing (tag: `testing`)

- `.github/workflows/ci.yml` runs on pull requests that are not drafts: scripts, Android unit tests, Android emulator tests (API 34 x86_64 and API 30 x86, KVM) and iOS (`verify-ios/link.sh` for a device and the x86_64 simulator, `verify-bridges/pin.sh`, then `unit.sh`, `run.sh` on a macOS simulator); They also lint with SwiftLint, the Clang static analyzer (Objective-C), detekt, ESLint and `flutter analyze`. SonarCloud analyzes them too, except the sources listed in [Lint.md](../Lint.md). HarmonyOS compile and device tests, real devices and the Cronet verification of other platforms are local.
- Before pushing a code change, run the tests of the platform you changed and say what could not be run
  ([`docs/Test-Handoff.md`](../Test-Handoff.md)).
- The demo app is built and run by `scripts/verify-ios/run.sh`.
- Tests must not depend on live third-party hosts or fixed sleeps.
