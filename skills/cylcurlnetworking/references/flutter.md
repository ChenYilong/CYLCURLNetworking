# Flutter (`cyl_cronet`)

## Add

```yaml
dependencies:
  cyl_cronet:
    git:
      url: https://github.com/ChenYilong/CYLCURLNetworking.git
      path: packages/flutter/cyl_cronet
      ref: claude/focused-hypatia-nx219r
```

- Android: the plugin adds the CYLCURLNetworking Maven repository to every Gradle project itself. If the app's `settings.gradle(.kts)` uses `RepositoriesMode.FAIL_ON_PROJECT_REPOS`, add the repository from [android.md](android.md) to the app's settings instead and change the mode to `PREFER_SETTINGS`, after asking the user. App `minSdk` must be ≥ 24.
- iOS: the plugin uses Flutter's Swift Package Manager integration; run `flutter config --enable-swift-package-manager` once. iOS 15+ (plugin minimum).

## Use

```dart
import 'dart:convert';

import 'package:cyl_cronet/cyl_cronet.dart';

await CylCronet.start(const CylCronetOptions(hostMappings: {'api.example.com': '203.0.113.10'}));
final r = await CylCronet.request('https://api.example.com/ping',
    method: 'POST', headers: {'content-type': 'application/json'}, body: utf8.encode('{}'));
// r.status, r.headers (Map<String, String>), r.body (Uint8List)
await CylCronet.setHostMappings({'api.example.com': '203.0.113.11'});
```

Errors are `PlatformException`: code `network`, `not_started`, or `invalid_argument`.

It is a request API, not an `http`/`dio` adapter. To route an existing `dio` client, write a small `HttpClientAdapter` that calls `CylCronet.request` (only if the user wants all traffic moved).

Flutter WebView pages (`webview_flutter`) use the platform WebView: use [webview-proxy.md](webview-proxy.md) from the native side.
