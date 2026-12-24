> Commit read: ab4ca52. Date: 2026-12-17. Status: **unverified** (AI-generated; not reviewed by the maintainer). Nothing was built or run. Labels: read-only (inferred from reading), checked-in-source (seen in the named place), reproduced (run; none in this note). Updated 2026-12-24 at `1dd48b1` (after #29 to #31): only the points marked "checked 2026-12-24" were rechecked.

# Notes: iOS libcurl engine and engine wrapper (CYLCurl, CYLCurlShim, CYLNetworkEngine)

None of this is in a release: tag 0.3.0 has only `CYLCronet`, `CYLCURLNetworking` and `CYLLocalProxy` under `ios/Sources` (checked-in-source: `git ls-tree`).

## 1. File map (checked-in-source)
- `ios/Sources/CYLNetworkEngine/CYLNetworkEngineProtocol.swift`: `CYLNetworkHTTPVersion`, `CYLNetworkLogLevel`, handler typealiases, `CYLNetworkEngineError` (`unsupported`, `alreadyStarted`), protocols `CYLNetworkDNSResolving`, `CYLNetworkTransactionMetrics`, `CYLNetworkEngineConfiguration` (class `CYLNetworkConfiguration` holds libcurl's defaults), `CYLNetworkLogging`, `CYLNetworkEngineProtocol` (all requirements static).
- `CYLNetworkEngine.swift`: typealias `CYLNetworkEngineCurrent` (Cronet wins when both traits are on; with neither, `CYLURLSessionEngine`), enum `CYLNetworkEngine` (`current`, `name`, `data(for:completion:)`).
- `CYLCurlEngine.swift` (`#if libcurl && !Cronet`): maps the configuration to `CYLCurlConfiguration`; private ephemeral session for `data(for:)`, rebuilt by `configure`.
- `CYLCronetEngine.swift` (`#if Cronet`): `unsupportedFeatures(of:)`, one-time `configure`, `data(for:)` adding a `resolve` header from the resolver.
- `CYLSendOnlyNetworkEngine.swift`: throwing defaults shared by the Cronet and URLSession engines.
- `ios/Sources/CYLCurlShim/`: typed C wrappers of libcurl's variadic functions.
- `ios/Sources/CYLCurl/` (Swift port of EMASCurl, Apache-2.0):
  - `CYLCurlProtocol.swift`: the `URLProtocol`; public class methods for install, register, per-request properties, global setters; `canInit` filters; request setup, callbacks, cache use, metrics.
  - `CYLCurlManager.swift`: one multi handle and network thread; share handle for DNS and TLS sessions (connections are the multi handle's own, not reused after a timeout); CURLcode to `NSURLError` map.
  - `CYLCurlConfiguration.swift` (configuration, resolver protocol, metrics class), `CYLCurlConfigurationManager.swift` (configurations by id), `CYLCurlLogger.swift` (`CYLCURL_SDK_VERSION` "1.5.7", default level error), `CYLCurlProxySetting.swift` (system proxy, Darwin network notification; PAC entries are skipped), `CYLCurlResponseCache.swift` + `NSCachedURLResponse+CYLCurl.swift` (HTTP cache on `URLCache.shared`), `CYLCurlCacheConstants.swift`, `CYLCurlCookieStorage.swift` (`HTTPCookieStorage.shared`).
- `ios/Tests/CYLCurlTests/`: `CYLCurlTests.swift` (CYLCurl directly; several tests only print results) and `CYLNetworkEngineProtocolTests.swift` (libcurl class, and a small `CYLCronetEngineProtocolTests` under `#if Cronet`).
- `scripts/build-libcurl.sh` (read for the binary's features): curl with Secure Transport (patch restoring it) and nghttp2, zlib on, brotli and zstd off, iOS 15, device and simulator slices. No HTTP/3 backend is configured.

## 2. Package wiring (checked-in-source, `Package.swift`)
- `// swift-tools-version:6.1`; traits `libcurl` (default) and `Cronet`; `CYLNetworkEngine` depends on `CYLCurl` or `CYLCronet` by trait.
- `traits: ["Cronet"]` replaces the default set (SwiftPM behaviour; not run here).
- `CYLCURLNetworking` depends on `CYLCronet` whatever the trait is.
- `CYLCurl` links zlib, Security, CoreTelephony, NetworkExtension and copies `cacert.pem`.

## 3. Flow (checked-in-source)
- libcurl: `URLSession` task, then `canInit` (global switch, per-request property, scheme, block list, allow list, path block list, `HttpdnsSDK` user agent, system-proxy rule), then `startLoading` (a fresh cached GET returns at once), then an easy handle; proxy is the explicit one, else the system one; custom DNS only without a proxy (`CURLOPT_RESOLVE`); `CYLCurlManager.enqueue`; callbacks on the network thread, delivered on the protocol's thread.
- Cronet wrapper: `data(for:)` adds the `resolve` header and calls `CYLCronet.request` with URL string, method, headers and `httpBody` only.

## 4. Behaviour to know (checked-in-source)
- libcurl defaults: HTTP/2, connect timeout 2.5 s, gzip, redirects, cache, certificate and host checks on; idle timeout from `request.timeoutInterval`; adds `User-Agent: CYLCurl/1.5.7` when absent and always `x-cylcurl-version`.
- `domainBlockList` / `domainAllowList` match the host and its subdomains, not `badexample.com` (`CYLCurlProtocol.swift` lines 91-92) (checked 2026-12-24 against `1dd48b1`); at `ab4ca52` they matched by `hasSuffix`.
- `configure` sets the default configuration (copied) and replaces the `data(for:)` session.
- Cronet defaults from `makeConfiguration()`: HTTP/2 (QUIC off), no connect timeout, no cache. Only `http3` turns QUIC on.

## 5. Leads

Leads 12, 13 and 16 describe commit ab4ca52. During this run, uncommitted edits by others in the same working tree addressed them (mirror README tools line and products, README engine row, SKILL.md exception that pins a commit).
**Points 1 and 3 changed (checked 2026-12-24 against `1dd48b1`):** `CYLCurlProtocol.swift` line 2191 and `CYLCurlTransport.swift` line 109 now call `removeConfiguration(forID:)`, for the `.libcurl` session of `CYLCURLNetworking`; each `CYLNetworkEngine.configure` still leaves one (Known limits). `CURLOPT_COOKIE` is no longer set once for a followed redirect (line 1446). Points 2, 4 to 9, 11 to 16 were not rechecked.
1. checked-in-source: `removeConfiguration` / `removeAllConfigurations` (`CYLCurlConfigurationManager.swift` lines 42, 49) have no caller, so each `install` and each `configure` leaves a stored configuration (`CYLCurlProtocol.swift` line 1624).
2. read-only: in an installed session, requests that `canInit` rejects are sent by `URLSession` with the `X-CYLCurl-Config-ID` header still in `httpAdditionalHeaders` (lines 1627-1629). Not observed on the wire.
3. checked-in-source: `Set-Cookie` of every hop is stored under the original URL (line 1406), and `CURLOPT_COOKIE` is set once from the original URL (lines 1205-1207) while libcurl follows redirects. read-only: cookies may be attributed or sent to the wrong host after a cross-host redirect, depending on libcurl's redirect rules.
4. checked-in-source: `CYLCronetEngine.data(for:)` drops `timeoutInterval` (so 60 s idle), `httpBodyStream` and `httpShouldHandleCookies` (lines 79-91).
5. read-only: with several resolver addresses the Cronet engine writes several `MAP host:port` rules; the first matching rule wins (`CYLCronet.swift` line 133), so later addresses are not a fallback. Each different answer set also builds a new engine (8 cached).
6. checked-in-source: `CYLNetworkDNSResolving` says it is called on a network thread; the Cronet engine calls it on the caller's thread in `data(for:)` (line 85).
7. checked-in-source: `CYLCronetEngine.configure` throws `alreadyStarted` also after a default start by `AF`, which `CYLCronet.start` would still replace; if `CYLCronet.start` fails to build an engine, `configure` returns without an error.
8. read-only: return codes of the `setopt` wrappers are ignored, so a setting the built libcurl refuses is dropped silently, against the wrapper's "never ignores a setting" comment (pinning on Secure Transport was not checked).
9. read-only: the libcurl binary uses Secure Transport, which as far as known does not offer TLS 1.3 (not verified in this repository).
10. read-only: the share handle shares the DNS cache, and `CURLOPT_RESOLVE` entries are added with `+`, so one session's resolver answer may be seen by another for a while.
    **Stale (checked 2026-12-24 against `1dd48b1`):** a host mapping is now a `CURLOPT_CONNECT_TO` entry for the request's host and port (`CYLCurlProtocol.swift` line 1714), part of the connection key; only the generated name for several addresses gets a `CURLOPT_RESOLVE` entry (line 1709), without `+`. See `docs/Network-Engines.md`.
11. checked-in-source: `cacert.pem` is used only when libcurl reports HTTP/3 (line 1156); the build script configures no HTTP/3, so system trust applies (read-only).
12. checked-in-source: `scripts/spm-mirror-README.md` line 7 says Swift tools 5.6+ and lists only the Cronet products and the proxy; `Package.swift` is 6.1 and `docs/Release.md` asks to say so in the next notes.
13. checked-in-source: `README.md` line 10 says the engine entry is "not yet run on a simulator"; `docs/Network-Engines.md` and `docs/Network-Engine-Protocols.md` record simulator runs on 2026-12-17.
14. checked-in-source: the `docs/Network-Engines.md` table gives the Cronet column "HTTP/2, QUIC", but the wrapper's default leaves QUIC off.
15. checked-in-source: `Package.swift` lists macOS 10.15, but the libcurl XCFramework, like Cronet, has iOS slices only.
16. checked-in-source: `skills/cylcurlnetworking/SKILL.md` line 9 says never integrate by `master`, but the engines exist only there (hand-off to the owner of that file).
