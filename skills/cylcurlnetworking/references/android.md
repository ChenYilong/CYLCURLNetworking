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

## Dependencies and permissions

```kotlin
dependencies {
    implementation("io.github.chenyilong:cyl-curl-networking-cronet:0.3.0")     // native requests; minSdk 24
    implementation("io.github.chenyilong:cyl-curl-networking-local-proxy:0.3.0") // WebView HTTPDNS, see webview-proxy.md; minSdk 21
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
