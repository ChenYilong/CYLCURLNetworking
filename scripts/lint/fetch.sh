#!/usr/bin/env bash
# Sourced by the lint scripts: fetch <url> <sha256> <file> downloads over HTTPS only. <file> appears only when the
# SHA-256 matches; an unverified download is removed.
fetch() {
  local url=$1 sha=$2 out=$3
  if curl -fsSL --proto '=https' --retry 3 -o "$out.part" "$url" &&
    echo "$sha  $out.part" | shasum -a 256 -c - > /dev/null; then
    mv "$out.part" "$out"
  else
    rm -f "$out.part"
    echo "download failed or wrong SHA-256: $url" >&2
    return 1
  fi
}
