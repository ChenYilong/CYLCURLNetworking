#!/bin/bash
# CI runs it on Linux (ci.yml); DevEco and the emulator are what run.sh needs.
# Static checks of the HarmonyOS code on a computer without DevEco Studio (Linux or macOS): the ArkTS sources type-checked
# as TypeScript against hand-written shims, an ArkTS rule grep, the Node-API bridge built against Node.js and this
# computer's libcurl and run against server.py, JSON5 validity, shell syntax. Proves internal consistency only: the shims
# are written from memory, so the real SDK names and the ArkTS compiler rules still need run.sh.
# Usage: scripts/verify-harmonyos/host-check.sh   (needs node 20+ with its Node-API headers, tsc, clang++/c++, curl-config,
#        openssl, python3; env NODE_INCLUDE (default <node prefix>/include/node), TSC (default tsc on PATH))
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/../.." && pwd)
work=$(mktemp -d /tmp/cylverify.XXXXXX)
node_include=${NODE_INCLUDE:-$(dirname "$(dirname "$(command -v node)")")/include/node}
tsc=${TSC:-tsc}
failed=0
step() { echo "== $1"; }
fail() { echo "FAIL: $1"; failed=1; }

step "0. The rule for sending an upload again, the same header in both bridges"
cmp "$repo/android/cylnetworking-curl/src/main/cpp/cyl_resend.h" "$repo/packages/harmonyos/cyl_curl/src/main/cpp/cyl_resend.h" ||
  fail "cyl_resend.h differs between the bridges"
{ cc -Wall -Werror -I "$repo/packages/harmonyos/cyl_curl/src/main/cpp" "$here/host/resend_test.c" -o "$work/resend_test" &&
  "$work/resend_test"; } || fail "resend rule"

step "1. TypeScript type check (ets copied as ts)"
mkdir -p "$work/ts"
(cd "$repo" && find packages/harmonyos scripts/verify-harmonyos -name '*.ets' -not -name '._*' -not -path '*/node_modules/*' -print0) |
  while IFS= read -r -d '' f; do mkdir -p "$work/ts/$(dirname "$f")"; cp "$repo/$f" "$work/ts/${f%.ets}.ts"; done
cp -R "$repo/packages/harmonyos/cyl_curl/src/main/cpp/types" "$work/ts/native-types"
cp "$here"/host/shims/*.d.ts "$work/ts/"
# A default import of the real d.ts, as ArkTS does for `import curl from 'libcylcurlnapi.so'`.
printf "import * as ns from './native-types/libcylcurlnapi/index';\nexport default ns;\nexport * from './native-types/libcylcurlnapi/index';\n" > "$work/ts/native-default.ts"
printf "export const SERVER_IP: string = '127.0.0.1';\nexport const CA_PEM: string = '';\nexport const LIVE: boolean = false;\nexport const SLOW: boolean = false;\nexport const EMULATOR: boolean = false;\n" > "$work/ts/scripts/verify-harmonyos/VerifyConfig.ts"
cat > "$work/ts/tsconfig.json" <<'JSON'
{ "compilerOptions": { "strict": true, "noImplicitAny": true, "noEmit": true, "types": [], "target": "ES2020", "lib": ["ES2020"],
    "module": "ESNext", "moduleResolution": "Bundler", "skipLibCheck": false, "noImplicitOverride": true,
    "noUnusedLocals": true, "noImplicitReturns": true,
    "paths": { "cyl-curl-networking": ["./packages/harmonyos/cyl_cronet/Index.ts"],
               "cyl-curl-networking-engine-curl": ["./packages/harmonyos/cyl_curl/Index.ts"],
               "libcylcurlnapi.so": ["./native-default.ts"] } },
  "include": ["packages/**/*.ts", "scripts/**/*.ts", "*.d.ts", "native-default.ts"] }
JSON
if (cd "$work/ts" && "$tsc" -p tsconfig.json); then echo "pass"; else fail "tsc"; fi

step "2. ArkTS rule grep"
rules=(': any\b' ': unknown\b' '\bvar\b' 'for \(.* in ' '@ts-' '\.\.\.\{' 'const \{' 'const \[' '\bfunction\s*\(' 'globalThis')
sources=$(cd "$repo" && find packages/harmonyos scripts/verify-harmonyos -name '*.ets' -not -name '._*' -not -path '*/node_modules/*')
for r in "${rules[@]}"; do
  # shellcheck disable=SC2086  # $sources is a list of relative paths without spaces, split on purpose
  if (cd "$repo" && grep -n -E "$r" $sources); then fail "ArkTS rule: $r"; fi
done
echo "checked ${#rules[@]} patterns in $(echo "$sources" | wc -l | tr -d ' ') files"

step "3. Node-API bridge against Node.js and the host libcurl"
cxx=${CXX:-clang++}; command -v "$cxx" >/dev/null || cxx=c++
ext=node
linkflags=""; [[ "$(uname -s)" = Darwin ]] && linkflags="-undefined dynamic_lookup"  # the Node-API symbols come from the node binary
# shellcheck disable=SC2046,SC2086  # curl-config and linkflags print several flags
# -Wno-deprecated-declarations: Node 22+ marks napi_module_register deprecated, but OpenHarmony's Node-API registers modules
# that way (cyl_curl_napi.cpp), so the host build keeps it and still fails on every other warning.
# Which libcurl this is; with CYL_HOST_CURL_DIR set (scripts/host-curl.sh) it must be the pinned build.
"$here/../host-curl-check.sh" || fail "the host libcurl"
# Apple's curl-config prints unexpanded @...@ placeholders for the flags.
cflags=$(curl-config --cflags); libs=$(curl-config --libs)
case "$cflags $libs" in
  *@*) cflags=""; libs="-lcurl" ;;
  *) ;;
esac
# The flags are several words on purpose.
# shellcheck disable=SC2086
if "$cxx" -std=c++17 -shared -fPIC -Wall -Wextra -Werror -Wno-deprecated-declarations -I"$here/host" -I"$node_include" \
    "$repo/packages/harmonyos/cyl_curl/src/main/cpp/cyl_curl_napi.cpp" $cflags $libs $linkflags \
    -o "$work/cylcurlnapi.$ext"; then
  "$here/../host-curl-check.sh" "$work/cylcurlnapi.$ext" || fail "the libcurl the Node-API bridge loads"
  mkdir -p "$work/certs" && (cd "$work/certs" && bash "$repo/scripts/verify-ios/make-cert.sh" \
    && openssl req -x509 -newkey rsa:2048 -nodes -days 1 -subj "/CN=other root" -keyout other.key -out other.pem 2>/dev/null)
  port=$((20000 + RANDOM % 20000))
  python3 -I "$repo/scripts/verify-ios/server.py" "$port" "$work/certs/leaf.pem" "$work/certs/leaf.key" "$work/server.log" &
  server_pid=$!
  # A second server for the redirect across ports.
  python3 -I "$repo/scripts/verify-ios/server.py" "$((port + 1))" "$work/certs/leaf.pem" "$work/certs/leaf.key" "$work/server2.log" &
  server2_pid=$!
  for log in server.log server2.log; do  # the server's own "ready" line
    for _ in $(seq 50); do grep -q ready "$work/$log" 2>/dev/null && break; sleep 0.2; done
  done
  # On Linux the node process gets a resolver that hangs for one test name (host/slow_dns.c).
  slow_dns=()
  if [[ "$(uname -s)" = Linux ]]; then
    if cc -Wall -Werror -shared -fPIC "$here/host/slow_dns.c" -o "$work/slow_dns.so" -ldl; then
      slow_dns=("LD_PRELOAD=$work/slow_dns.so" "CYL_SLOW_DNS_LOG=$work/slow_dns.log")
      [[ -z "${CYL_HOST_CURL_DIR:-}" ]] || slow_dns+=("CYL_SLOW_DNS_REQUIRED=1")
    else
      fail "slow_dns.c does not build"
    fi
  fi
  NO_PROXY="*" no_proxy="*" env ${slow_dns[@]+"${slow_dns[@]}"} node "$here/host/curl-addon-test.mjs" "$work/cylcurlnapi.$ext" "$work/certs/ca.pem" "$work/certs/other.pem" \
    "$port" "$((port + 1))" || fail "addon test"
  kill "$server_pid" "$server2_pid" 2>/dev/null
  if grep -q LEAK "$work/server.log" "$work/server2.log"; then fail "LEAK in a server log"; fi
else
  fail "cyl_curl_napi.cpp does not build"
fi

step "4. JSON5"
for f in $(cd "$repo" && find packages/harmonyos -name '*.json5' -not -name '._*' -not -path '*/node_modules/*'); do
  if npx -y json5@2.2.3 --validate "$repo/$f" >/dev/null; then echo "ok $f"; else fail "json5 $f"; fi
done

step "5. Shell"
for f in scripts/build-libcurl-harmonyos.sh scripts/verify-harmonyos/run.sh scripts/verify-harmonyos/host-check.sh; do
  if bash -n "$repo/$f"; then echo "bash -n ok $f"; else fail "bash -n $f"; fi
done
if command -v shellcheck >/dev/null; then
  shellcheck -S warning "$repo"/scripts/build-libcurl-harmonyos.sh "$repo"/scripts/verify-harmonyos/*.sh || fail "shellcheck"
else
  echo "shellcheck not installed: not run"
fi

echo "work folder: $work (failed=$failed)"
exit $failed
