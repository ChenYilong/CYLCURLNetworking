#!/bin/bash
# Signs the released Maven artifacts and uploads them to Maven Central as one deployment, to be published by hand on
# central.sonatype.com. Usage: scripts/release/central.sh <version> [--bundle-only]
# Needs a GPG secret key (gpg asks for its passphrase) and, to upload, MAVEN_CENTRAL_USERNAME and
# MAVEN_CENTRAL_PASSWORD: a Central Portal user token. SIGNING_PASSWORD, if set, is the key's passphrase (CI).
set -euo pipefail
version=${1:?version}
root=$(cd "$(dirname "$0")/../.." && pwd)
work=$(mktemp -d /tmp/cylcentral.XXXXXX)
for artifact in cyl-curl-networking-cronet cyl-curl-networking-local-proxy cyl-curl-networking \
    cyl-curl-networking-engine-curl cyl-curl-networking-engine-cronet; do
  path=io/github/chenyilong/$artifact/$version
  mkdir -p "$work/bundle/$path"
  for file in "$root/Binaries/android/maven/$path/$artifact-$version"{.aar,.pom,.module,-sources.jar,-javadoc.jar}; do
    name=${file##*/}
    cp "$file" "$work/bundle/$path/"
    cp "$file.md5" "$file.sha1" "$work/bundle/$path/"
    if [[ "${2:-}" != --bundle-only ]]; then
      if [[ -n "${SIGNING_PASSWORD:-}" ]]; then
        printf '%s' "$SIGNING_PASSWORD" | gpg --batch --pinentry-mode loopback --passphrase-fd 0 \
          --armor --detach-sign --output "$work/bundle/$path/$name.asc" "$work/bundle/$path/$name"
      else
        gpg --armor --detach-sign --output "$work/bundle/$path/$name.asc" "$work/bundle/$path/$name"
      fi
    fi
  done
done
(cd "$work/bundle" && zip -qr "../bundle.zip" io)
echo "bundle: $work/bundle.zip"
[[ "${2:-}" != --bundle-only ]] || { unzip -l "$work/bundle.zip" | tail -1; exit 0; }
token=$(printf '%s:%s' "${MAVEN_CENTRAL_USERNAME:?}" "${MAVEN_CENTRAL_PASSWORD:?}" | base64)
printf 'header = "Authorization: Bearer %s"\n' "$token" |
  curl --fail -sS -K - -F "bundle=@$work/bundle.zip" \
    "https://central.sonatype.com/api/v1/publisher/upload?name=cyl-curl-networking-$version&publishingType=USER_MANAGED"
echo
echo "uploaded: check and publish it on https://central.sonatype.com/publishing/deployments"
