# Examples and demos (tag: `example`)

English only. **Read this file in full before any operation on an example or demo: building, running, editing or documenting it.**

| Example | Platform | Built and run by |
|:---|:---|:---|
| `CYLCURLNetworkingDemo/` (Swift, on the released Swift package from GitHub) | iOS | `scripts/verify-ios/run.sh <simulator UDID>` |
| `packages/flutter/cyl_cronet/example/` | Flutter (Android, iOS) | `flutter run` in that folder; `scripts/verify-flutter/run.sh` uses a new app instead |
| The throwaway app of `scripts/verify-react-native/run.sh` | React Native (Android, iOS) | `scripts/verify-react-native/run.sh` |

- An example uses the same public API as an integrator; a bug is fixed in the library, never only in the example.
- A new API, fix or limit that an example shows updates the example and its document in the same change.
- Run examples on your own simulator by UDID (see [`macos.md`](macos.md)); screenshots follow [`documentation.md`](documentation.md).
- A screenshot or recording is taken from a run of the same commit; say which commit and OS it shows.
