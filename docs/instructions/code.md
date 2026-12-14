# Code rules (tag: `code`)

- Where each code base lives: [`AGENTS.md`](../../AGENTS.md), "Before touching code". New work goes into Cronet.
- The rules below about prefixes and vendored files cover the legacy libcurl layer and `Binaries/`.
- Existing prefixes: `CYL` (public), `LC` (curl layer), `ALN` (constants, logger, extensions), `AV` (cache, AFNetworking).
  Keep the prefix of the file you edit; new public symbols use `CYL`.
- Fix bugs in the library, never only in the demo.
- No new hard-coded hosts, account IDs, keys or certificates.
- Do not modify the vendored binaries (`libcurl.a`, `*.framework`) or curl headers by hand.
