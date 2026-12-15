# Troubleshooting

Known library issues: [Issues.md](https://github.com/ChenYilong/CYLCURLNetworking/blob/master/docs/Issues.md) (its build blockers concern the legacy libcurl folder, not the Cronet library).

| Symptom | Cause | Fix |
| --- | --- | --- |
| Gradle cannot find `com.chenyilong:cylcronet` or `org.chromium.net:cronet-*` | The CYLCURLNetworking Maven repository is not among the repositories Gradle uses | Add it in `settings.gradle(.kts)` (see android.md). The URL ends in `/Binaries/android/maven` |
| Gradle refuses a repository added by a plugin or project | The app uses `FAIL_ON_PROJECT_REPOS` and the Flutter or React Native module adds the repository itself | Add the repository to the app's settings and, with the user's agreement, use `PREFER_SETTINGS` |
| Gradle `429 Too Many Requests` from Maven Central | Rate limit on the build machine | Retry, use `--max-workers=1`, or a Maven cache |
| Gradle cannot download the `react-android` AAR | Maven Central redirects it to `repo.reactnative.dev`, which the network blocks | Allow `repo.reactnative.dev` |
| `minSdkVersion 21 cannot be smaller than version 24` | `cylcronet` and Cronet 500.x need minSdk 24 | Raise the app's minSdk (ask the user), or use only `cyllocalproxy` |
| Android requests fail with a permission error | The published 0.1.0 AAR declares no permissions | Declare `INTERNET` and `ACCESS_NETWORK_STATE` in the app |
| React Native iOS app stops at launch: `Library not loaded: @rpath/Cronet.framework` | `spm_dependency` links Cronet into the pod without embedding it | Add the `Cronet` product to the app target (see react-native.md) |
| iOS requests ignore the mapping | `setHostMappings` was called before `start` | Pass the first answers in `options.hostMappings` |
| iOS `CYLCronet.request` returns nil | Called before `start` | Call `start` early |
| Error `-1202` / Chromium `-200` | The server at the mapped IP has no certificate for the host | Check the HTTPDNS answer; the mapping must point at a server for that host |
| TLS or ATS error on `https://<IP>` | IP in the URL | Keep the host name in the URL and use mappings |
| iOS WebView ignores the proxy | iOS 16 or earlier, a different `WKWebsiteDataStore`, or the port changed | Apply to every data store; re-apply in `portDidChange` |
| Android WebView ignores the proxy | `CYLLocalProxyWebView.apply` returned false (no proxy override) or ran before `start` | Check `CYLLocalProxyWebView.isSupported()`; fall back to `shouldInterceptRequest` |
| The proxy answers `502 Bad Gateway` | No mapped IP connected and the system DNS failed, or `fallbackToSystemDns` is off | Check the HTTPDNS answer and that the port is reachable |
| Android app size grows a lot | Cronet native code for four ABIs | App Bundle or ABI splits |
