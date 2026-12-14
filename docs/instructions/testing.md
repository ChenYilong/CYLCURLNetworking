# Testing (tag: `testing`)

- There is no CI workflow in this repository; verification is local ([`docs/Test-Handoff.md`](../Test-Handoff.md)).
- Before pushing a code change: build the demo target for simulator and device, and run the tests.
- Today the demo does not build ([`docs/Issues.md`](../Issues.md)), so say plainly that nothing was verified.
- Tests must not depend on live third-party hosts or fixed sleeps; the existing `testExample` does both.
