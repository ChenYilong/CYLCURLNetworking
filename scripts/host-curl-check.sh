#!/usr/bin/env bash
# Prints which libcurl a host test is built against and will load: curl-config, the header, and the library that a
# small program linked with curl-config's flags really loads. With CYL_HOST_CURL_DIR set (the work dir of host-curl.sh) it
# fails unless all of them are the pinned build: the version of <dir>/expected-version, and the library under <dir>/prefix.
# Usage: scripts/host-curl-check.sh        (before compiling a bridge)
#        scripts/host-curl-check.sh <bridge library>   (after: also the libcurl that the bridge resolves, on Linux)
set -euo pipefail
dir=${CYL_HOST_CURL_DIR:-}
fail() { echo "host-curl-check.sh: FAIL: $*" >&2; exit 1; }
if [[ -n "$dir" ]]; then
  [[ -s "$dir/expected-version" ]] || fail "CYL_HOST_CURL_DIR=$dir has no expected-version (run scripts/host-curl.sh first)"
  want=$(cat "$dir/expected-version")
  prefix=$(cd "$dir/prefix" && pwd -P)
fi
say() { echo "host curl: $*"; }
config=$(command -v curl-config) || fail "no curl-config on PATH"
cfg_version=$(curl-config --version | sed 's/^libcurl //')
say "curl-config $config says $cfg_version"
if [[ -n "$dir" ]]; then
  [[ "$cfg_version" = "$want" ]] || fail "curl-config says $cfg_version, the pinned curl is $want"
  case "$(cd "$(dirname "$config")" && pwd -P)" in "$prefix"/*) ;; *) fail "curl-config is $config, not under $prefix" ;; esac
fi
cflags=$(curl-config --cflags); libs=$(curl-config --libs)
case "$cflags $libs" in *@*) cflags=""; libs="-lcurl" ;; *) ;; esac  # Apple's curl-config prints @...@ placeholders
tmp=$(mktemp -d "${TMPDIR:-/tmp}/cylhostcurl.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
cat > "$tmp/v.c" <<'C'
#include <curl/curl.h>
#include <stdio.h>
int main(void) {
  curl_version_info_data *d = curl_version_info(CURLVERSION_NOW);
  printf("header %s (%06x), library %s (%06x)\n", LIBCURL_VERSION, LIBCURL_VERSION_NUM, d->version, d->version_num);
  printf("%s\n%s\n", LIBCURL_VERSION, d->version);
  return LIBCURL_VERSION_NUM == d->version_num ? 0 : 3;
}
C
# shellcheck disable=SC2086  # the flags are several words
cc "$tmp/v.c" $cflags $libs -o "$tmp/v" || fail "cannot compile a program against curl-config's flags"
status=0
"$tmp/v" > "$tmp/out" || status=$?
head -n 1 "$tmp/out" | sed 's/^/host curl: /'
if [[ "$status" != 0 ]]; then
  [[ -z "$dir" ]] || fail "the header and the loaded library are different builds"
  say "warning: the header and the loaded library are different builds (not pinned, so not a failure)"
fi
if [[ -n "$dir" ]]; then
  [[ "$(sed -n 2p "$tmp/out")" = "$want" && "$(sed -n 3p "$tmp/out")" = "$want" ]] || fail "header or loaded library is not the pinned curl $want"
fi
if [[ $# -ge 1 && "$(uname -s)" = Linux ]]; then
  resolved=$(ldd "$1" | sed -n 's/^[[:space:]]*libcurl\.so[^ ]* => \([^ ]*\).*/\1/p')
  say "$1 loads $resolved"
  [[ -n "$resolved" ]] || fail "$1 does not link libcurl"
  if [[ -n "$dir" ]]; then
    case "$(cd "$(dirname "$resolved")" && pwd -P)" in "$prefix"/*) ;; *) fail "$1 loads $resolved, not a library under $prefix (is LD_LIBRARY_PATH set?)" ;; esac
  fi
fi
[[ -z "$dir" ]] || say "all of it is the pinned curl $want"
