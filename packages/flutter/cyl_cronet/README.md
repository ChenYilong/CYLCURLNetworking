# cyl_curl_networking

Cronet (Chromium's network stack) for Flutter on Android and iOS, with IP direct connection.

- Android: calls `io.github.chenyilong:cyl-curl-networking-cronet` (Cronet 155) from `Binaries/android/maven` in this repository.
- iOS: calls the `CYLCronet` product of this repository's Swift package (Cronet 154). Needs `flutter config --enable-swift-package-manager`.

```dart
await CylCronet.start(const CylCronetOptions(hostMappings: {'api.example.com': '203.0.113.10'}));
final r = await CylCronet.request('https://api.example.com/ping');
await CylCronet.setHostMappings({'api.example.com': '203.0.113.11'}); // HTTPDNS update
```

Feasibility and verification status: [docs/cross-platform-feasibility.md](../../../docs/cross-platform-feasibility.md).

OkHttp-style client (`CylHttpClient`, [Usage-Flutter.md](../../../docs/Usage-Flutter.md)): in release 1.101.2 and later (not in 0.3.0), and off until the engines are switched on. Android: Gradle property `cylEnginesVersion=<version>`. iOS: set `CYL_NETWORKING_ENGINES=libcurl` (or `cronet`) in the shell that runs `flutter build` / `flutter run`, then `flutter clean` when you change it. Without them `execute` fails with `unsupported`.

```dart
final client = CylHttpClient(const CylClientOptions(hostMappings: {'api.example.com': '203.0.113.10'}));
final r = await client.newCall(CylRequest('https://api.example.com/ping')).execute();
await client.close();
```
