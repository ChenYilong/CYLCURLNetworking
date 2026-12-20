# Testing (tag: `testing`)

- `.github/workflows/ci.yml` runs the Linux checks on pull requests (scripts, Android unit tests); SonarCloud analyzes them too. iOS, Cronet, emulator and HarmonyOS verification is local.
- Before pushing a code change, run the tests of the platform you changed and say what could not be run
  ([`docs/Test-Handoff.md`](../Test-Handoff.md)).
- The demo app is built and run by `scripts/verify-ios/run.sh`.
- Tests must not depend on live third-party hosts or fixed sleeps.
