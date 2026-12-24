#!/bin/bash
# Releases one version of every package.
# Usage: scripts/release/run.sh prepare <version>   bump every manifest and publish the Android AARs into Binaries/
#        scripts/release/run.sh publish <version>   tag master and create the GitHub release (--yes to really do it)
# prepare needs JAVA_HOME (17), ANDROID_HOME (with NDK 27.2.12479018 for the libcurl engine) and GRADLE (8.14). publish needs gh, Node and DevEco Studio.
# Both steps refuse a version below the CYLTabBarController master podspec version (check-version-floor.py).
# publish: env CYL_RELEASE_CURL_HAR=1 also attaches the HarmonyOS libcurl engine HAR.
# Package registries (npm, pub.dev, ohpm, Maven Central) are not touched.
set -euo pipefail
step=${1:?prepare or publish}
version=${2:?version, for example 0.2.0}
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "not a version: $version"; exit 1; }
root=$(cd "$(dirname "$0")/../.." && pwd)
cd "$root"
# The version must be >= the version of CYLTabBarController on its master branch (every platform shares it).
python3 -I "$root/scripts/release/check-version-floor.py" "$version"
maven=Binaries/android/maven/io/github/chenyilong

case $step in
prepare)
  : "${JAVA_HOME:?}" "${ANDROID_HOME:?}" "${GRADLE:?}"
  [[ ! -e "$maven/cyl-curl-networking-cronet/$version" ]] || { echo "$version is already published in Binaries/"; exit 1; }
  python3 -I "$root/scripts/release/bump.py" "$version"
  # Gradle fails on the ._* files of an exFAT volume, so build from a copy and bring the artifacts back.
  work=$(mktemp -d /tmp/cylrelease.XXXXXX)
  rsync -a --exclude '._*' --exclude build --exclude .gradle android Binaries third-party-licenses "$work/"
  (cd "$work/android" && "$GRADLE" --no-daemon -q \
    :cylcronet:publishReleasePublicationToRepoRepository :cyllocalproxy:publishReleasePublicationToRepoRepository \
    :cylnetworking:publishReleasePublicationToRepoRepository :cylnetworking-curl:publishReleasePublicationToRepoRepository \
    :cylnetworking-cronet:publishReleasePublicationToRepoRepository)
  mkdir -p "$maven"
  rsync -a "$work/$maven/" "$maven/"
  for artifact in cyl-curl-networking-cronet cyl-curl-networking-local-proxy cyl-curl-networking \
      cyl-curl-networking-engine-curl cyl-curl-networking-engine-cronet; do
    grep -q "<release>$version</release>" "$maven/$artifact/maven-metadata.xml"
  done
  aar="$maven/cyl-curl-networking-engine-curl/$version/cyl-curl-networking-engine-curl-$version.aar"
  # Java resources of a library are inside the AAR's classes.jar.
  unzip -p "$aar" classes.jar > "$work/classes.jar"
  entries=$(unzip -Z1 "$work/classes.jar")
  for licence in curl-COPYING curl-ISC.txt openssl-LICENSE.txt nghttp2-COPYING nghttp2-sfparse.txt nghttp3-COPYING ngtcp2-COPYING; do
    grep -qx "META-INF/licenses/cylcurl/$licence" <<< "$entries" || { echo "the libcurl AAR lacks $licence"; exit 1; }
  done
  manifest=$(unzip -p "$maven/cyl-curl-networking-cronet/$version/cyl-curl-networking-cronet-$version.aar" AndroidManifest.xml)
  for permission in INTERNET ACCESS_NETWORK_STATE; do
    grep -q "android.permission.$permission" <<< "$manifest" || { echo "the AAR lacks $permission"; exit 1; }
  done
  rm -rf "$work"
  echo "prepared $version: review, update CHANGELOG.md and the texts that call the bridge engines unreleased (docs/Release.md), run the verify scripts, merge to master"
  ;;
publish)
  [[ "$(git branch --show-current)" = master ]] || { echo "publish from master"; exit 1; }
  [[ -z "$(git status --porcelain)" ]] || { echo "the tree is not clean"; exit 1; }
  git fetch -q origin
  [[ "$(git rev-parse HEAD)" = "$(git rev-parse origin/master)" ]] || { echo "master differs from origin"; exit 1; }
  [[ -z "$(git tag -l "$version")" ]] || { echo "tag $version exists; release a new version instead"; exit 1; }
  grep -q "\"version\": \"$version\"" packages/react-native/package.json
  grep -q "\"version\": \"$version\"" .claude-plugin/plugin.json || { echo "plugin.json is not at $version"; exit 1; }
  grep -qF "This skill describes version $version" skills/cylcurlnetworking/SKILL.md || { echo "the skill is not at $version"; exit 1; }
  if grep -rniE 'no release contains|unreleased|not released' skills README.md; then
    echo "these texts still call released parts unreleased: update them (docs/Release.md)"; exit 1
  fi
  # The engines of the bridges come from this release alone: no pinned commit, no mavenLocal(), no text that says otherwise.
  ios_manifests=(packages/react-native/ios/Package.swift packages/flutter/cyl_cronet/ios/cyl_curl_networking/Package.swift)
  if grep -n 'revision: "' "${ios_manifests[@]}" || grep -n 'mavenLocal()' packages/react-native/android/build.gradle \
      packages/flutter/cyl_cronet/android/build.gradle.kts; then
    echo "the engines branch of a bridge still pins a commit or reads mavenLocal(): run prepare (docs/Release.md)"; exit 1
  fi
  if grep -niE 'not in release|pinned commit of master' docs/Usage-ReactNative.md docs/Usage-Flutter.md \
      packages/flutter/cyl_cronet/README.md "${ios_manifests[@]}" skills/cylcurlnetworking/references/react-native.md \
      skills/cylcurlnetworking/references/flutter.md; then
    echo "these texts still say the bridge engines are not released: update them (docs/Release.md)"; exit 1
  fi
  [[ -e "$maven/cyl-curl-networking-cronet/$version/cyl-curl-networking-cronet-$version.aar" ]]
  notes=$(mktemp /tmp/cylrelease-notes.XXXXXX)
  awk -v v="## $version" 'index($0, v) == 1 {on = 1; next} /^## / {on = 0} on' CHANGELOG.md > "$notes"
  [[ -s "$notes" ]] || { echo "CHANGELOG.md has no '## $version' section"; exit 1; }
  work=$(mktemp -d /tmp/cylrelease.XXXXXX)
  for package in react-native miniprogram; do
    rsync -a --exclude '._*' --exclude node_modules "packages/$package/" "$work/$package/"
    (cd "$work/$package" && npm pack --ignore-scripts --pack-destination "$work" > /dev/null)
  done
  if ! "$root/scripts/verify-harmonyos/run.sh" > "$work/harmony.log" 2>&1; then
    tail -n 40 "$work/harmony.log"
    echo "the HarmonyOS build failed: full log $work/harmony.log"
    exit 1
  fi
  har=$(sed -n 's/^work folder: //p' "$work/harmony.log")
  cp "$har/cyl_cronet/build/default/outputs/default/cyl_cronet.har" "$work/cyl-curl-networking-$version.har"
  # The libcurl engine's HAR is opt-in (CYL_RELEASE_CURL_HAR=1): arm64-v8a has not run on a device, and its
  # oh-package.json5 must name a cyl-curl-networking version that has the client API.
  if [[ "${CYL_RELEASE_CURL_HAR:-0}" = 1 ]]; then
    cp "$har/cyl_curl/build/default/outputs/default/cyl_curl.har" "$work/cyl-curl-networking-engine-curl-$version.har"
  fi
  assets=("$work"/*.tgz "$work"/*.har)
  printf 'release %s from %s\n' "$version" "$(git rev-parse --short HEAD)"
  printf 'asset %s\n' "${assets[@]##*/}"
  if [[ "${3:-}" != --yes ]]; then echo "dry run: add --yes to tag and publish"; exit 0; fi
  git tag -a "$version" -m "$version"
  git push -q https://github.com/ChenYilong/CYLCURLNetworking.git "refs/tags/$version"
  gh release create "$version" "${assets[@]}" --repo ChenYilong/CYLCURLNetworking --title "$version" \
    --notes-file "$notes" --verify-tag
  ;;
*) echo "prepare or publish"; exit 1 ;;
esac
