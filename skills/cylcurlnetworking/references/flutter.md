# Flutter (`cyl_curl_networking`)

Full document: [Usage-Flutter.md](https://github.com/ChenYilong/CYLCURLNetworking/blob/master/docs/Usage-Flutter.md).

## Add

```yaml
dependencies:
  cyl_curl_networking:
    git:
      url: https://github.com/ChenYilong/CYLCURLNetworking.git
      path: packages/flutter/cyl_cronet
      ref: 1.101.2
```

This is the GitHub release 1.101.2 (a git dependency on its tag). npm, pub.dev and Maven Central can be behind the GitHub release: pub.dev has only 0.3.0, so do not write `^1.101.2`; check the registries before using a registry form.

- Android: `minSdk` 24. The plugin adds the CYLCURLNetworking Maven repository to every Gradle project itself (override with `-PcylCronetMavenUrl=...`). If the app's `settings.gradle(.kts)` uses `RepositoriesMode.FAIL_ON_PROJECT_REPOS`, add the repository from [android.md](android.md) to the app's settings and, with the user's agreement, switch to `PREFER_SETTINGS`. No permissions to add.
- SDK: Dart `^3.13.0`, Flutter `>=3.3.0` (`pubspec.yaml`). The plugin pins the same version (1.101.2) of the Android library and of the `CYLCronet` product in this repository's Swift package.
- iOS: 15 or later, through Flutter's Swift Package Manager support. Run `flutter config --enable-swift-package-manager` once.

## Use

```dart
import 'dart:convert';

import 'package:cyl_curl_networking/cyl_curl_networking.dart';

await CylCronet.start(const CylCronetOptions(hostMappings: {'api.example.com': '203.0.113.10'}));
final r = await CylCronet.request('https://api.example.com/ping',
    method: 'POST', headers: {'content-type': 'application/json'}, body: utf8.encode('{}'));
// r.status, r.headers (repeated headers joined with ", "), r.body (Uint8List)
await CylCronet.setHostMappings({'api.example.com': '203.0.113.11'});
```

Options (`CylCronetOptions`): `enableQuic`, `enableHttp2`, `enableBrotli` (default `true`), `userAgent`, `hostMappings`. A body without a `content-type` header is sent as `application/octet-stream`. `setHostMappings` changes the running engine on iOS; on Android it builds a new engine (new requests start without the old engine's open connections).

Failures are `PlatformException` with code `network`, `invalid_argument` or `not_started` (a request before `start`). A request with no `url` is `invalid_argument` on both platforms; a malformed URL string is `invalid_argument` on Android but `network` on iOS.

This is a request API, not a `dio` or `http` adapter. To move an existing `dio` client, write a small `HttpClientAdapter` that calls `CylCronet.request`, and only if the user wants all its traffic moved.

Pages in `webview_flutter` use the platform WebView: set up [webview-proxy.md](webview-proxy.md) on the native side.

## OkHttp-style client (`CylHttpClient`)

In release 1.101.2 and later (not in 0.3.0), off by default. Tell the user to switch the engines on first, or `execute` fails with `unsupported`: Android, Gradle property `cylEnginesVersion=<version>`; iOS, the environment variable `CYL_NETWORKING_ENGINES=libcurl` (or `cronet`) in the shell that runs `flutter build` or `flutter run`, then `flutter clean` when it changes. On iOS the engine is the Swift package trait; with Cronet the app calls `CylCronet.start()` first. Full document: [Usage-Flutter.md](https://github.com/ChenYilong/CYLCURLNetworking/blob/master/docs/Usage-Flutter.md).

```dart
final client = CylHttpClient(const CylClientOptions(hostMappings: {'api.example.com': '203.0.113.10'}));
final r = await client.newCall(CylRequest('https://api.example.com/x')).execute();   // call.cancel() stops it
await client.close();
```
