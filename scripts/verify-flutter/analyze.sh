#!/usr/bin/env bash
# `flutter analyze` on the Dart files under scripts/: they are templates that verify-flutter/run.sh and
# verify-bridge-reload/run.sh copy into a new app, so analyze them inside a copy of the plugin's example app.
# Usage: scripts/verify-flutter/analyze.sh   (env FLUTTER, default flutter on PATH). Needs no simulator.
set -euo pipefail
repo=$(cd "$(dirname "$0")/../.." && pwd)
flutter=${FLUTTER:-flutter}
work=$(mktemp -d "${TMPDIR:-/tmp}/cylanalyze.XXXXXX")
trap 'rm -rf "$work"' EXIT
(cd "$repo/packages/flutter" && tar --exclude='._*' --exclude=build --exclude=.dart_tool -cf - cyl_cronet) | tar -xf - -C "$work"
example="$work/cyl_cronet/example"
cp "$repo/scripts/verify-flutter/verify_test.dart" "$example/integration_test/"
cp "$repo/scripts/verify-flutter/restart_main.dart" "$example/lib/"
cp "$repo/scripts/verify-bridge-reload/main.dart" "$example/lib/bridge_reload_main.dart"
cd "$example"
"$flutter" pub get --enforce-lockfile
"$flutter" analyze
