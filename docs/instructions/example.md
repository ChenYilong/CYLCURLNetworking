# Examples and demos (tag: `example`)

English only. **Read this file in full before any operation on an example or demo: building, running, editing or documenting it.**

| Example | Platform | Built and run by |
|:---|:---|:---|
| `CYLCURLNetworkingDemo/` (Swift, on the released Swift package from GitHub) | iOS | `scripts/verify-ios/run.sh <simulator UDID>` |
| `packages/flutter/cyl_cronet/example/` | Flutter (Android, iOS) | `flutter run` in that folder; `ci.yml` builds its Android debug APK. `scripts/verify-flutter/run.sh` (iOS) and `scripts/verify-bridge-reload/run.sh` (Android, hot restart) use a new app instead |
| A new app made by the script; there is no committed example | React Native (Android, iOS) | iOS: `scripts/verify-react-native/run.sh <simulator UDID>`. Android: `scripts/verify-bridge-reload/run.sh` (reload check, Windows Git Bash; `prepare`, `build`, `run <work dir> <serial> rn`); `ci.yml` builds a debug APK |

- A pull request that changes `CYLCURLNetworkingDemo/` or the Flutter example gets screenshots of the iOS demo and the Android example in one comment ([ci-cd.md](ci-cd.md), "Example screenshots").
- An example uses the same public API as an integrator; a bug is fixed in the library, never only in the example.
- A new API, fix or limit that an example shows updates the example and its document in the same change.
- Run examples on your own simulator by UDID (see [`macos.md`](macos.md)); screenshots follow [`documentation.md`](documentation.md).
- A screenshot or recording is taken from a run of the same commit; say which commit and OS it shows.
