#!/usr/bin/env bash
# Builds the pinned curl (CURL_REF of build-libcurl-android.sh) for the host tests of the two bridges, so that their code
# for curl 8.20 and later is compiled and run there too. Needs git, cmake, a C compiler, and the OpenSSL and nghttp2 headers.
# Keep: the scripts and android jobs need it as long as the runner's libcurl is older than the pinned one.
# Usage: scripts/host-curl.sh <work dir>
#   Then: export CYL_HOST_CURL_DIR=<work dir> PATH=<work dir>/prefix/bin:$PATH LD_LIBRARY_PATH=<work dir>/prefix/lib
#   verify-android/curl-host.sh and verify-harmonyos/host-check.sh call host-curl-check.sh, which with CYL_HOST_CURL_DIR set
#   fails unless curl-config, the header, the library the bridge links and the library it loads are this build.
# A work dir that already holds a build of the same ref is reused (CI caches it).
set -euo pipefail
[[ $# -eq 1 ]] || { echo "usage: $0 <work dir>" >&2; exit 2; }
here=$(cd "$(dirname "$0")" && pwd)
ref=$(sed -n 's/^CURL_REF=\([0-9a-f]*\).*/\1/p' "$here/build-libcurl-android.sh")
[[ ${#ref} -eq 40 ]] || { echo "host-curl.sh: no 40-digit CURL_REF in build-libcurl-android.sh" >&2; exit 1; }
mkdir -p "$1"
work=$(cd "$1" && pwd)
for tool in git cmake cc; do
  command -v "$tool" > /dev/null || { echo "host-curl.sh: $tool is not installed" >&2; exit 1; }
done
if [[ "$(cat "$work/built-ref" 2> /dev/null)" = "$ref" && -s "$work/expected-version" && -x "$work/prefix/bin/curl-config" ]]; then
  echo "host-curl.sh: reusing the build of $ref in $work: curl $(cat "$work/expected-version")"
  exit 0
fi
rm -rf "$work/src" "$work/build" "$work/prefix" "$work/built-ref" "$work/expected-version"
start=$SECONDS
git init -q "$work/src"
fetched=false
for attempt in 1 2 3; do
  if git -C "$work/src" fetch -q --depth 1 https://github.com/curl/curl.git "$ref"; then fetched=true; break; fi
  echo "host-curl.sh: fetching curl $ref from github.com failed (try $attempt of 3)" >&2
  [[ "$attempt" = 3 ]] || sleep 10
done
[[ "$fetched" = true ]] || { echo "host-curl.sh: could not download curl $ref from https://github.com/curl/curl.git; the host tests need it" >&2; exit 1; }
git -C "$work/src" checkout -q FETCH_HEAD
[[ "$(git -C "$work/src" rev-parse HEAD)" = "$ref" ]] || { echo "host-curl.sh: the checkout is not $ref" >&2; exit 1; }
# The version the pinned source has, which the host tests must then see (it is a DEV version at some commits).
version=$(sed -n 's/^#define LIBCURL_VERSION "\(.*\)"$/\1/p' "$work/src/include/curl/curlver.h")
[[ -n "$version" ]] || { echo "host-curl.sh: no LIBCURL_VERSION in curlver.h" >&2; exit 1; }
cmake -S "$work/src" -B "$work/build" -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$work/prefix" \
  -DCMAKE_INSTALL_LIBDIR=lib -DBUILD_SHARED_LIBS=ON -DCURL_USE_OPENSSL=ON -DUSE_NGHTTP2=ON -DCURL_USE_LIBPSL=OFF \
  -DCURL_USE_LIBSSH2=OFF -DUSE_LIBIDN2=OFF -DCURL_DISABLE_LDAP=ON -DCURL_BROTLI=OFF -DCURL_ZSTD=OFF \
  -DBUILD_CURL_EXE=OFF -DBUILD_TESTING=OFF -DBUILD_LIBCURL_DOCS=OFF -DBUILD_MISC_DOCS=OFF -DENABLE_CURL_MANUAL=OFF
cmake --build "$work/build" --parallel
cmake --install "$work/build" > /dev/null
[[ -x "$work/prefix/bin/curl-config" ]] || { echo "host-curl.sh: the build installed no curl-config" >&2; exit 1; }
# CMake turns HTTP/2 off without an error when nghttp2 is not found; the host tests need HTTP/2 and libz.
features=$("$work/prefix/bin/curl-config" --features)
for feature in HTTP2 libz; do
  printf '%s\n' "$features" | grep -qx "$feature" || {
    echo "host-curl.sh: the built curl lacks $feature (features: $(echo $features)); install nghttp2 and zlib development files and build again" >&2
    exit 1
  }
done
echo "$version" > "$work/expected-version"
echo "$ref" > "$work/built-ref"
echo "host-curl.sh: built curl $version ($ref) in $((SECONDS - start)) s; curl-config says: $("$work/prefix/bin/curl-config" --version)"
