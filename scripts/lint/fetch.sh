#!/usr/bin/env bash
# Sourced by the lint scripts: fetch <url> <sha256> <file> downloads over HTTPS only and checks the hash.
fetch() {
  local url=$1 sha=$2 out=$3
  curl -fsSL --proto '=https' --retry 3 -o "$out" "$url"
  echo "$sha  $out" | shasum -a 256 -c - > /dev/null || { echo "wrong SHA-256: $url" >&2; return 1; }
}
