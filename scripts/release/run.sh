#!/bin/bash
# Releases one version of every package.
# Usage: scripts/release/run.sh prepare <version>   bump every manifest and publish the Android AARs into Binaries/
#        scripts/release/run.sh publish <version>   tag master and create the GitHub release (--yes to really do it)
# prepare needs JAVA_HOME (17), ANDROID_HOME (with NDK 27.2.12479018 for the libcurl engine) and GRADLE (8.14). publish needs gh, Node and DevEco Studio.
# Both steps refuse a version below the CYLTabBarController master podspec version (check-version-floor.py).
# publish: env CYL_RELEASE_CURL_HAR=1 also attaches the HarmonyOS libcurl engine HAR.
#        scripts/release/run.sh check-frozen   every file of Binaries/android/maven at a version tag (X.Y.Z) must be unchanged and
#   present in HEAD (git blob ids, no download; maven-metadata.xml and its checksums may change). It fetches the trees of the tags it
#   lacks from origin (with --depth=1 --filter=blob:none only in a shallow clone), so a shallow CI checkout is enough. Needs no version, no tools beyond git.
# Package registries (npm, pub.dev, ohpm, Maven Central) are not touched.
set -euo pipefail
step=${1:?prepare, publish or check-frozen}
if [[ $step = check-frozen ]]; then
  cd "$(dirname "$0")/../.."
  maven_dir=Binaries/android/maven
  work=$(mktemp -d "${TMPDIR:-/tmp}/cylfrozen.XXXXXX")
  trap 'rm -rf "$work"' EXIT
  # "blob-id<TAB>path" of every file of the Maven folder, without the metadata files, which every release rewrites.
  list() {
    local ref=$1
    git ls-tree -r "$ref" -- "$maven_dir" | awk -F'\t' '{ split($1, a, " "); print a[3] "\t" $2 }' | { grep -v '/maven-metadata.xml' || true; } | sort
  }
  list HEAD > "$work/head"
  [[ -s "$work/head" ]] || { echo "HEAD has no $maven_dir"; exit 1; }
  tags=$(git ls-remote --tags --refs origin | sed -n 's|.*refs/tags/\([0-9][0-9]*\.[0-9][0-9]*\.[0-9][0-9]*\)$|\1|p' | sort -V)
  [[ -n "$tags" ]] || { echo "origin lists no version tag"; exit 1; }
  status=0
  # Only a shallow clone fetches shallow and filtered: in a full clone --depth would turn it into a shallow one, and
  # --filter would turn it into a partial clone (remote.origin.promisor stays in its config).
  cheap=()
  [[ $(git rev-parse --is-shallow-repository) = false ]] || cheap=(--depth=1 --filter=blob:none)
  for tag in $tags; do
    if ! git rev-parse -q --verify "refs/tags/$tag^{tree}" > /dev/null; then
      # In a shallow clone the trees only (a few KB per tag): no AAR is downloaded, since the comparison needs the blob ids
      # and not the blobs. A full clone is fetched without a filter: what it lacks of the tag (AARs too, when the tag is not
      # on a fetched branch) is downloaded in full.
      git fetch -q ${cheap[@]+"${cheap[@]}"} --no-tags origin "refs/tags/$tag:refs/tags/$tag"
    fi
    list "refs/tags/$tag" > "$work/tag"
    # Lines of the tag that HEAD does not have: a changed file (same path, other id) or a missing one.
    comm -23 "$work/tag" "$work/head" > "$work/bad"
    if [[ -s "$work/bad" ]]; then
      status=1
      while IFS=$'\t' read -r _ path; do
        if awk -F'\t' -v p="$path" '$2 == p { found = 1 } END { exit !found }' "$work/head"; then echo "$tag: changed since the tag: $path"; else echo "$tag: missing since the tag: $path"; fi
      done < "$work/bad"
    else
      echo "$tag: $(wc -l < "$work/tag" | tr -d ' ') files, all as at the tag"
    fi
  done
  exit $status
fi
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
  grep -qF "This skill describes version $version" docs/instructions/skills/cylcurlnetworking/SKILL.md || { echo "the skill is not at $version"; exit 1; }
  if grep -rniE 'no release contains|unreleased|not released' docs/instructions/skills README.md; then
    echo "these texts still call released parts unreleased: update them (docs/Release.md)"; exit 1
  fi
  # The engines of the bridges come from this release alone: no pinned commit, no mavenLocal(), no text that says otherwise.
  ios_manifests=(packages/react-native/ios/Package.swift packages/flutter/cyl_cronet/ios/cyl_curl_networking/Package.swift)
  if grep -n 'revision: "' "${ios_manifests[@]}" || grep -n 'mavenLocal()' packages/react-native/android/build.gradle \
      packages/flutter/cyl_cronet/android/build.gradle.kts; then
    echo "the engines branch of a bridge still pins a commit or reads mavenLocal(): run prepare (docs/Release.md)"; exit 1
  fi
  if grep -niE 'not in release|pinned commit of master' docs/Usage-ReactNative.md docs/Usage-Flutter.md \
      packages/flutter/cyl_cronet/README.md "${ios_manifests[@]}" docs/instructions/skills/cylcurlnetworking/references/react-native.md \
      docs/instructions/skills/cylcurlnetworking/references/flutter.md; then
    echo "these texts still say the bridge engines are not released: update them (docs/Release.md)"; exit 1
  fi
  [[ -e "$maven/cyl-curl-networking-cronet/$version/cyl-curl-networking-cronet-$version.aar" ]]
  notes=$(mktemp /tmp/cylrelease-notes.XXXXXX)
  awk -v v="## $version" 'index($0, v) == 1 {on = 1; next} /^## / {on = 0} on' CHANGELOG.md > "$notes"
  [[ -s "$notes" ]] || { echo "CHANGELOG.md has no '## $version' section"; exit 1; }
  work=$(mktemp -d /tmp/cylrelease.XXXXXX)
  for package in react-native miniprogram; do
    rsync -a --exclude '._*' --exclude node_modules --exclude .build "packages/$package/" "$work/$package/"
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
