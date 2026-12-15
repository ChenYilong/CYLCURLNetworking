# React Native (`cyl-curl-networking-react-native`)

Full document: [Usage-ReactNative.md](https://github.com/ChenYilong/CYLCURLNetworking/blob/master/docs/Usage-ReactNative.md). React Native 0.75 or later on Android; 0.87 or later on iOS (Swift Package Manager, New Architecture).

## Add

Install the package attached to the release (npm cannot install a subfolder of a git repository, and the package is not on the npm registry):

```bash
npm install https://github.com/ChenYilong/CYLCURLNetworking/releases/download/0.3.0/cyl-curl-networking-react-native-0.3.0.tgz
```

`package.json` then records that URL, so upgrading means installing the newer release's URL. Metro reads `src/index.ts`; no build step is needed.

### Android

Autolinking finds the module. `minSdk` 24; no permissions to add. The module's Gradle file adds the CYLCURLNetworking Maven repository; with `FAIL_ON_PROJECT_REPOS`, add it to the app's settings instead. Gradle downloads `react-android` from `repo.reactnative.dev` (Maven Central redirects there).

### iOS (Swift Package Manager only)

The library has no CocoaPods support: `pod install` fails on purpose with the message below. In an app that still uses CocoaPods, ask the user first, because this migrates the whole app:

```bash
npx react-native spm add --deintegrate
```

A new React Native 0.89 app already uses Swift Package Manager; run `npx react-native spm add` after installing the package. `Cronet.framework` is embedded without extra Xcode steps. Build the `.xcodeproj`.

## Use

```ts
import CylCronet from 'cyl-curl-networking-react-native';

await CylCronet.start({ hostMappings: { 'api.example.com': '203.0.113.10' } });
const r = await CylCronet.request('https://api.example.com/ping', { method: 'GET' });
// r.status, r.headers, r.bodyBase64
await CylCronet.setHostMappings({ 'api.example.com': '203.0.113.11' });
```

Bodies cross the bridge as base64 (`bodyBase64`) both ways. Errors carry `code` `network` or `not_started`; `invalid_argument` exists on Android only. An unlinked native module throws; rebuild the app.
