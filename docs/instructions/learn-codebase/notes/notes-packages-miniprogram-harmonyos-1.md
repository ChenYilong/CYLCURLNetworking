> Commit read: 5d34ac7. Date: 2026-12-16. Status: unverified (AI-generated; not reviewed by the maintainer).

# Notes: packages/miniprogram and packages/harmonyos

## 1. Area overview
Two small JavaScript/ArkTS wrappers that give the CYLCronet API (`start`, `setHostMappings`, `request`) on platforms where Cronet cannot run. Both are version 0.3.0.
- Mini program (`packages/miniprogram`): plain CommonJS over `wx.request`. No Cronet, no IP direct connection (WeChat resolves DNS; the domain must be on the allow list). It only aligns the API.
- HarmonyOS NEXT (`packages/harmonyos/cyl_cronet`): ArkTS HAR over the system Remote Communication Kit (RCP). IP direct connection uses RCP static DNS rules.

## 2. File-by-file map
Miniprogram:
- packages/miniprogram/index.js: whole implementation. Exports `start`, `setHostMappings`, `request`, `_reset` (test only). Module state: `options` (null until start), `warned`.
- packages/miniprogram/index.d.ts: types `CylCronetOptions`, `CylCronetResponse`; declares `start`, `setHostMappings`, `request`. Does not declare `_reset` or the `code` field on errors.
- packages/miniprogram/package.json: name `cyl-curl-networking-miniprogram`, 0.3.0, `main` index.js, `"miniprogram": "."`, `files` [index.js, index.d.ts], script `test` = `node --test test/index.test.js`, MIT. No dependencies, no engines field.
- packages/miniprogram/test/index.test.js: 4 node:test cases against a mocked global `wx`: not_started rejection; option and response mapping (method upper-cased, enableQuic false, enableHttp2 true, responseType arraybuffer, array header joined, numeric header stringified); `network` rejection with errMsg as message; host-mapping warning only once.

HarmonyOS (all under packages/harmonyos/cyl_cronet/):
- Index.ets: re-exports `CylCronet`, `CylCronetOptions`, `CylCronetRequest`, `CylCronetResponse`.
- src/main/ets/CylCronet.ets: the implementation. Class `CylCronet` with static `start`, `setHostMappings`, `request`, `dnsRules`, private `rebuild`. Imports `rcp` from `@kit.RemoteCommunicationKit`.
- oh-package.json5: name `cyl-curl-networking`, 0.3.0, main Index.ets, no dependencies.
- src/main/module.json5: module `cyl_cronet`, type `har`, deviceTypes default/tablet/2in1, permission `ohos.permission.INTERNET` (no reason/usedScene fields).
- README.md: bilingual status text (see gotchas, it is stale).
Docs read: docs/Usage-HarmonyOS.md, docs/Usage-MiniProgram.md, docs/Cross-Platform-API.md, and the mini program and HarmonyOS parts of docs/cross-platform-feasibility.md (only grep lines).
Skipped: nothing vendored in these two packages (no node_modules, no .har build output present in the tree).

## 3. Data and control flow
Mini program: `start(o)` stores `{enableQuic, enableHttp2}` (each true unless explicitly false), then returns `setHostMappings(o.hostMappings)`, which warns once (console.warn) if the map is non-empty and resolves. `request(url, init)` rejects `not_started` if `options` is null; else calls `wx.request` with upper-cased method (default GET), `header`=init.headers, `data`=init.body, `responseType:'arraybuffer'`, `dataType:'other'`, `enableHttp2`, `enableQuic`. Success resolves `{url (the input URL), status, headers (flattened), body (ArrayBuffer)}`; failure rejects an Error with `code='network'` and message errMsg.
HarmonyOS: `start(options)` stores options and `rebuild()`s: builds an `rcp.SessionConfiguration` with an optional default `user-agent` header and `requestConfiguration.dns.dnsRules` = one rule per host (sorted keys, port 443, single IP), calls `rcp.createSession`, then closes the previous session. `setHostMappings` replaces the map in the stored options object and rebuilds. `request` throws plain Error if no session; else builds `rcp.Request(url, method ?? 'GET', headers, body)`, awaits `session.fetch`, flattens headers (arrays joined with `, `), returns `{url: effectiveUrl ?? url, status, headers, body ?? empty ArrayBuffer}`.

## 4. Platform requirements
- Mini program: WeChat runtime with `wx.request` (options `enableHttp2`, `enableQuic`, responseType arraybuffer). Tests: Node with `node:test` (ran with Node v22). No minimum versions in the manifest.
- HarmonyOS: HarmonyOS NEXT with RCP kit; deviceTypes default, tablet, 2in1; permission INTERNET. No API-level (minAPI) is declared in the files read.

## 5. How an integrator uses it
Mini program: install the release .tgz, Build npm in WeChat DevTools, `await start()`, `await request(url, {method, headers, body})`; add the domain to the allow list. HarmonyOS: add the released .har as a file dependency and `ohpm install`; `CylCronet.start({hostMappings})` (sync), `await CylCronet.request(url)`; `setHostMappings` (sync) to change the map.

## 6. Gotchas
- Mini program: `hostMappings`, `userAgent`, `enableBrotli` are ignored (the last two silently; only non-empty mappings warn, once per process).
- Mini program: `request` ignores the redirect/final URL: `url` is always the input URL.
- Mini program: `body` is passed to `wx.request` as `data`; an object is allowed by the d.ts and serialized by WeChat (not tested here).
- Mini program: calling `start` again silently replaces the options; no error.
- HarmonyOS: `setHostMappings` closes the old session at once, which may cancel running requests.
- HarmonyOS: `start` keeps the caller's options object by reference; `setHostMappings` then mutates it.
- HarmonyOS: `dnsRules` fixes port 443 and one IP per host; a host used on another port is not mapped.
- HarmonyOS: `userAgent` is honored (default header), unlike the three protocol flags; Usage-HarmonyOS.md does not say so.
- HarmonyOS: README.md in the package still says "Status: not compiled", while the source header, docs/Usage-HarmonyOS.md and the feasibility table say it ran on an emulator on 2026-12-15 (doc mismatch, README is stale).
- HarmonyOS: no error codes; Cross-Platform-API.md agrees (`Error`).

## 7. Leads
- read-only: README.md in packages/harmonyos/cyl_cronet is stale about "not compiled" and "check RCP names" (contradicted by the source header comment).
- checked-in-source: `npm test` in packages/miniprogram passes 4/4 on Node v22 (ran it; reproduced).
- checked-in-source: index.d.ts omits `_reset` (intentional) and the error `code` shape; callers in TypeScript cannot read `e.code` without a cast.
- read-only: Whether RCP `session.fetch` follows redirects, sets `effectiveUrl`, or accepts a `string` body as written was not verified (no SDK here); scripts/verify-harmonyos/ is the repo's check and was not run or read in this pass.
- read-only: Whether the HAR export of interfaces via plain `export { ... }` compiles in strict ArkTS was not verified.

## 8. Hand-offs
HAND-OFF: skills/cylcurlnetworking/references (cross-platform or README owner): docs/Cross-Platform-API.md rows for HarmonyOS and mini program match the code (sync start on HarmonyOS, Promise elsewhere; ArrayBuffer body; `, ` header join; mini program error codes network/not_started) (verified by reading both sources).
HAND-OFF: packages/harmonyos/cyl_cronet/README.md: status line "not compiled" contradicts the emulator verification stated in docs/Usage-HarmonyOS.md (verified by reading).
