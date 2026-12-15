# Flutter (`cyl_curl_networking`)

Full document: [Usage-Flutter.md](https://github.com/ChenYilong/CYLCURLNetworking/blob/master/docs/Usage-Flutter.md).

## Add

```yaml
dependencies:
  cyl_curl_networking:
    git:
      url: https://github.com/ChenYilong/CYLCURLNetworking.git
      path: packages/flutter/cyl_cronet
      ref: 0.3.0
```

- Android: `minSdk` 24. The plugin adds the CYLCURLNetworking Maven repository to every Gradle project itself (override with `-PcylCronetMavenUrl=...`). If the app's `settings.gradle(.kts)` uses `RepositoriesMode.FAIL_ON_PROJECT_REPOS`, add the repository from [android.md](android.md) to the app's settings and, with the user's agreement, switch to `PREFER_SETTINGS`. No permissions to add.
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

Failures are `PlatformException` with code `network`, `invalid_argument` or `not_started`.

This is a request API, not a `dio` or `http` adapter. To move an existing `dio` client, write a small `HttpClientAdapter` that calls `CylCronet.request`, and only if the user wants all its traffic moved.

Pages in `webview_flutter` use the platform WebView: set up [webview-proxy.md](webview-proxy.md) on the native side.
