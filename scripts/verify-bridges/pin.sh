#!/bin/bash
# Resolves the iOS manifests of the React Native module and the Flutter plugin from GitHub with the pin as written, once
# per engine (CYL_NETWORKING_ENGINES=libcurl and =cronet), in a fresh SwiftPM cache and scratch folder. It fails when the
# pin (a commit, or the exact version of a release) is not on GitHub or has no `CYLBridgeClient` product, which neither verify-react-native nor verify-flutter
# can see: they replace the pin with the working copy. No simulator, no Xcode build; needs git access to GitHub.
# Usage: scripts/verify-bridges/pin.sh [libcurl|cronet]   (default: both). Env CYL_PIN=<commit> uses that commit
# in place of the exact version or revision in the manifests: before the tag of a release exists, give the pushed commit; or give a
# wrong one to see the check fail (the manifests in the working copy stay as they are).
# Env CYL_PIN_FALLBACK=<pushed commit> (CI: the head of the pull request): the pin is used as written, except an exact
# version whose tag GitHub does not have yet (a release pull request); then that commit is used. A revision that is not on
# GitHub, and a tag list that cannot be read, stay errors. It prints which of the two it used and why.
# A git or SwiftPM command that could not reach GitHub is run again, up to 3 times (pauses 30 s and 60 s; env CYL_PIN_PAUSE,
# seconds); any other failure, a wrong pin included, fails at once.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/../.." && pwd)
case "${1:-both}" in
  both) traits=(libcurl cronet) ;;
  libcurl | cronet) traits=("$1") ;;
  *) echo "usage: pin.sh [libcurl|cronet]"; exit 2 ;;
esac
work=$(mktemp -d /tmp/cylpin.XXXXXX)
trap 'rm -rf "$work"' EXIT

# <log file> <command...>: runs the command with its output in the log, again when the log names a network failure.
network() {
  local log=$1 try rc
  shift
  for try in 1 2 3; do
    rc=0
    "$@" > "$log" 2>&1 || rc=$?
    [[ $rc != 0 && $try != 3 ]] || break
    grep -qE 'Could not resolve host|Failed to connect|Couldn.t connect|Connection (timed out|reset)|Operation timed out|returned error: (429|5[0-9][0-9])|early EOF|RPC failed' "$log" || break
    echo "  GitHub was not reached (try $try of 3), again in $((try * ${CYL_PIN_PAUSE:-30})) s"
    sleep $((try * ${CYL_PIN_PAUSE:-30}))
  done
  return $rc
}

# A package with empty library products: the manifests list them as dependencies, but only the GitHub one is under test.
stub() {   # <package name> <product>...
  local name=$1; shift
  mkdir -p "$work/stubs/$name"
  {
    echo "// swift-tools-version: 5.9"
    echo "import PackageDescription"
    echo "let package = Package(name: \"$name\", platforms: [.iOS(.v15)], products: ["
    for product in "$@"; do echo "  .library(name: \"$product\", targets: [\"$product\"]),"; done
    echo "], targets: ["
    for product in "$@"; do echo "  .target(name: \"$product\"),"; done
    echo "])"
  } > "$work/stubs/$name/Package.swift"
  for product in "$@"; do
    mkdir -p "$work/stubs/$name/Sources/$product"
    echo "public let stub = 0" > "$work/stubs/$name/Sources/$product/Stub.swift"
  done
}
stub ReactNative ReactHeaders ReactNativeHeaders ReactNativeDependenciesHeaders
stub React-GeneratedCode ReactAppHeaders
stub FlutterFramework FlutterFramework

# <name> <manifest folder> <target that only exists when the engines are on> <path dependencies: package=stub ...>
check() {
  local name=$1 source=$2 engines_target=$3 trait=$4 manifest dir pin checkout
  shift 4
  dir="$work/$name-$trait"
  mkdir -p "$dir"
  rsync -a --exclude '._*' --exclude .build "$repo/$source/" "$dir/"
  manifest="$dir/Package.swift"
  for dependency in "$@"; do
    sed -i '' "s|\\(.package(name: \"${dependency%%=*}\", path: \\)\"[^\"]*\"|\\1\"$work/stubs/${dependency##*=}\"|" "$manifest"
    grep -q "$work/stubs/${dependency##*=}" "$manifest" || { echo "$name: the path of ${dependency%%=*} was not replaced"; return 1; }
  done
  # The manifests hold `exact: "<version>"` in a release and `revision: "<commit>"` between releases.
  pin=$(sed -n -E 's/.*(revision|exact): "([0-9a-f.]+)".*/\2/p' "$manifest" | head -n 1)
  [[ -n "$pin" ]] || { echo "$name: no pinned revision or version in the manifest"; return 1; }
  local use=${CYL_PIN:-}
  if [[ -z "$use" && -n "${CYL_PIN_FALLBACK:-}" ]]; then
    if ! grep -q 'exact: "' "$manifest"; then
      echo "$name: using the pin as written ($pin): it is a revision, which has no fallback"
    else
      local found=0
      network "$dir/tags.log" git ls-remote --exit-code --tags https://github.com/ChenYilong/CYLCURLNetworking.git "refs/tags/$pin" || found=$?
      case $found in
        0) echo "$name: using the pin as written ($pin): GitHub has the tag" ;;
        2) use=$CYL_PIN_FALLBACK; echo "$name: using commit $use instead of $pin: GitHub has no tag $pin yet" ;;
        *) cat "$dir/tags.log"; echo "$name: cannot read the tags on GitHub (git ls-remote exit $found)"; return 1 ;;
      esac
    fi
  fi
  if [[ -n "$use" ]]; then
    sed -i '' -E "s/(revision|exact): \"[0-9a-f.]+\"/revision: \"$use\"/" "$manifest"
    pin=$use
  fi
  echo "== $name, CYL_NETWORKING_ENGINES=$trait, pin $pin"
  local options=(--package-path "$dir" --cache-path "$work/cache" --scratch-path "$dir/.build" --disable-sandbox)
  network "$dir/resolve.log" env CYL_NETWORKING_ENGINES=$trait swift package "${options[@]}" resolve \
    || { tail -5 "$dir/resolve.log"; echo "$name: resolving the pin failed"; return 1; }
  grep -q "$pin" "$dir/Package.resolved" || { echo "$name: Package.resolved does not hold $pin"; return 1; }
  # describe does not stop at a product that the pinned commit lacks, so look at the products of the checkout itself.
  checkout="$dir/.build/checkouts/CYLCURLNetworking"
  swift package --package-path "$checkout" dump-package > "$dir/pinned.json" 2> "$dir/pinned.log" \
    || { tail -5 "$dir/pinned.log"; echo "$name: the manifest of the pinned commit does not load"; return 1; }
  while read -r product; do
    python3 - "$dir/pinned.json" "$product" <<'PY' || { echo "$name: the pinned commit has no product $product"; return 1; }
import json, sys
products = {p["name"] for p in json.load(open(sys.argv[1]))["products"]}
sys.exit(0 if sys.argv[2] in products else 1)
PY
    echo "  product $product: present"
  done < <(sed -n 's/.*\.product(name: "\([A-Za-z]*\)", package: "CYLCURLNetworking").*/\1/p' "$manifest")
  CYL_NETWORKING_ENGINES=$trait swift package "${options[@]}" describe --type json > "$dir/describe.json" 2> "$dir/describe.log" \
    || { tail -5 "$dir/describe.log"; echo "$name: the package graph does not load"; return 1; }
  grep -q "\"$engines_target\"" "$dir/describe.json" || { echo "$name: no target $engines_target: the engines are not on"; return 1; }
  echo "ok: $name resolved $pin with the engines on ($trait)"
}

status=0
for trait in "${traits[@]}"; do
  check react-native packages/react-native/ios CylCurlNetworkingReactNativeEngines "$trait" \
    ReactNative=ReactNative React-GeneratedCode=React-GeneratedCode || status=1
  check flutter packages/flutter/cyl_cronet/ios/cyl_curl_networking cyl_http_client "$trait" \
    FlutterFramework=FlutterFramework || status=1
done
[[ $status == 0 ]] && echo "Bridge pin check PASSED (${traits[*]})" || echo "Bridge pin check FAILED"
exit $status
