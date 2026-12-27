# Android (Gradle)

Full document: [Usage-Android.md](https://github.com/ChenYilong/CYLCURLNetworking/blob/master/docs/Usage-Android.md).

## Repository

The AARs, and a mirror of Cronet's artifacts, are a static Maven repository inside the GitHub repository. In `settings.gradle.kts`:

```kotlin
dependencyResolutionManagement {
    repositories {
        google()
        mavenCentral()
        maven("https://raw.githubusercontent.com/ChenYilong/CYLCURLNetworking/master/Binaries/android/maven")
    }
}
```

Groovy `settings.gradle`: `maven { url "https://raw.githubusercontent.com/ChenYilong/CYLCURLNetworking/master/Binaries/android/maven" }`. Projects that declare repositories in the root `build.gradle` `allprojects {}` block add it there.

From 1.101.2 on, Maven Central also has these AARs; `google()` and `mavenCentral()` are then enough (Cronet's artifacts come from Google's Maven).

## Dependencies and permissions

```kotlin
dependencies {
    implementation("io.github.chenyilong:cyl-curl-networking-cronet:1.101.2")     // native requests; minSdk 24
    implementation("io.github.chenyilong:cyl-curl-networking-local-proxy:1.101.2") // WebView HTTPDNS, see webview-proxy.md; minSdk 21
}
```

Since 0.2.0 the AAR declares `INTERNET` and `ACCESS_NETWORK_STATE`; the app adds nothing. (0.1.0 declares none: upgrade.)

`cylcronet` declares `org.chromium.net:cronet-embedded:500.1.0` as an `api` dependency. That artifact is a deprecated empty one that pulls `cronet-bundled:500.1.0` (Chromium 155.0.8059.16, native code for armeabi-v7a, arm64-v8a, x86 and x86_64), all from the mirror. It also needs `kotlin-stdlib` 2.1.21 (Maven Central) and `androidx.annotation` (Google Maven). The AAR's `minSdk` is 24 and the build uses Java 17 bytecode.

## Use

```kotlin
class App : Application() {
    override fun onCreate() {
        super.onCreate()
        CYLCronet.start(this, CYLCronetOptions(hostMappings = mapOf("api.example.com" to "203.0.113.10")))
    }
}

val call = CYLCronet.request("https://api.example.com/ping") { response, error ->
    // background thread; response?.status, response?.headers (Map<String, List<String>>), response?.body
}
CYLCronet.setHostMappings(mapOf("api.example.com" to "203.0.113.11"))   // builds a new engine
```

- `request(url, method = "GET", headers, body, callback)` returns a cancellable `UrlRequest`. Redirects are followed. A body without `Content-Type` is sent as `application/octet-stream`.
- A request before `start` throws `IllegalStateException`; an invalid mapping throws `IllegalArgumentException`.
- `CYLCronetOptions` fields: `enableQuic`, `enableHttp2`, `enableBrotli` (all default true), `userAgent` (null), `hostMappings`. Host names accept letters, digits, `.`, `-`, `*`; an IPv6 address is bracketed for you.
- `onCanceled` reports `IllegalStateException("canceled")` to the callback. `engine()` before `start` throws `IllegalStateException`.
- The whole body is buffered in memory (32 KB reads); there is no streaming API.
- Java: every call is `@JvmStatic`. Cronet's own API is available through `CYLCronet.engine()`.

## Size

Each ABI adds roughly 4 to 8 MB of native code. Suggest an App Bundle or ABI splits, and only change the build if the user agrees.

## OkHttp-style client: OkHttp, libcurl or Cronet (release 1.101.2 and later)

`CYLHttpClient` has OkHttp-like names (`Builder`, `newCall`, `execute`, `enqueue`, `cancel`) and a switchable engine. It is in release 1.101.2 and later (0.3.0 and older do not have it). Use the release number, as for every other module.

### From the Maven repository (same repository as above)

```kotlin
dependencies {
    implementation("io.github.chenyilong:cyl-curl-networking:1.101.2")               // the client with the OkHttp engine
    implementation("io.github.chenyilong:cyl-curl-networking-engine-curl:1.101.2")   // optional: libcurl; minSdk 24
    implementation("io.github.chenyilong:cyl-curl-networking-engine-cronet:1.101.2") // optional: Cronet; brings cyl-curl-networking-cronet
}
```

The three artifacts are in `Binaries/android/maven` of the release, next to `cyl-curl-networking-cronet`. CI builds the Flutter Android bridge against the artifacts in `Binaries/android/maven` and the React Native Android bridge against the same modules published to mavenLocal in the job; this snippet itself was run in a separate app, see below.

Run on 2026-12-25 in a separate app with only `google()` and `mavenCentral()` as repositories: 1.101.2 of the five AARs from Maven Central (the three above, `cyl-curl-networking-cronet` and `cyl-curl-networking-local-proxy`) and Cronet 500.1.0, AGP 8.13.2, Kotlin 2.2.0, JDK 17, Gradle 8.14.3, x86_64 API 34 emulator. The **Use** code of this file, with a public echo host in place of `api.example.com` and that host's IPv4 address in the mappings, answered 200: `CYLCronet.request` before and after `setHostMappings`, and the POST through `CYLOkHttpEngine`, `CYLCurlEngine` (also with `hostMappings`) and `CYLCronetEngine`; those four client calls used `h2` (the protocol of the `CYLCronet.request` calls was not logged). The local proxy was only on the classpath in that run; its code was run on 2026-12-27 (next section).

| Engine | Gradle project | Set up | HTTPDNS | Trusted CAs |
| --- | --- | --- | --- | --- |
| `CYLOkHttpEngine` (default) | `:cylnetworking` / `cyl-curl-networking` | none | the `Dns` of your own `OkHttpClient`: `CYLOkHttpEngine(okHttpClient)` | platform default (the engine sets no trust option) |
| `CYLCurlEngine` | `:cylnetworking-curl` | none | `CYLCurlEngine(hostMappings = ...)` (release 1.101.2 and later) | Android system CAs, or the PEM you pass |
| `CYLCronetEngine` | `:cylnetworking-cronet` and `:cylcronet` | `CYLCronet.start(context, options)` first | `CYLCronetOptions.hostMappings` | platform default (the engine sets no trust option) |

### Or include the modules as Gradle subprojects (to build from source)

These steps were built once in a separate app (AGP 8.13.2, Kotlin 2.2.0, JDK 17, Gradle 8.14.3; NDK 28.2 in place of the pinned 27.2), 2026-12-17. On 2026-12-27 they were built and run in a separate app at tag `1.101.2` (AGP 8.13.2, Kotlin 2.2.0, JDK 17, Gradle 8.14.3, arm64 API 35 emulator), with the released local proxy next to the subprojects and the code of [webview-proxy.md](webview-proxy.md), against a local TLS server with its test CA: a POST through `CYLOkHttpEngine`, `CYLCurlEngine` and `CYLCronetEngine` answered 200, and a WebView page loaded through `CYLLocalProxy` with a mapped host name.

1. Get a **full** checkout of the repository, for example as a git submodule at `CYLCURLNetworking/` (ask before adding one), checked out at the tag `1.101.2` (never a moving branch). These steps were checked on commit `4135ac90ac1588adfa9f76ff8c928808e69ba032`, an earlier commit of the same code. Copying `android/` alone is not enough: the curl module reads `Binaries/android/libcurl`.
2. In the app's `settings.gradle.kts`, keep the project paths exactly as below, because the modules depend on each other with `project(":...")`. Leave out the engines the app does not use.

```kotlin
listOf("cylnetworking", "cylnetworking-curl", "cylnetworking-cronet", "cylcronet").forEach {
    include(":$it")
    project(":$it").projectDir = file("CYLCURLNetworking/android/$it")
}

dependencyResolutionManagement {
    repositories {
        google()
        mavenCentral()
        maven { url = uri("CYLCURLNetworking/Binaries/android/maven") } // Cronet, for :cylcronet
    }
}
```

3. **Required:** switch off the modules' dependency locks in the app's root `build.gradle.kts`. Without this the build fails with "Cannot find a version of ... that satisfies the version constraints" when the app uses other tool versions.

```kotlin
subprojects {
    if (name.startsWith("cyl")) afterEvaluate {
        configurations.configureEach { resolutionStrategy.deactivateDependencyLocking() }
    }
}
```

4. In the app module:

```kotlin
dependencies {
    implementation(project(":cylnetworking"))
    implementation(project(":cylnetworking-curl"))     // optional: libcurl
    implementation(project(":cylnetworking-cronet"))   // optional: Cronet; brings :cylcronet
}
```

- With `:cylcronet` as a project, remove the released `cyl-curl-networking-cronet` dependency: both hold the same classes.
- The modules apply `com.android.library` and `org.jetbrains.kotlin.android` without versions, so the app's build supplies them. The repository itself builds with AGP 8.13.2, Kotlin 2.1.21, `compileSdk` 35 and Java 17.
- `:cylnetworking-curl` compiles its JNI bridge with NDK 27.2.12479018 and CMake 3.22.1.
- Each module has dependency locking on (`lockAllConfigurations()`, with its own `gradle.lockfile`).

### Use

```kotlin
import com.chenyilong.cylcronet.CYLCronet
import com.chenyilong.cylcronet.CYLCronetOptions
import com.chenyilong.cylnetworking.CYLHttpClient
import com.chenyilong.cylnetworking.CYLRequest
import com.chenyilong.cylnetworking.CYLRequestBody.Companion.toRequestBody
import com.chenyilong.cylnetworking.cronet.CYLCronetEngine
import com.chenyilong.cylnetworking.curl.CYLCurlEngine
import java.util.concurrent.TimeUnit

// Create once and reuse.
val client = CYLHttpClient.Builder().callTimeout(30, TimeUnit.SECONDS).build()   // OkHttp
val curl = client.newBuilder().engine(CYLCurlEngine()).build()                   // same settings, libcurl

// Before the first Cronet request, for example in Application.onCreate:
CYLCronet.start(context, CYLCronetOptions(hostMappings = mapOf("api.example.com" to "203.0.113.10")))
val cronet = client.newBuilder().engine(CYLCronetEngine()).build()

val request = CYLRequest.Builder()
    .url("https://api.example.com/ping")
    .post("""{"a":1}""".toRequestBody("application/json"))
    .build()

// execute() blocks and throws IOException: call it off the main thread. enqueue(CYLCallback) is the async form.
val response = curl.newCall(request).execute()
val text = response.body.string()   // also response.code, response.protocol, response.engine
```

### Limits

- `minSdk` 24 for all three engines.
- libcurl ABIs: `arm64-v8a`, `armeabi-v7a`, `x86_64`, `x86`.
- libcurl HTTPDNS (release 1.101.2 and later): `CYLCurlEngine(hostMappings = mapOf("api.example.com" to "203.0.113.7"))`. It applies to every port and redirect, and keeps the host name for `Host`, SNI and the certificate check.
- libcurl ignores the app's network security config and user-added CAs. It trusts the system CAs, or only the PEM given to `CYLCurlEngine(pemBytes)`. The CA list is passed for `https` URLs and, when redirects are followed, for `http` URLs too (an http to https redirect is verified).
- libcurl speaks HTTP/1.1 and HTTP/2 (HTTP/3 opt-in with `CYLCurlEngine(http3 = true)`, falling back to HTTP/2 or 1.1) and reuses connections across requests of the same configuration: a pool of at most 8 idle handles, one idle for about 2 minutes is closed by the next request; a different CA, certificate check or host mapping never shares a connection.
- Once connected, libcurl fails a transfer that sends and receives nothing for 60 s with `curl error 28`; change it with `CYLCurlEngine(readTimeoutMillis = …)`, 0 turns it off. Cronet has no connect timeout and no read timeout. No engine sets an overall timeout: set `callTimeout` (default: none).
- Bodies are held in memory; there is no streaming.
- `enqueue` passes only `IOException` to `onFailure`. Other exceptions are thrown on the executor thread, for example `IllegalStateException` when `CYLCronet.start` was not called.
- No certificate pinning or cache API of its own. The OkHttp engine takes your configured `OkHttpClient`.
