#!/usr/bin/env bash
# Build Binaries/android/libcurl (libcylcurl.so per ABI: curl with OpenSSL, nghttp2 and the NDK's zlib, plus headers).
# Keep: rerun to upgrade curl, nghttp2 or OpenSSL (change the refs below). curl may be newer than in build-libcurl.sh (iOS).
# Env ABIS (a subset, for example ABIS=x86) rebuilds only those ABIs and leaves the other binaries untouched.
# Usage: ANDROID_NDK_HOME=<NDK r27+> scripts/build-libcurl-android.sh <work dir>   (needs cmake, make, perl; the work dir is emptied)
# On Windows (Git Bash) it also needs the workarounds listed in docs/Network-Engines-Android.md.
set -euo pipefail
# OpenSSL records the compiler flags it is given, with any path in them.
unset CFLAGS CPPFLAGS CXXFLAGS LDFLAGS

CURL_REF=e84766b621302deca6061aa5687a24e73bfaabbe     # curl 8.24.0 (tag curl-8_24_0)
NGHTTP2_REF=80dcb8140af050fac91a7e6af4fc6dd013404bd1  # nghttp2 1.71.0
OPENSSL_REF=938b2b47eb2a7c2d12fd0f23aa14b560249883ca  # openssl-3.5.10 (LTS)
NGHTTP3_REF=f6368f1b7a43e6884c8a66fbd03058fcbab62350   # nghttp3 1.20.0 (unless HTTP3=0)
NGTCP2_REF=82fb36443a820bf4af7d7749f955e4351aaada18    # ngtcp2 1.27.0 (unless HTTP3=0)
HTTP3=${HTTP3:-1}                                      # 1 (default, as in the committed binaries): HTTP/3 through ngtcp2 and nghttp3 on OpenSSL 3.5 QUIC; 0 builds without
API=24                                                 # minSdk of the Android modules
ABIS=${ABIS:-"arm64-v8a armeabi-v7a x86_64 x86"}               # env ABIS rebuilds only those; the others stay as they are

repo="$(cd "$(dirname "$0")/.." && pwd)"
[[ $# -eq 1 ]] || { echo "usage: $0 <work dir>" >&2; exit 2; }
ndk="${ANDROID_NDK_HOME:?set ANDROID_NDK_HOME}"
mkdir -p "$1"
work="$(cd "$1" && pwd -P)"
work_logical="$(cd "$1" && pwd)" # the same folder through a symlink, for example /tmp for /private/tmp on macOS
rm -rf "$work/curl" "$work/nghttp2" "$work/openssl" "$work"/openssl-* "$work/out"
toolchain="$ndk/toolchains/llvm/prebuilt/linux-x86_64"
[[ -d "$toolchain" ]] || toolchain="$ndk/toolchains/llvm/prebuilt/darwin-x86_64"
[[ -d "$toolchain" ]] || toolchain="$ndk/toolchains/llvm/prebuilt/windows-x86_64"
jobs=$(getconf _NPROCESSORS_ONLN 2>/dev/null || nproc)
# The compiler records paths as it is given them: on Windows (Git Bash) that is C:/..., not /c/...
work_native=$work ndk_native=$ndk
if command -v cygpath > /dev/null; then work_native=$(cygpath -m "$work") ndk_native=$(cygpath -m "$ndk"); fi
# Git Bash rewrites /cyl-openssl/... in these compiler options into its own install folder, which the library would record.
export MSYS2_ARG_CONV_EXCL="${MSYS2_ARG_CONV_EXCL:+$MSYS2_ARG_CONV_EXCL;}-DOPENSSLDIR=;-DENGINESDIR=;-DMODULESDIR=;-DCMAKE_C_FLAGS="

fetch() { # <name> <url> <commit>
    local name=$1 url=$2 commit=$3
    git init -q "$work/$name"
    git -C "$work/$name" fetch -q --depth 1 "$url" "$commit"
    git -C "$work/$name" checkout -q FETCH_HEAD
}
fetch curl https://github.com/curl/curl.git "$CURL_REF"
fetch nghttp2 https://github.com/nghttp2/nghttp2.git "$NGHTTP2_REF"
fetch openssl https://github.com/openssl/openssl.git "$OPENSSL_REF"
if [[ "$HTTP3" = 1 ]]; then
    rm -rf "$work/nghttp3" "$work/ngtcp2"
    fetch nghttp3 https://github.com/ngtcp2/nghttp3.git "$NGHTTP3_REF"
    git -C "$work/nghttp3" submodule update -q --init --depth 1
    fetch ngtcp2 https://github.com/ngtcp2/ngtcp2.git "$NGTCP2_REF"
fi

# HTTP and HTTPS only: curl 8.24.0 has no HTTP_ONLY, so each other protocol is turned off.
only_http=()
for protocol in DICT FILE FTP GOPHER IMAP IPFS LDAP LDAPS MQTT POP3 RTSP SMTP TELNET TFTP WEBSOCKETS; do
    only_http+=("-DCURL_DISABLE_$protocol=ON")
done

for abi in $ABIS; do
    case $abi in
        arm64-v8a) ossl=android-arm64 ;;
        armeabi-v7a) ossl=android-arm ;;
        x86_64) ossl=android-x86_64 ;;
        x86) ossl=android-x86 ;;
        *) echo "unsupported ABI: $abi" >&2; exit 1 ;;
    esac
    out="$work/out/$abi"
    log="$work/build-$abi.log"
    flags="-ffile-prefix-map=$work=. -ffile-prefix-map=$work_logical=. -ffile-prefix-map=$work_native=."
    flags+=" -ffile-prefix-map=$ndk=ndk -ffile-prefix-map=$ndk_native=ndk -ffunction-sections -fdata-sections"

    # OpenSSL builds in its source folder: copy it per ABI. Its install folders are compiled in, so it is configured
    # for a neutral /cyl-openssl and installed through DESTDIR; it compiles relative paths, so no prefix map.
    quic=no-quic; [[ "$HTTP3" = 1 ]] && quic=""
    rm -rf "$work/openssl-$abi" && cp -R "$work/openssl" "$work/openssl-$abi"
    (cd "$work/openssl-$abi" && PATH="$toolchain/bin:$PATH" ANDROID_NDK_ROOT="$ndk" \
        ./Configure "$ossl" -D__ANDROID_API__=$API no-shared no-tests no-docs no-apps no-module no-engine \
        no-legacy no-comp no-dso no-ssl3 no-dtls no-srp $quic no-cms no-ts -Os -ffunction-sections -fdata-sections \
        --prefix=/cyl-openssl --openssldir=/cyl-openssl/ssl --libdir=lib > "$log" \
        && PATH="$toolchain/bin:$PATH" ANDROID_NDK_ROOT="$ndk" make -j"$jobs" build_libs >> "$log" \
        && make install_dev DESTDIR="$work/openssl-install-$abi" >> "$log")
    ssl="$work/openssl-install-$abi/cyl-openssl"

    common=(-DCMAKE_TOOLCHAIN_FILE="$ndk/build/cmake/android.toolchain.cmake" -DANDROID_ABI="$abi"
        -DANDROID_PLATFORM="android-$API" -DCMAKE_BUILD_TYPE=MinSizeRel -DCMAKE_INSTALL_PREFIX="$out"
        -DCMAKE_C_FLAGS="$flags")
    # The steps append to one log, which is checked between them; one grouped redirect would not read better.
    # shellcheck disable=SC2129
    cmake -S "$work/nghttp2" -B "$out/build-nghttp2" "${common[@]}" \
        -DENABLE_LIB_ONLY=ON -DBUILD_STATIC_LIBS=ON -DBUILD_SHARED_LIBS=OFF -DBUILD_TESTING=OFF >> "$log"
    cmake --build "$out/build-nghttp2" --target install -j"$jobs" >> "$log"

    h3=()
    if [[ "$HTTP3" = 1 ]]; then
        cmake -S "$work/nghttp3" -B "$out/build-nghttp3" "${common[@]}" \
            -DENABLE_LIB_ONLY=ON -DENABLE_STATIC_LIB=ON -DENABLE_SHARED_LIB=OFF -DBUILD_TESTING=OFF >> "$log"
        cmake --build "$out/build-nghttp3" --target install -j"$jobs" >> "$log"
        cmake -S "$work/ngtcp2" -B "$out/build-ngtcp2" "${common[@]}" \
            -DENABLE_LIB_ONLY=ON -DENABLE_OPENSSL=ON -DENABLE_STATIC_LIB=ON -DENABLE_SHARED_LIB=OFF -DBUILD_TESTING=OFF \
            -DOPENSSL_ROOT_DIR="$ssl" -DOPENSSL_INCLUDE_DIR="$ssl/include" \
            -DOPENSSL_SSL_LIBRARY="$ssl/lib/libssl.a" -DOPENSSL_CRYPTO_LIBRARY="$ssl/lib/libcrypto.a" >> "$log"
        cmake --build "$out/build-ngtcp2" --target install -j"$jobs" >> "$log"
        h3=(-DUSE_NGTCP2=ON -DUSE_NGHTTP3=ON
            -DNGTCP2_INCLUDE_DIR="$out/include" -DNGTCP2_LIBRARY="$out/lib/libngtcp2.a"
            -DNGTCP2_CRYPTO_OSSL_LIBRARY="$out/lib/libngtcp2_crypto_ossl.a"
            -DNGHTTP3_INCLUDE_DIR="$out/include" -DNGHTTP3_LIBRARY="$out/lib/libnghttp3.a")
    fi

    # One shared library named libcylcurl.so, so it cannot clash with another libcurl.so in the app.
    # OpenSSL and nghttp2 are linked in and hidden, unused sections dropped; 16 KB pages for Android 15+ devices.
    cmake -S "$work/curl" -B "$out/build-curl" "${common[@]}" \
        -DBUILD_SHARED_LIBS=ON -DBUILD_STATIC_LIBS=OFF -DLIBCURL_OUTPUT_NAME=libcylcurl "${only_http[@]}" \
        -DBUILD_TESTING=OFF -DBUILD_CURL_EXE=OFF -DBUILD_LIBCURL_DOCS=OFF -DBUILD_MISC_DOCS=OFF -DENABLE_CURL_MANUAL=OFF \
        -DCURL_ZLIB=ON -DCURL_USE_LIBPSL=OFF -DUSE_LIBIDN2=OFF \
        -DCURL_USE_LIBSSH2=OFF -DCURL_BROTLI=OFF -DCURL_ZSTD=OFF \
        -DCURL_USE_OPENSSL=ON -DOPENSSL_INCLUDE_DIR="$ssl/include" \
        -DOPENSSL_SSL_LIBRARY="$ssl/lib/libssl.a" -DOPENSSL_CRYPTO_LIBRARY="$ssl/lib/libcrypto.a" \
        -DUSE_NGHTTP2=ON -DNGHTTP2_INCLUDE_DIR="$out/include" -DNGHTTP2_LIBRARY="$out/lib/libnghttp2.a" ${h3[@]+"${h3[@]}"} \
        -DCURL_CA_BUNDLE=none -DCURL_CA_PATH=none \
        -DCMAKE_SHARED_LINKER_FLAGS="-Wl,--exclude-libs,ALL -Wl,--gc-sections -Wl,-z,max-page-size=16384" >> "$log"
    grep -Eq $'^-- Protocols: http https\r?$' "$log" || { echo "curl configured with other protocols than http and https, or without TLS ($abi)" >&2; exit 1; }
    grep -q 'Features:.*HTTP2' "$log" || { echo "curl configured without HTTP/2 ($abi)" >&2; exit 1; }
    if [[ "$HTTP3" = 1 ]]; then grep -q 'Features:.*HTTP3' "$log" || { echo "curl configured without HTTP/3 ($abi)" >&2; exit 1; }; fi
    cmake --build "$out/build-curl" --target install -j"$jobs" >> "$log"
    "$toolchain/bin/llvm-strip" --strip-unneeded "$out/lib/libcylcurl.so"
    # llvm-strings from the NDK: a missing `strings` command would pass this check without looking.
    printable=$("$toolchain/bin/llvm-strings" "$out/lib/libcylcurl.so")
    paths="$work|$work_logical|$work_native|$ndk|$ndk_native|/Users/|/home/|/tmp/|/private/"
    paths+="|/Applications/|/opt/|/Volumes/"
    paths+="|[A-Za-z]:[\\/](Users|Program Files)|[A-Za-z]:[\\/][^\"]*cyl-openssl"
    if grep -E "$paths" <<< "$printable"; then
        echo "local paths are left in libcylcurl.so ($abi)" >&2
        exit 1
    fi
    # Messages that exist only in the code of the protocols turned off above.
    if grep -E 'EPSV reply|TFTP filename|MQTT topic|MAIL FROM|telnet TTYPE|RTSP SETUP|DICT request|gopher selector|pop3-server response|APPEND without a mailbox|\[WS\] ' \
        <<< "$printable"; then
        echo "libcylcurl.so holds code of another protocol than http and https ($abi)" >&2
        exit 1
    fi
done

dest="$repo/Binaries/android/libcurl"
mkdir -p "$dest/include"
first=${ABIS%% *}
rm -rf "$dest/include/curl"
cp -R "$work/out/$first/include/curl" "$dest/include/"
for abi in $ABIS; do
    rm -rf "${dest:?}/$abi"
    mkdir -p "$dest/$abi"
    cp "$work/out/$abi/lib/libcylcurl.so" "$dest/$abi/"
done
echo "written: Binaries/android/libcurl"
