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
    implementation("com.chenyilong:cylcronet:0.1.0")     // native requests; minSdk 24
    implementation("com.chenyilong:cyllocalproxy:0.1.0") // WebView HTTPDNS, see webview-proxy.md; minSdk 21
}
```

The published 0.1.0 AAR declares no permissions. Add both to the app's `AndroidManifest.xml`:

```xml
<uses-permission android:name="android.permission.INTERNET" />
<uses-permission android:name="android.permission.ACCESS_NETWORK_STATE" />
```

`cylcronet` brings `org.chromium.net:cronet-embedded:500.1.0` (Chromium 155.0.8059.16, native code for armeabi-v7a, arm64-v8a, x86 and x86_64). Apart from the mirror it only needs `androidx.annotation` from Google Maven.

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
- Java: every call is `@JvmStatic`. Cronet's own API is available through `CYLCronet.engine()`.

## Size

Each ABI adds roughly 4 to 8 MB of native code. Suggest an App Bundle or ABI splits, and only change the build if the user agrees.
