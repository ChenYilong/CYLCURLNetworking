# React Native (`cyl-curl-networking-react-native`)

Full document: [Usage-ReactNative.md](https://github.com/ChenYilong/CYLCURLNetworking/blob/master/docs/Usage-ReactNative.md). React Native 0.75 or later on Android; 0.87 or later on iOS (Swift Package Manager, New Architecture).

## Add

Install the package attached to the release (npm cannot install a subfolder of a git repository; npm also serves 1.101.2 since 2026-12-25, but a later release can reach GitHub first):

```bash
npm install https://github.com/ChenYilong/CYLCURLNetworking/releases/download/1.101.2/cyl-curl-networking-react-native-1.101.2.tgz
```

`package.json` then records that URL, so upgrading means installing the newer release's URL. Metro reads `src/index.ts`; no build step is needed.

### Android

Autolinking finds the module. `minSdk` 24 (the module uses the larger of 24 and the app's `minSdkVersion`; `compileSdk` defaults to 35 and Java/Kotlin target is 17); no permissions to add (the module's manifest declares `INTERNET` and `ACCESS_NETWORK_STATE`, which merge into the app). The module pins the native artifact `io.github.chenyilong:cyl-curl-networking-cronet` to the exact release version. The module's Gradle file adds the CYLCURLNetworking Maven repository; with `FAIL_ON_PROJECT_REPOS`, add it to the app's settings instead. Gradle downloads `react-android` from `repo.reactnative.dev` (Maven Central redirects there).

### iOS (Swift Package Manager only)

The library has no CocoaPods support: `pod install` fails on purpose with the message below. In an app that still uses CocoaPods, ask the user first, because this migrates the whole app:

```bash
npx react-native spm add --deintegrate
```

The module needs iOS 15 or later and pins the `CYLCURLNetworking` Swift package (product `CYLCronet`) to the exact release version. A new React Native 0.89 app already uses Swift Package Manager; run `npx react-native spm add` after installing the package. `Cronet.framework` is embedded without extra Xcode steps. Build the `.xcodeproj`.

## Use

```ts
import CylCronet from 'cyl-curl-networking-react-native';

await CylCronet.start({ hostMappings: { 'api.example.com': '203.0.113.10' } });
const r = await CylCronet.request('https://api.example.com/ping', { method: 'GET' });
// r.status, r.headers, r.bodyBase64
await CylCronet.setHostMappings({ 'api.example.com': '203.0.113.11' });
```

Bodies cross the bridge as base64 (`bodyBase64`) both ways. Errors carry `code` `network` or `not_started`; `invalid_argument` exists on Android only (an invalid host or IP in `hostMappings`). An unlinked native module throws; rebuild the app. `request` throws synchronously in that case, while `start` and `setHostMappings` reject, so wrap `request` in `try` as well as `.catch`.

Platform differences: on iOS a second `start` does nothing (the first options stay), on Android it builds a new engine. On iOS an invalid `hostMappings` is ignored silently and `start` still resolves. Calling `setHostMappings` before `start` has no effect on either platform. Both platforms follow redirects and send a body without `Content-Type` as `application/octet-stream`.

## OkHttp-style client (`createClient`)

In release 1.101.2 and later (not in 0.3.0), off by default. Tell the user to switch the engines on first, or `execute` fails with `unsupported`: Android, Gradle property `cylEnginesVersion=<version>` in `android/gradle.properties` (and Kotlin 2.1 or later in the app); iOS, the environment variable `CYL_NETWORKING_ENGINES=libcurl` (or `cronet`) in the shell that runs `npx react-native spm add` and `xcodebuild`, then delete the app's DerivedData and `Package.resolved` when it changes. On iOS the engine is the Swift package trait; with Cronet the app calls `CylCronet.start()` first. Full document: [Usage-ReactNative.md](https://github.com/ChenYilong/CYLCURLNetworking/blob/master/docs/Usage-ReactNative.md).

```ts
import { createClient } from 'cyl-curl-networking-react-native';

const client = createClient({ hostMappings: { 'api.example.com': '203.0.113.10' }, callTimeoutMs: 15000 });
const r = await client.newCall({ url: 'https://api.example.com/x' }).execute();   // call.cancel() stops it
await client.close();
```
