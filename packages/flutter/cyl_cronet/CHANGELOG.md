## 1.101.2

- iOS needs Swift tools 6.1 (the Swift package of 1.101.2 declares it).
- Same version as the library and the other packages (see the repository's CHANGELOG.md).
- `CylHttpClient`, an OkHttp-style client over the libcurl or Cronet engine, off by default: Android Gradle property `cylEnginesVersion`, iOS environment variable `CYL_NETWORKING_ENGINES`.

## 0.3.0

- Published to pub.dev as `cyl_curl_networking` (was `cyl_cronet`): import `package:cyl_curl_networking/cyl_curl_networking.dart`.
- Installs on stable Flutter and builds on AGP 9.1.

## 0.1.0

- `start`, `setHostMappings` and `request` over a `MethodChannel`, on Android (cylcronet) and iOS (CYLCronet).
