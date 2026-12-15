# Testing (tag: `testing`)

- There is no CI workflow in this repository (SonarCloud analyzes pull requests); verification is local.
- Before pushing a code change, run the tests of the platform you changed and say what could not be run
  ([`docs/Test-Handoff.md`](../Test-Handoff.md)).
- The demo app is built and run by `scripts/verify-ios/run.sh`.
- Tests must not depend on live third-party hosts or fixed sleeps.
