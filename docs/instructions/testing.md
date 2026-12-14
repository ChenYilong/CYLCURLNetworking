# Testing (tag: `testing`)

- There is no CI workflow in this repository (SonarCloud analyzes pull requests); verification is local.
- Before pushing a code change, run the tests of the platform you changed and say what could not be run
  ([`docs/Test-Handoff.md`](../Test-Handoff.md)).
- The legacy demo does not build ([`docs/Issues.md`](../Issues.md)).
- Tests must not depend on live third-party hosts or fixed sleeps; the existing `testExample` does both.
