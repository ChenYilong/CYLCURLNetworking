# React Native (`react-native-cyl-cronet`)

React Native ≥ 0.75. The package lives in a subfolder of the repository, which npm cannot install from git directly. Either:

- vendor it: clone the repository and copy `packages/react-native` into the app (for example `vendor/react-native-cyl-cronet`), then `"react-native-cyl-cronet": "file:./vendor/react-native-cyl-cronet"`; or
- use the team's published npm package if one exists.

Run `npm install` (or yarn/pnpm), then `npx tsc -p vendor/react-native-cyl-cronet` if the package's `lib/` is not built (the `react-native` field points Metro at `src/index.ts`, so Metro works without it).

## Native setup

- Android: autolinking picks up `android/`. The module's Gradle file adds the CYLCURLNetworking Maven repository; with `FAIL_ON_PROJECT_REPOS` add it to the app settings instead (see [android.md](android.md)). App `minSdk` ≥ 24. Gradle downloads `react-android` from `repo.reactnative.dev` (Maven Central redirects there).
- iOS: `cd ios && pod install`. The podspec pulls `CYLCronet` with `spm_dependency` (React Native's CocoaPods helper). Not verified by the maintainers on a Mac yet; if `pod install` fails, add the CYLCURLNetworking package to the Xcode project manually (product `CYLCronet`).

## Use

```ts
import CylCronet from 'react-native-cyl-cronet';

await CylCronet.start({ hostMappings: { 'api.example.com': '203.0.113.10' } });
const r = await CylCronet.request('https://api.example.com/ping', { method: 'GET' });
// r.status, r.headers, r.bodyBase64 (bodies cross the bridge as base64)
await CylCronet.setHostMappings({ 'api.example.com': '203.0.113.11' });
```

Rejections carry `code` `network`, `not_started` or `invalid_argument`. Send a body with `bodyBase64`.
