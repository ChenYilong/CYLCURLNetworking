#!/usr/bin/env bash
# Builds Cronet (C API) for iOS from the naiveproxy source tree, which keeps the iOS build that
# Chromium removed in M108. BSD-licensed source; downloads Chromium's clang, gn and ninja into <work dir> only.
# Usage: build_from_source.sh <work dir> [step ...]
#   steps: device sim-arm64 sim-x64 (compile a slice) and package (make the XCFramework). Default: all four.
# Env: NAIVE_REF (branch or commit of github.com/SagerNet/naiveproxy), IOS_TARGET (deployment target)
# Result: <work dir>/src-repo/src/out/cronet-ios-<slice>/obj/components/cronet/libcronet_static.a, and after
# `package`: <work dir>/out/Cronet.xcframework (a dynamic framework that exports only the Cronet_* C functions)
set -euo pipefail

work="${1:?usage: build_from_source.sh <work dir> [device|sim-arm64|sim-x64 ...]}"
shift
slices=("$@")
[[ ${#slices[@]} -gt 0 ]] || slices=(device sim-arm64 sim-x64 package)
ref="${NAIVE_REF:-7078e4cabc98dcf008b483d4f9998a9cca4cc4f3}" # Chromium 154.0.8037.49
ios_target="${IOS_TARGET:-15.0}"
ninja_version=1.13.1
ninja_sha256=da7797794153629aca5570ef7c813342d0be214ba84632af886856e8f0063dd9

mkdir -p "$work"
work="$(cd "$work" && pwd)"
repo="$work/src-repo"
if [[ ! -d "$repo/.git" ]]; then
  git init -q "$repo"
  git -C "$repo" remote add origin https://github.com/SagerNet/naiveproxy.git
fi
git -C "$repo" fetch -q --depth 1 origin "$ref"
git -C "$repo" checkout -qf FETCH_HEAD
# Upstream defect: the Cronet iOS build compiles message_pump_io_ios.cc, not message_pump_kqueue.cc, but
# base/features.cc still calls the latter, so the library does not link. Skip the call on iOS.
sed -i '' 's/^#if !BUILDFLAG(IS_IOS) || !BUILDFLAG(USE_BLINK)$/#if !BUILDFLAG(IS_IOS)/' "$repo/src/base/features.cc"
grep -B1 'MessagePumpKqueue::InitializeFeatures' "$repo/src/base/features.cc" | grep -qx '#if !BUILDFLAG(IS_IOS)' || {
  echo "base/features.cc changed upstream: check whether the link patch is still needed" >&2
  exit 1
}
echo "Chromium $(cat "$repo/CHROMIUM_VERSION"), commit $(git -C "$repo" rev-parse --short HEAD)"

if [[ ! -x "$work/bin/ninja" ]]; then
  mkdir -p "$work/bin"
  curl -sSfL --proto '=https' --tlsv1.2 -o "$work/bin/ninja.zip" \
    "https://github.com/ninja-build/ninja/releases/download/v$ninja_version/ninja-mac.zip"
  echo "$ninja_sha256  $work/bin/ninja.zip" | shasum -a 256 -c - > /dev/null
  unzip -oq "$work/bin/ninja.zip" -d "$work/bin"
fi

cd "$repo/src"
EXTRA_FLAGS='target_os="ios" target_cpu="arm64"' ./get-clang.sh

frameworks=(CoreFoundation CoreGraphics CoreText Foundation Security UIKit CFNetwork Network MobileCoreServices
  SystemConfiguration UniformTypeIdentifiers CoreTelephony CryptoTokenKit LocalAuthentication)

# link_slice <slice> <sdk> <arch> <min-version flag>: a dynamic library from one static slice.
link_slice() {
  local slice="$1" sdk="$2" arch="$3" min_flag="$4" flags=() name
  for name in "${frameworks[@]}"; do flags+=(-framework "$name"); done
  xcrun --sdk "$sdk" clang++ -dynamiclib -arch "$arch" "$min_flag=$ios_target" \
    -Wl,-force_load,"out/cronet-ios-$slice/obj/components/cronet/libcronet_static.a" \
    -Wl,-dead_strip -Wl,-exported_symbol,'_Cronet_*' -install_name @rpath/Cronet.framework/Cronet \
    -lresolv "${flags[@]}" -o "$work/out/$slice.dylib"
  xcrun strip -x "$work/out/$slice.dylib"
}

# framework <folder> <platform name> <binary>: Cronet.framework with headers, module map, Info.plist and license.
framework() {
  local folder="$1" platform="$2" binary="$3" version
  local dir="$work/out/$folder/Cronet.framework"
  version="$(cat "$repo/CHROMIUM_VERSION")"
  mkdir -p "$dir/Headers" "$dir/Modules"
  cp "$binary" "$dir/Cronet"
  cp components/cronet/native/generated/cronet.idl_c.h components/cronet/native/include/cronet_export.h "$dir/Headers/"
  printf '#include <stdbool.h>\n#include "cronet.idl_c.h"\n' > "$dir/Headers/Cronet.h"
  printf 'framework module Cronet {\n  umbrella header "Cronet.h"\n  export *\n}\n' > "$dir/Modules/module.modulemap"
  cp "$work/out/LICENSE" "$dir/LICENSE"
  plutil -create xml1 "$dir/Info.plist"
  local key
  for key in CFBundleExecutable=Cronet CFBundleIdentifier=org.chromium.Cronet CFBundleName=Cronet \
    CFBundlePackageType=FMWK "CFBundleShortVersionString=${version%.*}" "CFBundleVersion=${version##*.*.}" \
    "MinimumOSVersion=$ios_target"; do
    plutil -insert "${key%%=*}" -string "${key#*=}" "$dir/Info.plist"
  done
  plutil -insert CFBundleSupportedPlatforms -json "[\"$platform\"]" "$dir/Info.plist"
}

# Chromium's license, then the license of every third_party directory that is linked into the library.
licenses() {
  local directory file
  cat "$repo/LICENSE"
  ./gn/out/gn desc out/cronet-ios-device //components/cronet:cronet_static deps --all |
    sed -nE 's#^//((.*/)?third_party/[^/:]+).*#\1#p' | sed 's#^buildtools/##' | sort -u |
    while read -r directory; do
      file="$(find "$directory" -maxdepth 2 -type f \( -iname 'LICENSE*' -o -iname 'COPYING*' \) | sort | sed -n 1p)"
      printf '\n\n==== %s ====\n\n' "$directory"
      if [[ -n "$file" ]]; then
        cat "$file"
        continue
      fi
      # The trimmed naiveproxy tree has no license file for these two.
      case "$directory" in
        third_party/perfetto) echo "Apache License 2.0: https://github.com/google/perfetto/blob/main/LICENSE" ;;
        third_party/protobuf) echo "BSD 3-Clause: https://github.com/protocolbuffers/protobuf/blob/main/LICENSE" ;;
        *) echo "no license file: $directory" >&2; exit 1 ;;
      esac
    done
}

package() {
  rm -rf "$work/out"
  mkdir -p "$work/out"
  licenses > "$work/out/LICENSE"
  link_slice device iphoneos arm64 -miphoneos-version-min
  link_slice sim-arm64 iphonesimulator arm64 -mios-simulator-version-min
  link_slice sim-x64 iphonesimulator x86_64 -mios-simulator-version-min
  lipo -create "$work/out/sim-arm64.dylib" "$work/out/sim-x64.dylib" -output "$work/out/simulator.dylib"
  framework ios-device iPhoneOS "$work/out/device.dylib"
  framework ios-simulator iPhoneSimulator "$work/out/simulator.dylib"
  xcodebuild -create-xcframework -framework "$work/out/ios-device/Cronet.framework" \
    -framework "$work/out/ios-simulator/Cronet.framework" -output "$work/out/Cronet.xcframework"
  du -sh "$work/out/Cronet.xcframework"
}

for slice in "${slices[@]}"; do
  case "$slice" in
    package) package; continue ;;
    device) cpu=arm64 environment=device ;;
    sim-arm64) cpu=arm64 environment=simulator ;;
    sim-x64) cpu=x64 environment=simulator ;;
    *) echo "unknown slice: $slice" >&2; exit 2 ;;
  esac
  out="out/cronet-ios-$slice"
  args="target_os=\"ios\" target_cpu=\"$cpu\" target_platform=\"iphoneos\" target_environment=\"$environment\"
    ios_deployment_target=\"$ios_target\" ios_enable_code_signing=false
    is_official_build=true is_debug=false is_clang=true is_cronet_build=true chrome_pgo_phase=0
    use_sysroot=false use_thin_lto=false use_clang_modules=false optimize_for_size=true symbol_level=0
    enable_dsyms=false exclude_unwind_tables=true enable_resource_allowlist_generation=false
    fatal_linker_warnings=false treat_warnings_as_errors=false
    use_udev=false use_aura=false use_ozone=false use_gio=false use_glib=false use_kerberos=false
    use_nss_certs=false enable_reporting=false disable_zstd_filter=false enable_quic_proxy_support=true
    enable_backup_ref_ptr_support=false enable_dangling_raw_ptr_checks=false
    enable_built_in_dns=true ios_partition_alloc_enabled=false"
  ./gn/out/gn gen "$out" --args="$args"
  "$work/bin/ninja" -C "$out" cronet_static
  ls -l "$out/obj/components/cronet/libcronet_static.a"
done
