# Troubleshooting

| Symptom | Cause | Fix |
| --- | --- | --- |
| Gradle: `Could not find com.chenyilong:cylcronet` / `org.chromium.net:cronet-*` | The CYLCURLNetworking Maven repository is not in the repositories Gradle uses for that project | Add it in `settings.gradle(.kts)` `dependencyResolutionManagement` (see android.md). Check the URL contains `/Binaries/android/maven` and the right branch/tag |
| Gradle: `Build was configured to prefer settings repositories over project repositories but repository 'maven' was added by plugin` / project repos refused | App uses `FAIL_ON_PROJECT_REPOS`; the Flutter/RN wrappers add the repository from their own build file | Add the repository to the app's settings and, with the user's OK, use `PREFER_SETTINGS` |
| Gradle: `429 Too Many Requests` from Maven Central | Rate limit on the build machine | Retry; `--max-workers=1`; a local Maven cache or mirror |
| Gradle: `react-android` AAR download fails | Maven Central redirects it to `repo.reactnative.dev`, which the network blocks | Allow `repo.reactnative.dev` |
| `minSdkVersion 21 cannot be smaller than version 24 declared in library` | cylcronet / Cronet 500.x need minSdk 24 | Raise the app's minSdk (ask the user) or drop cylcronet and keep only cyllocalproxy |
| iOS: requests ignore the mapping | `setHostMappings` called before `start`, or an invalid entry (whole map ignored) | Pass the first answers in `options.hostMappings`; send IP literals only |
| iOS: `+[CYLCronet startWithOptions:] has not been called` assertion | `request` before `start` | Call `start` early on the main thread |
| iOS: TLS/ATS error on an `https://<IP>` URL | IP in the URL | Keep the host name in the URL; use mappings |
| WebView ignores the proxy (iOS) | iOS < 17, a different `WKWebsiteDataStore`, or port changed | Apply to every data store used; re-apply in `portDidChange` |
| WebView ignores the proxy (Android) | `CYLLocalProxyWebView.apply` returned false (old WebView) or called before `start` | Check `isSupported()`; fall back to `shouldInterceptRequest` |
| Proxy answers `502 Bad Gateway` | No mapped IP connected and system DNS failed (or `fallbackToSystemDns = false`) | Check the HTTPDNS answer and port reachability |
| App size grows a lot (Android) | Cronet native code for 4 ABIs | ABI splits / App Bundle |
