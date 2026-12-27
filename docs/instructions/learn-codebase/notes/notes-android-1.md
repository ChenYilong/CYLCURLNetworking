> Commit read: ab4ca52. Date: 2026-12-17. Status: unverified (AI-generated; not reviewed by the maintainer).

# Notes: android

## 1. Overview

`android/` is one Gradle build (`rootProject.name = "CYLCURLNetworking-android"`) with five Android library modules, all version 0.3.0 in their build files, group `io.github.chenyilong`:

- `:cylcronet` (`cyl-curl-networking-cronet`): Kotlin object `CYLCronet` over Cronet with IP direct connection (host resolver rules; SNI and certificate checks stay on the host name).
- `:cyllocalproxy` (`cyl-curl-networking-local-proxy`): loopback HTTP proxy plus WebView hook. No Cronet dependency.
- `:cylnetworking` (`cyl-curl-networking`): OkHttp-style client `CYLHttpClient`, engine interface, default OkHttp engine.
- `:cylnetworking-curl` (`cyl-curl-networking-engine-curl`): libcurl engine through JNI.
- `:cylnetworking-cronet` (`cyl-curl-networking-engine-cronet`): Cronet engine on top of `:cylcronet`.

All publish into the static Maven directory `Binaries/android/maven`, which holds artifacts only for the first two (checked-in-source). The three `cylnetworking*` modules are unreleased (tag 0.3.0 does not contain them; `origin/master` does). `cylcronet` and `cyllocalproxy` sources are unchanged since 5d34ac7.

## 2. File-by-file map

| Path | Purpose / public symbols |
|---|---|
| `android/settings.gradle.kts` | Plugin versions: AGP 8.13.2, Kotlin android plugin 2.1.21. `FAIL_ON_PROJECT_REPOS`. Repositories: `../Binaries/android/maven` first (Cronet mirror, so the build checks the mirror), then Google, Maven Central. Includes all five modules (cylcronet, cyllocalproxy, cylnetworking, -curl, -cronet). |
| `android/gradle.properties` | `android.useAndroidX=true`, `org.gradle.jvmargs=-Xmx4g`, Kotlin official style. |
| `android/cylcronet/build.gradle.kts` | namespace `com.chenyilong.cylcronet`, compileSdk 35, minSdk 24, Java/JVM 17, `api("org.chromium.net:cronet-embedded:500.1.0")`, JUnit 4.13.2 for tests, maven-publish (release variant with sources and javadoc jars, POM with MIT licence), publishes to `${rootDir}/../Binaries/android/maven`, `dependencyLocking { lockAllConfigurations() }`. |
| `android/cylcronet/consumer-rules.pro` | Comment only: Cronet ships its own consumer rules. |
| `android/cylcronet/src/main/AndroidManifest.xml` | Declares `INTERNET` and `ACCESS_NETWORK_STATE`. |
| `android/cylcronet/src/main/java/com/chenyilong/cylcronet/CYLCronet.kt` | `data class CYLCronetOptions(enableQuic=true, enableHttp2=true, enableBrotli=true, userAgent=null, hostMappings=emptyMap())`; `class CYLCronetResponse(url, status, headers: Map<String,List<String>>, body: ByteArray)`; `object CYLCronet` with `start(context, options)`, `setHostMappings(map)`, `engine(): CronetEngine`, `request(url, method="GET", headers, body, callback): UrlRequest` (all `@JvmStatic`, `request` also `@JvmOverloads`); internal `hostResolverRules`, `experimentalOptions`; private `Collector` (UrlRequest.Callback). |
| `android/cylcronet/src/test/.../CYLCronetRulesTest.kt` | 4 JVM unit tests: rules sorted and joined, IPv6 bracketed, experimental-options JSON (and null when empty), quote in host refused. |
| `android/*/gradle.lockfile` (five) | Gradle dependency locks (generated, committed; refresh with `--write-locks`). Lists AGP tooling, Kotlin 2.1.21, cronet 500.1.0 family (cronet-api, -bundled, -common, -embedded, -fallback, -shared, httpengine-native-provider), `androidx.webkit:webkit:1.12.1` (proxy module). Not read line by line (generated). |
| `android/cyllocalproxy/build.gradle.kts` | namespace `com.chenyilong.cyllocalproxy`, compileSdk 35, minSdk 21, JVM 17, `implementation("androidx.webkit:webkit:1.12.1")`, JUnit, same publishing and locking setup. |
| `android/cyllocalproxy/src/main/AndroidManifest.xml` | Declares `INTERNET` only. |
| `.../CYLLocalProxy.kt` | `class CYLLocalProxy`: `start(preferredPort=0): Int`, `stop()`, `port`, `isRunning`, `setHostMappings(Map<String,String>)`, `setHostAddresses(Map<String,List<String>>)`, `resolver: ((String)->List<String>?)?`, `listener: Listener?` (`fun interface Listener.onConnection(host, port, address, error)`), `fallbackToSystemDns=true`, `connectTimeoutMillis=10000`, `headTimeoutMillis=30000`. Internal: `Request`, `candidates`, companion `readHead`, `parseHead`, `splitHostPort`, `rewriteForOrigin`, `parseIpLiteral`. |
| `.../CYLLocalProxyWebView.kt` | `object CYLLocalProxyWebView`: `isSupported()`, `apply(proxy, executor, onApplied): Boolean`, `clear(executor, onCleared)`; wraps `androidx.webkit.ProxyController`. |
| `.../CYLLocalProxyParseTest.kt` | 7 JVM unit tests (connect, connect IPv6, absolute form, rejects, hop-by-hop rewrite, IP literals, candidate order). |
| `.../CYLLocalProxyEndToEndTest.kt` | 5 JVM tests against loopback servers: CONNECT relay, plain HTTP rewrite, unknown host gives 502, HTTPS with SNI and hostname verification (generates a cert with `keytool` from the running JDK), restart reuses port. |
| `android/cylnetworking/build.gradle.kts`, manifest | namespace `com.chenyilong.cylnetworking`, compileSdk 35, minSdk 24, `api` OkHttp 5.3.2, JUnit and mockwebserver3 tests; INTERNET. |
| `.../cylnetworking/CYLHttpClient.kt` | `CYLHttpClient` + `Builder` (`engine`, `connectTimeout` default 10 s, `callTimeout` default 0, `followRedirects` default true, `executorService`), `newCall`, `newBuilder`; interfaces `CYLCall`, `CYLCallback`; private `RealCall`. |
| `.../CYLNetworkEngine.kt` | `CYLNetworkEngine` (`name`, `newExchange`), `CYLExchange` (`execute`, `cancel`), `CYLEngineOptions(connectTimeoutMillis, followRedirects)`. |
| `.../CYLOkHttpEngine.kt` | `CYLOkHttpEngine(okHttpClient = OkHttpClient())`; derives a client per request with redirect and connect-timeout settings. |
| `.../CYLRequest.kt` | `CYLHeaders` (ordered, case-insensitive), `CYLRequestBody(contentType, bytes)` with `toRequestBody` extensions, `CYLRequest.Builder` (http/https only, method and body rules). |
| `.../CYLResponse.kt` | `CYLResponseBody` (`bytes`, `string`, `contentLength`), `CYLResponse` (`code`, `message`, `headers`, `body`, final `url`, `protocol`, `engine`). |
| `.../CYLHttpClientTest.kt` | 10 JVM tests on OkHttp against MockWebServer (counted). |
| `android/cylnetworking-curl/build.gradle.kts`, manifest | minSdk 24, NDK 27.2.12479018, CMake 3.22.1, ABIs arm64-v8a, armeabi-v7a, x86_64; `-PcylCurlHostLib` sets `java.library.path` for tests; INTERNET. |
| `.../src/main/cpp/CMakeLists.txt` | Imports `Binaries/android/libcurl/<ABI>/libcylcurl.so`, builds `cylcurljni` with `-Werror` and 16 KB pages. |
| `.../src/main/cpp/cyl_curl_jni.c` | `create/cancel/destroy/version/perform`; one easy handle per request; headers and body buffered; cancel by xferinfo callback; TLS 1.2 minimum, HTTP/2 over TLS, http/https only, 20 redirects. |
| `.../curl/CYLCurlEngine.kt` | `CYLCurlEngine(caCertificatesPem: ByteArray? = null)`; system CAs from `AndroidCAStore`, read lazily once per engine; header-line and response-header parsing; internal `CYLCurlNative`. |
| `.../CYLCurlEngineTest.kt` | 11 tests (counted); 2 pure, 9 skipped without the host JNI library, which links the computer's libcurl, not the Android binary. |
| `android/cylnetworking-cronet/` | minSdk 24, `api` on `:cylnetworking` and `:cylcronet`, empty manifest; `CYLCronetEngine` uses `CYLCronet.engine()`, a cached thread pool and a `CompletableFuture` per request. |
| `docs/Network-Engines-Android.md` | Bilingual document of the client and engines. |
| `docs/Usage-Android.md`, `docs/cyllocalproxy.md` | Bilingual usage; the proxy doc also covers iOS and the verification table. |

Not read, with reason: `Binaries/android/maven/**` (prebuilt, vendored artifacts; only sampled with `unzip -l` and the POM files to check ABIs and dependencies); `android/**/build/` and `.gradle/` (none present).

## 3. Data and control flow

**CYLCronet.** `start` stores the application context and options, then `replaceEngine`: builds an `ExperimentalCronetEngine` (setters not chained, because some return the base builder), sets QUIC, HTTP/2, Brotli, user agent, and, if mappings exist, `setExperimentalOptions({"HostResolverRules":{"host_resolver_rules":"MAP host ip, ..."}})`. The old engine gets `shutdown()`; an `IllegalStateException` (requests running) is swallowed and the old engine finishes its requests. `setHostMappings` copies options and rebuilds only if `start` was called. `request` builds a `UrlRequest` on the current engine, adds headers, adds `Content-Type: application/octet-stream` when a body has none (case-insensitive check), uses `UploadDataProviders.create(body)`, starts it. `Collector` follows redirects, reads 32 KB direct buffers, accumulates in a `ByteArrayOutputStream`, calls back on a cached thread pool with `CYLCronetResponse` (or error; cancel gives `IllegalStateException("canceled")`).

**CYLLocalProxy.** `start` binds `127.0.0.1` (backlog 128), falls back to a random port if the preferred one is taken, runs an accept loop on a daemon cached thread pool. Per client: read the head (max 64 KB, until CRLFCRLF, `headTimeoutMillis`), `parseHead` (CONNECT `host:port`, or `http://` absolute form; anything else gives 400), `connect` iterates `candidates(host)` (mapping, else `resolver`, then system DNS if nothing mapped or fallback allowed), 502 when all fail. CONNECT: reply `200 Connection Established`; plain HTTP: rewrite to origin form, drop `proxy-connection`, `proxy-authorization`, `connection`, `keep-alive`, add `Connection: close`. Then two pump threads copy bytes, half-close on EOF, close both sockets when both directions finish. `CYLLocalProxyWebView.apply` requires a running proxy, checks `PROXY_OVERRIDE`, sets `ProxyConfig` rule `127.0.0.1:<port>`.

**CYLHttpClient (new).** `execute`/`enqueue` allow one run per call. `run` asks the engine for an exchange, schedules the call timeout on one shared scheduler thread, and maps errors: `InterruptedIOException("timeout")`, `IOException("Canceled")`. The curl engine calls JNI on the caller's thread; JNI returns `{status, final URL, raw header lines, body, HTTP version}`, and Kotlin keeps the last response's headers and drops `Content-Encoding`/`Content-Length`. The Cronet engine blocks on a future; with redirects off it cancels at the first redirect and returns the 3xx with an empty body.

## 4. Platform requirements (from manifests and Gradle files)

- `cylcronet`: minSdk 24 (comment: Cronet 500.1.0, Chromium 155, declares minSdk 24), compileSdk 35, Java 17. Dependencies: cronet-embedded 500.1.0 (api); POM also lists kotlin-stdlib 2.1.21.
- `cyllocalproxy`: minSdk 21, compileSdk 35, Java 17; `androidx.webkit:webkit:1.12.1` (runtime scope in the POM); WebView must support `PROXY_OVERRIDE` (WebView 72+ per the source comment).
- Build tools: AGP 8.13.2, Kotlin 2.1.21, JUnit 4.13.2.
- Permissions: cylcronet `INTERNET`, `ACCESS_NETWORK_STATE`; cyllocalproxy `INTERNET`.

- New modules: minSdk 24, compileSdk 35, Java 17; OkHttp 5.3.2. libcurl binary per the build script: curl 8.24.0, OpenSSL 3.5.10, nghttp2, ngtcp2 and nghttp3 (HTTP/3 by default in the build script; pinned commits), NDK zlib, API 24, `CURL_CA_BUNDLE=none`, no brotli or zstd.
- Skipped as vendored or generated: `Binaries/android/libcurl/**` (prebuilt `.so` and curl headers), `Binaries/android/maven/**`, the five `gradle.lockfile`s, `third-party-licenses/`. No `cacert.pem` under `android/`.

## 5. How an integrator uses it

The new client (master only, include as subprojects) is described in `skills/cylcurlnetworking/references/android.md`. The steps below are for the released artifacts.

1. Add the raw GitHub Maven URL for `Binaries/android/maven` and Google/Maven Central to repositories.
2. `implementation("io.github.chenyilong:cyl-curl-networking-cronet:0.3.0")` and/or `...-local-proxy:0.3.0`.
3. `CYLCronet.start(this, CYLCronetOptions(hostMappings = ...))` in `Application.onCreate`; `CYLCronet.request(url) { response, error -> }`; update with `setHostMappings` when HTTPDNS answers.
4. WebView: `val p = CYLLocalProxy(); p.setHostMappings(...); p.start(); CYLLocalProxyWebView.apply(p)` on the main thread; HTTPDNS results must be set on both sides.

## 6. Gotchas

- `setHostMappings` rebuilds the engine: open connections are dropped for new requests, and each rebuild loads a new Cronet engine (cost not measured).
- `CYLCronet.request` reads the `engine` field without the lock; `options` and `context` are plain fields guarded by `@Synchronized` writers only.
- `CYLCronet.request` buffers the whole body; no streaming, no per-request timeout, no cancel-by-handle other than the returned `UrlRequest`.
- Mapping validation: host chars limited to letters, digits, `. - *`; IP chars to letters, digits, `. : [ ]` (not a real IP check); error is `IllegalArgumentException`, thrown from `start`/`setHostMappings` (inside `replaceEngine`, after options were already stored).
- The proxy pool is a cached (unbounded) thread pool; two threads per tunnel. `stop()` does not close open tunnels.
- Plain HTTP through the proxy is one request per connection; request bodies beyond the head are relayed by the pump (not parsed).
- `parseHead` rejects origin-form and `https://` absolute targets (400).
- `CYLLocalProxyWebView.apply` uses `ProxyController`, process-wide for all WebViews; default bypass for localhost stays.
- The proxy also accepts connections from other apps on the device (loopback).
- A proxy that restarts on a new port (`start(preferredPort)` fallback) needs `apply` again; nothing in Android code does this automatically (the iOS side has `portDidChange`).

## 7. Leads

Claim labels: read-only (from reading, nothing run), checked-in-source (confirmed in a file other than the one being judged, or in the committed artifact), reproduced (run here).

1. checked-in-source: the `cronet-embedded:500.1.0` POM in `Binaries/android/maven` says "(DEPRECATED) ... transitional empty artifact that merely pulls cronet-bundled"; the native libs (`libcronet.155.0.8059.16.so` for arm64-v8a, armeabi-v7a, x86, x86_64) are in `cronet-bundled-500.1.0.aar`. Future Cronet versions may drop `cronet-embedded`; `cylcronet` could depend on `cronet-bundled` directly.
2. checked-in-source: the published `cyl-curl-networking-cronet-0.3.0.aar` manifest has `minSdkVersion 24` and both permissions; its POM lists cronet-embedded and kotlin-stdlib 2.1.21.
3. read-only: `CYLCronet.start` called twice leaves the first engine un-shut-down only if shutdown throws; otherwise the old engine is shut down while its requests may still be running (handled by the catch). Not run.
4. read-only: `hostResolverRules` accepts hosts like `*` or `-` alone, and wildcard `*` becomes a Chromium wildcard rule; docs do not mention wildcards.
5. read-only: in `CYLLocalProxy.handle`, a failed read of `readHead` (EOF) closes the client silently; a 64 KB head overflow also returns null and closes without a 431/400.
6. read-only: `CYLLocalProxy.start` is `@Synchronized` but `port` / `isRunning` read `serverSocket` unsynchronized (benign race).
7. read-only: `candidates` is lazy (a `sequence`): `resolver` and system DNS run on the proxy thread only when earlier addresses fail.
8. checked-in-source (docs): `docs/cyllocalproxy.md` says tests passed (7 parse plus 5 end-to-end, verified on an Android 15 emulator, WebView 124). Counts match the source (7 and 5 test methods). Tests were not re-run in this pass (reproduced: no).
9. read-only: `docs/Usage-Android.md` links installation to `cross-platform-feasibility.md`; not checked whether that anchor "使用方式" still exists (outside this area).

### 7b. New modules (2026-12-17). Nothing was built or run.

Paths are under `android/` unless they start with `docs/` or `README.md`.

10. read-only: `RealCall.enqueue` catches only `IOException` (`cylnetworking/.../CYLHttpClient.kt:130`). Unchecked exceptions reach the executor thread, `onFailure` is never called and on Android the process would crash: `CYLCronet.engine()` before `start`, the `check` in `systemCaPem` (`CYLCurlEngine.kt:123`), `UnsatisfiedLinkError` on x86, `CYLHeaders.Builder.add` on an odd server header name, OkHttp's own argument checks (non-ASCII request header value, malformed URL).
11. read-only: the curl engine passes the CA bundle only if the request URL starts with `https` (`CYLCurlEngine.kt:38`); with `CURL_CA_BUNDLE=none`, an http URL that redirects to https would likely fail verification.
12. read-only: a new `curl_easy_init`/`cleanup` per request (`cyl_curl_jni.c:98,185`): no connection or TLS session reuse; the CA blob is parsed again each time. No share handle.
13. read-only: no overall or low-speed timeout in the JNI bridge; (`cyl_curl_jni.c:135` sets only the connect timeout); with `callTimeout` at its default 0 a stalled libcurl transfer can hang. Android system proxy settings are not passed to libcurl.
14. read-only: JNI strings use modified UTF-8 (`cyl_curl_jni.c:108-116,178`): non-BMP characters in URL or header values would be sent wrongly, and invalid bytes in the effective URL given to `NewStringUTF` could abort under CheckJNI. `cyl_bytes` casts sizes to `jsize` without a limit check.
15. checked-in-source: the KDoc example `CYLCurlEngine(context)` (`CYLHttpClient.kt:18`) does not match the constructor, which takes `ByteArray?`.
16. checked-in-source: `README.md:12` says the Android engines were "not run on a device or emulator"; `docs/Network-Engines-Android.md:104` says `scripts/verify-android/run.sh` passed on an API 35 emulator. Not re-run. True at ab4ca52; README.md:12 was changed in the working tree during this run and now agrees.
17. checked-in-source: `docs/Network-Engines-Android.md:30-32` shows `0.3.0` coordinates for three artifacts absent from `Binaries/android/maven` (the note below them says unpublished); module build files also say version 0.3.0.
18. read-only: `docs/Network-Engines-Android.md:69` says every engine decodes gzip and deflate. The OkHttp engine relies on OkHttp's transparent decoding, which to my knowledge covers gzip only and is off when the caller sets `Accept-Encoding` (library behaviour, not checked in this tree).
19. read-only: `CYLCronetEngine.kt:122-123` drops `Content-Encoding`/`Content-Length` for any encoding, also one Cronet did not decode.
20. read-only: as subprojects, the modules' `lockAllConfigurations()` lockfiles (`cylnetworking-curl/build.gradle.kts:71`) may make resolution fail in an app with other AGP or Kotlin versions. Not tried.
21. checked-in-source: docs say 10 OkHttp and 11 curl host tests pass; the counts match the source. Not re-run.

## 8. Hand-offs

- HAND-OFF (2026-12-17): `skills/cylcurlnetworking/SKILL.md:9` says never to integrate by `master`; the new Android engines exist only there (noted as an exception in `references/android.md`). Seen later in the run: the file's owner added a section for the unreleased engines, so nothing is left to apply there.
- HAND-OFF (2026-12-17): `CHANGES.md` line: `references/android.md` gained the OkHttp-style client section (engines, subproject steps, example, limits); checked by reading the source, not built.

- HAND-OFF: skills/cylcurlnetworking/references/webview-proxy.md: Android `CYLLocalProxy` API is `start(preferredPort=0): Int`, `stop()`, `setHostMappings`, `setHostAddresses(Map<String,List<String>>)`, `resolver`, `listener`, `fallbackToSystemDns`, `connectTimeoutMillis=10000`, `headTimeoutMillis=30000`; `CYLLocalProxyWebView` has `isSupported()`, `apply(proxy, executor, onApplied): Boolean`, `clear(...)`; `apply` throws `IllegalStateException("start the proxy first")` if the proxy is stopped (read in CYLLocalProxyWebView.kt lines 25-27).
- HAND-OFF: skills/cylcurlnetworking/references/webview-proxy.md: the local-proxy POM declares androidx.webkit 1.12.1 with runtime scope, minSdk 21 (verified from build.gradle.kts and the published POM).

Updated 2026-12-24 at `1dd48b1` (after #29 to #31): the libcurl build line now names ngtcp2 and nghttp3 (HTTP/3); the rest was not reread.
