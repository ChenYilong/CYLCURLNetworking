# Troubleshooting

Known library issues: [Issues.md](https://github.com/ChenYilong/CYLCURLNetworking/blob/master/docs/Issues.md).

| Symptom | Cause | Fix |
| --- | --- | --- |
| Gradle cannot find `io.github.chenyilong:cyl-curl-networking-cronet` or `org.chromium.net:cronet-*` | The CYLCURLNetworking Maven repository is not among the repositories Gradle uses | Add it in `settings.gradle(.kts)` (see android.md). The URL ends in `/Binaries/android/maven` |
| Gradle refuses a repository added by a plugin or project | The app uses `FAIL_ON_PROJECT_REPOS` and the Flutter or React Native module adds the repository itself | Add the repository to the app's settings and, with the user's agreement, use `PREFER_SETTINGS` |
| Gradle `429 Too Many Requests` from Maven Central | Rate limit on the build machine | Retry, use `--max-workers=1`, or a Maven cache |
| Gradle cannot download the `react-android` AAR | Maven Central redirects it to `repo.reactnative.dev`, which the network blocks | Allow `repo.reactnative.dev` |
| `minSdkVersion 21 cannot be smaller than version 24` | `cylcronet` and Cronet 500.x need minSdk 24 | Raise the app's minSdk (ask the user), or use only `cyllocalproxy` |
| Android requests fail with a permission error | Version 0.1.0 declares no permissions | Upgrade to 0.2.0 or newer |
| React Native `pod install` fails: `cyl-curl-networking-react-native supports Swift Package Manager only` | The library has no CocoaPods support | Migrate with `npx react-native spm add --deintegrate` (see react-native.md) |
| iOS requests ignore the mapping | `setHostMappings` was called before `start` | Pass the first answers in `options.hostMappings` |
| iOS `CYLCronet.request` returns a nil task and the completion gets an error in domain `CYLCronet`, code 1 | Called before `start` (the Alamofire-style `AF.request` starts Cronet with defaults instead) | Call `start` early |
| iOS error `NSURLErrorDomain` -1003 (cannot find host); Android `ERR_NAME_NOT_RESOLVED` | The host is in no mapping and the system cannot resolve it | Add the host to `hostMappings` (or send a `resolve` / `connectTo` header on iOS) |
| iOS error `NSURLErrorDomain` -1000 (bad URL) on a request with a `resolve` / `connectTo` header | The header value is not a valid entry | Use `host:port:ip` for `resolve`; see ios.md |
| Error `-1202` / Chromium `-200` | The server at the mapped IP has no certificate for the host | Check the HTTPDNS answer; the mapping must point at a server for that host |
| TLS or ATS error on `https://<IP>` | IP in the URL | Keep the host name in the URL and use mappings |
| iOS WebView ignores the proxy | iOS 16 or earlier, a different `WKWebsiteDataStore`, or the port changed | Apply to every data store; re-apply in `portDidChange` |
| Android WebView ignores the proxy | `CYLLocalProxyWebView.apply` returned false (no proxy override) | Check `CYLLocalProxyWebView.isSupported()`; fall back to `shouldInterceptRequest` |
| Android `IllegalStateException: start the proxy first` | `CYLLocalProxyWebView.apply` was called before `proxy.start()` | Call `proxy.start()` first |
| The proxy answers `502 Bad Gateway` | No mapped IP connected and the system DNS failed, or `fallbackToSystemDns` is off | Check the HTTPDNS answer and that the port is reachable |
| macOS build of `CYLCURLNetworking` or `CYLCronet` fails to link Cronet | `Cronet.xcframework` has iOS device and iOS simulator slices only (no macOS slice), although `Package.swift` lists macOS 10.15 | Build for iOS or the iOS simulator; only `CYLLocalProxy` (no Cronet) is usable on macOS |
| Android app size grows a lot | Cronet native code for four ABIs | App Bundle or ABI splits |
