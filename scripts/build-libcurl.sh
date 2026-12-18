#!/usr/bin/env bash
# Build Binaries/ios/libcurl-HTTP2.xcframework (curl with SecureTransport and nghttp2) from source.
# Keep: rerun to upgrade curl or nghttp2 (change the refs below).
# Usage: scripts/build-libcurl.sh <work dir>   (needs cmake and Xcode; the work dir is emptied)
# Source paths are mapped away, so the archives carry no local folder names.
set -euo pipefail

CURL_REF=400fffa90f30c7a2dc762fa33009d24851bd2016
NGHTTP2_REF=526ff38e0249acbcc4d0e8958c12cdeae9960cfe
IOS_MIN=15.0
# curl 8.15 removed the Secure Transport TLS backend; EMASCurl's patch (Apache-2.0) restores it.
PATCH_URL=https://raw.githubusercontent.com/aliyun/alicloud-ios-sdk-emascurl/57338224ec27057e610accf9fb0d57e5f7d46cd5/patches/0001-Secure-Transport-TLS-8.15.0.patch

repo="$(cd "$(dirname "$0")/.." && pwd)"
[[ $# -eq 1 ]] || { echo "usage: $0 <work dir>" >&2; exit 2; }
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
fetch nghttp2 https://github.com/nghttp2/nghttp2.git "$NGHTTP2_REF"
curl -fsSL --proto '=https' --proto-redir '=https' --tlsv1.2 "$PATCH_URL" -o "$work/sectransp.patch"
git -C "$work/curl" apply "$work/sectransp.patch"

for slice in iphoneos:arm64 iphonesimulator:arm64 iphonesimulator:x86_64; do
    sdk=${slice%:*}; arch=${slice#*:}
    out="$work/out/$sdk-$arch"
    common=(-DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_SYSROOT="$(xcrun -sdk "$sdk" --show-sdk-path)"
        -DCMAKE_OSX_ARCHITECTURES="$arch" -DCMAKE_OSX_DEPLOYMENT_TARGET="$IOS_MIN"
        -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$out"
        -DCMAKE_C_FLAGS="-ffile-prefix-map=$work=.")

    cmake -S "$work/nghttp2" -B "$out/build-nghttp2" "${common[@]}" \
        -DENABLE_LIB_ONLY=ON -DBUILD_STATIC_LIBS=ON -DBUILD_SHARED_LIBS=OFF -DBUILD_TESTING=OFF > "$work/cmake-$sdk-$arch.log"
    cmake --build "$out/build-nghttp2" --target install -j8 >> "$work/cmake-$sdk-$arch.log"

    cmake -S "$work/curl" -B "$out/build-curl" "${common[@]}" \
        -DBUILD_SHARED_LIBS=OFF -DBUILD_TESTING=OFF -DBUILD_CURL_EXE=OFF -DBUILD_LIBCURL_DOCS=OFF \
        -DHAVE_PIPE2=0 -DCURL_DISABLE_LDAP=ON -DCURL_ZLIB=ON -DCURL_USE_LIBPSL=OFF -DUSE_LIBIDN2=OFF \
        -DCURL_USE_LIBSSH2=OFF -DCURL_BROTLI=OFF -DCURL_ZSTD=OFF \
        -DCURL_USE_SECTRANSP=ON -DCURL_USE_OPENSSL=OFF -DUSE_NGHTTP2=ON \
        -DNGHTTP2_INCLUDE_DIR="$out/include" -DNGHTTP2_LIBRARY="$out/lib/libnghttp2.a" >> "$work/cmake-$sdk-$arch.log"
    grep -q 'Protocols:.*https' "$work/cmake-$sdk-$arch.log" || { echo "curl configured without TLS" >&2; exit 1; }
    cmake --build "$out/build-curl" --target install -j8 >> "$work/cmake-$sdk-$arch.log"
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
