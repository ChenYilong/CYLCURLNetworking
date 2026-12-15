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
