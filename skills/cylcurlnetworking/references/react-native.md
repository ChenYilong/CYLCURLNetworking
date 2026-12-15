# React Native (`react-native-cyl-cronet`)

Full document: [Usage-ReactNative.md](https://github.com/ChenYilong/CYLCURLNetworking/blob/master/docs/Usage-ReactNative.md). React Native 0.75 or later on Android; 0.87 or later on iOS (Swift Package Manager, New Architecture).

## Add

The package is in the subfolder `packages/react-native`, which npm cannot install from a git URL directly. Vendor it: copy `packages/react-native` from a clone into the app (for example `vendor/react-native-cyl-cronet`) and depend on `"react-native-cyl-cronet": "file:./vendor/react-native-cyl-cronet"`. Metro reads `src/index.ts`, so no build step is needed for the app.

### Android

Autolinking finds the module. `minSdk` 24; declare the two permissions in [android.md](android.md). The module's Gradle file adds the CYLCURLNetworking Maven repository; with `FAIL_ON_PROJECT_REPOS`, add it to the app's settings instead. Gradle downloads `react-android` from `repo.reactnative.dev` (Maven Central redirects there).

### iOS (Swift Package Manager only)

The library has no CocoaPods support: `pod install` fails on purpose with the message below. In an app that still uses CocoaPods, ask the user first, because this migrates the whole app:

```bash
npx react-native spm add --deintegrate
```

A new React Native 0.89 app already uses Swift Package Manager; run `npx react-native spm add` after installing the package. `Cronet.framework` is embedded without extra Xcode steps. Build the `.xcodeproj`.

## Use

```ts
import CylCronet from 'react-native-cyl-cronet';

await CylCronet.start({ hostMappings: { 'api.example.com': '203.0.113.10' } });
const r = await CylCronet.request('https://api.example.com/ping', { method: 'GET' });
// r.status, r.headers, r.bodyBase64
await CylCronet.setHostMappings({ 'api.example.com': '203.0.113.11' });
```

Bodies cross the bridge as base64 (`bodyBase64`) both ways. Errors carry `code` `network` or `not_started`; `invalid_argument` exists on Android only. An unlinked native module throws; rebuild the app.
