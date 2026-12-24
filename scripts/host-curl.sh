#!/usr/bin/env bash
# Not run yet: written on Windows, which has no host compiler for it.
# Builds the pinned curl (CURL_REF of build-libcurl-android.sh) for the host tests of the two bridges, so that their code
# for curl 8.20 and later is compiled there too. Needs git, cmake, a C compiler, and the OpenSSL and nghttp2 headers.
# Keep: the scripts and android jobs need it as long as the runner's libcurl is older than the pinned one.
# Usage: scripts/host-curl.sh <work dir>, then PATH=<work dir>/prefix/bin:$PATH LD_LIBRARY_PATH=<work dir>/prefix/lib
set -euo pipefail
[[ $# -eq 1 ]] || { echo "usage: $0 <work dir>" >&2; exit 2; }
ref=$(sed -n 's/^CURL_REF=\([0-9a-f]*\).*/\1/p' "$(dirname "$0")/build-libcurl-android.sh")
[[ -n "$ref" ]] || { echo "no CURL_REF in build-libcurl-android.sh" >&2; exit 1; }
mkdir -p "$1"
work=$(cd "$1" && pwd)
git init -q "$work/src"
git -C "$work/src" fetch -q --depth 1 https://github.com/curl/curl.git "$ref"
git -C "$work/src" checkout -q FETCH_HEAD
cmake -S "$work/src" -B "$work/build" -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$work/prefix" \
  -DCMAKE_INSTALL_LIBDIR=lib -DCURL_USE_OPENSSL=ON -DUSE_NGHTTP2=ON -DCURL_USE_LIBPSL=OFF -DBUILD_CURL_EXE=OFF \
  -DBUILD_TESTING=OFF
cmake --build "$work/build" --parallel
cmake --install "$work/build" > /dev/null
"$work/prefix/bin/curl-config" --version
