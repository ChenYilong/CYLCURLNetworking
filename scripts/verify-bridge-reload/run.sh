#!/bin/bash
# Android: a slow call, then a React Native reload or a Flutter hot restart, for each engine (server.py tells the plan).
# Usage: run.sh prepare <work dir>              apps and packages (needs network)
#        run.sh sync <work dir>                 copy the current bridge sources into the apps
#        run.sh build <work dir>                the engines into the work copy, then both debug APKs (heavy)
#        run.sh run <work dir> <serial> rn|flutter
# Exit status of run: 0 when every engine dropped its old and cancelled requests and the new run's calls worked.
# Windows with Git Bash only (GNU sed -i, cygpath for the Java tools); never run elsewhere.
# Env: ANDROID_HOME, JAVA_HOME (17), GRADLE (8.14, for build), FLUTTER (flutter command), PYTHON (python3),
#      METRO_PORT (8081; set another when a Metro already listens there: the APK is built for it).
# The work dir must have a short path without spaces.
set -euo pipefail
step=${1:?prepare, sync, build or run}
work=${2:?work dir}
here=$(cd "$(dirname "$0")" && pwd)
flutter=${FLUTTER:-flutter}
python=${PYTHON:-python3}
metro_port=${METRO_PORT:-8081}
# The engines of this version: the released ones in Binaries/android/maven, built first when they are not there.
version=$(sed -n 's/.*"version": *"\([^"]*\)".*/\1/p' "$here/../../packages/react-native/package.json")
# A Windows path for the Java tools on Git Bash, the path itself elsewhere.
native() {
  local path=$1
  if command -v cygpath > /dev/null; then cygpath -m "$path"; else echo "$path"; fi
}
mkdir -p "$work"
work=$(cd "$work" && pwd)
maven="file:///$(native "$work" | sed 's|^/||')/repo/Binaries/android/maven"
rn="$work/CylVerify"
app="$work/flutterapp"
module="$rn/node_modules/cyl-curl-networking-react-native"

sync_sources() {
  rm -rf "$work/repo/packages"
  mkdir -p "$work/repo"
  (cd "$here/../.." && tar --exclude=node_modules --exclude=build --exclude=.dart_tool --exclude=.gradle -cf - packages) |
    (cd "$work/repo" && tar -xf -)
  if [[ -d "$module" ]]; then cp -r "$work/repo/packages/react-native/android/." "$module/android/"; fi
  cp "$here/App.tsx" "$rn/App.tsx" 2> /dev/null || true
  cp "$here/main.dart" "$app/lib/main.dart" 2> /dev/null || true
}

case $step in
  prepare)
    sync_sources
    (cd "$here/../.." && tar --exclude=build --exclude=.gradle -cf - android Binaries third-party-licenses) | (cd "$work/repo" && tar -xf -)
    (cd "$work" && "$flutter" create --platforms android --org com.chenyilong --project-name cylverify flutterapp > flutter-create.log)
    sed -i "s|^dependencies:|dependencies:\n  cyl_curl_networking:\n    path: ../repo/packages/flutter/cyl_cronet|" "$app/pubspec.yaml"
    printf '\ncylEnginesVersion=%s\ncylCronetMavenUrl=%s\n' "$version" "$maven" >> "$app/android/gradle.properties"
    sed -i 's|<application|<uses-permission android:name="android.permission.INTERNET"/>\n    <application android:usesCleartextTraffic="true"|' \
      "$app/android/app/src/main/AndroidManifest.xml"
    (cd "$app" && "$flutter" pub get > ../pub.log)
    # No package lifecycle scripts run: nothing here needs them.
    (cd "$work" && npx --yes --ignore-scripts @react-native-community/cli@latest init CylVerify --version 0.89.1 \
      --skip-git-init --skip-install > rn-init.log 2>&1)
    (cd "$work/repo/packages/react-native" && npm pack --ignore-scripts --pack-destination "$work" > "$work/pack.log" 2>&1)
    (cd "$rn" && npm install --ignore-scripts > ../npm.log 2>&1 &&
      npm install --ignore-scripts ../cyl-curl-networking-react-native-*.tgz >> ../npm.log 2>&1)
    printf '\ncylEnginesVersion=%s\ncylCronetMavenUrl=%s\n' "$version" "$maven" >> "$rn/android/gradle.properties"
    sed -i 's|<application|<application android:usesCleartextTraffic="true"|; s|android:usesCleartextTraffic="${usesCleartextTraffic}"||' \
      "$rn/android/app/src/main/AndroidManifest.xml"
    sync_sources
    ;;
  sync) sync_sources ;;
  build)
    : "${GRADLE:?}"
    sed -i "s|^cylEnginesVersion=.*|cylEnginesVersion=$version|" "$rn/android/gradle.properties" "$app/android/gradle.properties"
    if [[ ! -d "$work/repo/Binaries/android/maven/io/github/chenyilong/cyl-curl-networking-engine-curl/$version" ]]; then
      (cd "$work/repo/android" && "$GRADLE" --no-daemon -q \
        :cylnetworking:publishAllPublicationsToRepoRepository \
        :cylnetworking-curl:publishAllPublicationsToRepoRepository \
        :cylnetworking-cronet:publishAllPublicationsToRepoRepository)
    fi
    (cd "$rn/android" && ./gradlew --no-daemon -q assembleDebug -PreactNativeArchitectures=x86_64 \
      "-PreactNativeDevServerPort=$metro_port")
    (cd "$app" && "$flutter" build apk --debug --target-platform android-x64)
    ;;
  run)
    serial=${3:?emulator serial}
    adb="$ANDROID_HOME/platform-tools/adb"
    "$adb" -s "$serial" logcat -c
    case ${4:?rn or flutter} in
      flutter)
        "$adb" -s "$serial" uninstall com.chenyilong.cylverify > /dev/null 2>&1 || true
        # flutter reads its commands from flutter.in, which server.py writes; server.py reads flutter.out.
        : > "$work/flutter.in"
        : > "$work/flutter.out"
        (cd "$app" && { "$flutter" run --machine -d "$serial" < <(exec tail -f --pid=$$ "$work/flutter.in") > "$work/flutter.out" 2>&1 || true
          echo CYL-FLUTTER-EXITED >> "$work/flutter.out"; }) &
        status=0
        "$python" "$here/server.py" --flutter < <(exec tail -f --pid=$$ "$work/flutter.out") > "$work/flutter.in" || status=$?
        sleep 5
        "$adb" -s "$serial" shell am force-stop com.chenyilong.cylverify
        ;;
      rn)
        "$adb" -s "$serial" uninstall com.cylverify > /dev/null 2>&1 || true
        "$adb" -s "$serial" install -r "$(native "$rn/android/app/build/outputs/apk/debug/app-debug.apk")" > /dev/null
        "$adb" -s "$serial" reverse "tcp:$metro_port" "tcp:$metro_port"
        (cd "$rn" && exec node node_modules/react-native/cli.js start --port "$metro_port" > "$work/metro.log" 2>&1) &
        metro=$!
        trap 'kill $metro 2> /dev/null || true' EXIT
        sleep 10
        # A Metro that could not start leaves the app to load the bundle of whoever holds the port.
        kill -0 $metro 2> /dev/null || { cat "$work/metro.log"; exit 1; }
        "$python" "$here/server.py" &
        server=$!
        sleep 1
        "$adb" -s "$serial" shell am start -n com.cylverify/.MainActivity > /dev/null
        status=0
        wait $server || status=$?
        ;;
      *)
        echo "rn or flutter" >&2
        exit 2
        ;;
    esac
    echo "--- logcat: crashes of the app"
    "$adb" -s "$serial" logcat -d | grep -E "FATAL EXCEPTION|AndroidRuntime|Reply already submitted|CYLRELOAD" | head -40 || true
    exit $status
    ;;
  *)
    echo "prepare, sync, build or run" >&2
    exit 2
    ;;
esac
