# Android (Gradle)

## Repository

The AARs and a mirror of Cronet are a static Maven repository inside the GitHub repository. Add it in `settings.gradle.kts`:

```kotlin
dependencyResolutionManagement {
    repositories {
        google()
        mavenCentral()
        maven("https://raw.githubusercontent.com/ChenYilong/CYLCURLNetworking/claude/focused-hypatia-nx219r/Binaries/android/maven")
    }
}
```

Groovy `settings.gradle`: `maven { url "https://raw.githubusercontent.com/ChenYilong/CYLCURLNetworking/claude/focused-hypatia-nx219r/Binaries/android/maven" }`. Older projects that declare repositories in the root `build.gradle` `allprojects {}` put it there instead.

## Dependencies

```kotlin
dependencies {
    implementation("com.chenyilong:cylcronet:0.1.0")     // native requests over Cronet 155; minSdk 24
    implementation("com.chenyilong:cyllocalproxy:0.1.0") // WebView HTTPDNS, see webview-proxy.md; minSdk 21
}
```

`cylcronet` brings `org.chromium.net:cronet-embedded:500.1.0` (Chromium 155.0.8059.16, native library for armeabi-v7a, arm64-v8a, x86, x86_64). It only needs `androidx.annotation` from Google Maven besides the mirror.

## Use

```kotlin
class App : Application() {
    override fun onCreate() {
        super.onCreate()
        CYLCronet.start(this, CYLCronetOptions(hostMappings = mapOf("api.example.com" to "203.0.113.10")))
    }
}

CYLCronet.request("https://api.example.com/ping") { response, error ->
    // background thread: response?.status, response?.headers (Map<String, List<String>>), response?.body
}

CYLCronet.setHostMappings(mapOf("api.example.com" to "203.0.113.11")) // builds a new engine
```

Java: `CYLCronet.start(context, new CYLCronetOptions(...))` (all statics are `@JvmStatic`). For Cronet's own API (`UrlRequest`, `openConnection`) use `CYLCronet.engine()`.

The manifest needs `android.permission.INTERNET` (usually present).

## Size

Each ABI adds about 4–8 MB of native code. Suggest ABI splits or an App Bundle:

```kotlin
android { splits { abi { isEnable = true; reset(); include("arm64-v8a", "armeabi-v7a"); isUniversalApk = false } } }
```

Only add this if the user agrees; it changes their release artifacts.
