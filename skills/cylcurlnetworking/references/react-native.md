# React Native (`react-native-cyl-cronet`)

Full document: [Usage-ReactNative.md](https://github.com/ChenYilong/CYLCURLNetworking/blob/master/docs/Usage-ReactNative.md). React Native 0.75 or later.

## Add

The package is in the subfolder `packages/react-native`, which npm cannot install from a git URL directly. Vendor it: copy `packages/react-native` from a clone into the app (for example `vendor/react-native-cyl-cronet`) and depend on `"react-native-cyl-cronet": "file:./vendor/react-native-cyl-cronet"`. Metro reads `src/index.ts`, so no build step is needed for the app.

### Android

Autolinking finds the module. `minSdk` 24; declare the two permissions in [android.md](android.md). The module's Gradle file adds the CYLCURLNetworking Maven repository; with `FAIL_ON_PROJECT_REPOS`, add it to the app's settings instead. Gradle downloads `react-android` from `repo.reactnative.dev` (Maven Central redirects there).

### iOS (two required steps)

1. Install pods with dynamic frameworks: `cd ios && USE_FRAMEWORKS=dynamic pod install` (required by `spm_dependency`, which the podspec uses to pull `CYLCronet`).
2. In Xcode, File → Add Package Dependencies → `https://github.com/ChenYilong/CYLCURLNetworking.git` (branch `master`), and add the **`Cronet`** product to the **app target**. Without it the app stops at launch with `Library not loaded: @rpath/Cronet.framework`, because `spm_dependency` links Cronet into the pod but does not embed it.

## Use

```ts
import CylCronet from 'react-native-cyl-cronet';

await CylCronet.start({ hostMappings: { 'api.example.com': '203.0.113.10' } });
const r = await CylCronet.request('https://api.example.com/ping', { method: 'GET' });
// r.status, r.headers, r.bodyBase64
await CylCronet.setHostMappings({ 'api.example.com': '203.0.113.11' });
```

Bodies cross the bridge as base64 (`bodyBase64`) both ways. Errors carry `code` `network` or `not_started`; `invalid_argument` exists on Android only. An unlinked native module throws; rebuild the app.
