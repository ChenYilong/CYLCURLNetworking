#!/usr/bin/env bash
# Build Binaries/ios/libcurl-HTTP2.xcframework (curl with SecureTransport and nghttp2) from source.
# Keep: rerun to upgrade curl or nghttp2 (change the refs below).
# Usage: scripts/build-libcurl.sh <work dir>   (needs cmake and Xcode; the work dir is emptied; env JOBS, default 8)
#        scripts/build-libcurl.sh --check-patch <work dir>   (only fetches curl, applies the patch and checks it; no Xcode)
# Source paths are mapped away, so the archives carry no local folder names.
set -euo pipefail

CURL_REF=e84766b621302deca6061aa5687a24e73bfaabbe # curl-8_24_0
NGHTTP2_REF=80dcb8140af050fac91a7e6af4fc6dd013404bd1 # v1.71.0
IOS_MIN=15.0
# curl 8.15 removed the Secure Transport TLS backend; libcurl-sectransp.patch beside this script restores it
# (from EMASCurl, Apache-2.0; see its header). Port it again when CURL_REF changes.
JOBS=${JOBS:-8}

repo="$(cd "$(dirname "$0")/.." && pwd)"
check_only=0
if [[ ${1:-} == --check-patch ]]; then check_only=1; shift; fi
[[ $# -eq 1 ]] || { echo "usage: $0 [--check-patch] <work dir>" >&2; exit 2; }
mkdir -p "$1"
work="$(cd "$1" && pwd -P)"
rm -rf "$work/curl" "$work/nghttp2" "$work/out"

fetch() { # <name> <url> <commit>
    local name=$1 url=$2 commit=$3
    git init -q "$work/$name"
    git -C "$work/$name" fetch -q --depth 1 "$url" "$commit"
    git -C "$work/$name" checkout -q FETCH_HEAD
}
fetch curl https://github.com/curl/curl.git "$CURL_REF"
git -C "$work/curl" apply "$repo/scripts/libcurl-sectransp.patch"
# Three behaviours this library needs and upstream does not have; a port of the patch must not lose them.
grep -q 'Curl_is_ipv4addr(item->hostname)' "$work/curl/lib/vdns/asyn-thrdd.c" \
    && grep -q 'queries |= (uint8_t)(async->dns_queries & CURL_DNSQ_A)' "$work/curl/lib/vdns/asyn-thrdd.c" \
    || { echo "the patched curl lacks the AF_UNSPEC lookup of IPv4 literals (NAT64)" >&2; exit 1; }
grep -q 'STRING_SSL_PINNEDPUBLICKEY_PROXY' "$work/curl/lib/vtls/sectransp.c" \
    || { echo "the patched curl lacks the separate pin of an HTTPS proxy" >&2; exit 1; }
# Upstream sets the pin for the first origin only (the statement is split over two lines) and clears it for the others.
! grep -q 'ssl_origin->pinned_key = NULL' "$work/curl/lib/vtls/vtls_config.c" \
    && grep -q 'ssl_origin->pinned_key = ssl_easy_steal(data, STRING_SSL_PINNEDPUBLICKEY);' "$work/curl/lib/vtls/vtls_config.c" \
    || { echo "the patched curl lacks the pin on every redirect hop" >&2; exit 1; }
if [[ $check_only -eq 1 ]]; then echo "curl $CURL_REF: the patch applies and the three checks pass"; exit 0; fi
fetch nghttp2 https://github.com/nghttp2/nghttp2.git "$NGHTTP2_REF"

for slice in iphoneos:arm64 iphonesimulator:arm64 iphonesimulator:x86_64; do
    sdk=${slice%:*}; arch=${slice#*:}
    out="$work/out/$sdk-$arch"
    common=(-DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_SYSROOT="$(xcrun -sdk "$sdk" --show-sdk-path)"
        -DCMAKE_OSX_ARCHITECTURES="$arch" -DCMAKE_OSX_DEPLOYMENT_TARGET="$IOS_MIN"
        -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$out"
        -DCMAKE_C_FLAGS="-ffile-prefix-map=$work=.")

    cmake -S "$work/nghttp2" -B "$out/build-nghttp2" "${common[@]}" \
        -DENABLE_LIB_ONLY=ON -DBUILD_STATIC_LIBS=ON -DBUILD_SHARED_LIBS=OFF -DBUILD_TESTING=OFF > "$work/cmake-$sdk-$arch.log"
    cmake --build "$out/build-nghttp2" --target install -j"$JOBS" >> "$work/cmake-$sdk-$arch.log"

    cmake -S "$work/curl" -B "$out/build-curl" "${common[@]}" \
        -DBUILD_SHARED_LIBS=OFF -DBUILD_TESTING=OFF -DBUILD_CURL_EXE=OFF -DBUILD_LIBCURL_DOCS=OFF \
        -DHAVE_PIPE2=0 -DCURL_DISABLE_LDAP=ON -DCURL_ZLIB=ON -DCURL_USE_LIBPSL=OFF -DUSE_LIBIDN2=OFF \
        -DCURL_USE_LIBSSH2=OFF -DCURL_BROTLI=OFF -DCURL_ZSTD=OFF \
        -DCURL_USE_SECTRANSP=ON -DCURL_USE_OPENSSL=OFF -DUSE_NGHTTP2=ON \
        -DNGHTTP2_INCLUDE_DIR="$out/include" -DNGHTTP2_LIBRARY="$out/lib/libnghttp2.a" >> "$work/cmake-$sdk-$arch.log"
    grep -q 'Protocols:.*https' "$work/cmake-$sdk-$arch.log" || { echo "curl configured without TLS" >&2; exit 1; }
    cmake --build "$out/build-curl" --target install -j"$JOBS" >> "$work/cmake-$sdk-$arch.log"
    libtool -static -o "$out/libcurl-all.a" "$out/lib/libcurl.a" "$out/lib/libnghttp2.a"
done

mkdir -p "$work/out/device" "$work/out/sim"
cp "$work/out/iphoneos-arm64/libcurl-all.a" "$work/out/device/libcurl.a"
lipo -create "$work/out/iphonesimulator-arm64/libcurl-all.a" "$work/out/iphonesimulator-x86_64/libcurl-all.a" \
    -output "$work/out/sim/libcurl.a"
strip -S "$work/out/device/libcurl.a" "$work/out/sim/libcurl.a"

xcodebuild -create-xcframework \
    -library "$work/out/device/libcurl.a" -headers "$work/out/iphoneos-arm64/include" \
    -library "$work/out/sim/libcurl.a" -headers "$work/out/iphonesimulator-arm64/include" \
    -output "$work/out/libcurl-HTTP2.xcframework"
# nghttp2's headers are not part of the framework's interface.
rm -rf "$work/out/libcurl-HTTP2.xcframework"/*/Headers/nghttp2

if strings "$work"/out/libcurl-HTTP2.xcframework/*/libcurl.a | grep -E '/Users/|/Volumes/'; then
    echo "local paths are left in the archive" >&2
    exit 1
fi
rm -rf "$repo/Binaries/ios/libcurl-HTTP2.xcframework"
cp -R "$work/out/libcurl-HTTP2.xcframework" "$repo/Binaries/ios/"
echo "written: Binaries/ios/libcurl-HTTP2.xcframework"
