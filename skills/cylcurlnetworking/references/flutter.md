# Flutter (`cyl_curl_networking`)

Full document: [Usage-Flutter.md](https://github.com/ChenYilong/CYLCURLNetworking/blob/master/docs/Usage-Flutter.md).

## Add

```yaml
dependencies:
  cyl_curl_networking: ^0.3.0   # https://pub.dev/packages/cyl_curl_networking
```

- Android: `minSdk` 24. The plugin adds the CYLCURLNetworking Maven repository to every Gradle project itself (override with `-PcylCronetMavenUrl=...`). If the app's `settings.gradle(.kts)` uses `RepositoriesMode.FAIL_ON_PROJECT_REPOS`, add the repository from [android.md](android.md) to the app's settings and, with the user's agreement, switch to `PREFER_SETTINGS`. No permissions to add.
- SDK: Dart `^3.13.0`, Flutter `>=3.3.0` (`pubspec.yaml`). The plugin pins the same version (0.3.0) of the Android library and of the `CYLCronet` product in this repository's Swift package.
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
