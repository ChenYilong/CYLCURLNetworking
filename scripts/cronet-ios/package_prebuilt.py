#!/usr/bin/env python3
"""Package Google's official prebuilt iOS Cronet into XCFrameworks for SPM.

Google published iOS Cronet builds to the public GCS bucket
`gs://chromium-cronet/ios/<version>/` up to M108 (last stable: 107.0.5304.114).
This script downloads the Release builds for one version and produces:

  out/<version>/Cronet.xcframework.zip         dynamic framework (recommended)
  out/<version>/Cronet-Static.xcframework.zip  static framework
  out/<version>/checksums.txt                  SHA-256 = `swift package compute-checksum`

Slices: ios-arm64 (device) and ios-arm64_x86_64-simulator.

Runs on macOS (uses `lipo`) or Linux (uses `llvm-lipo`). Only the Python
standard library is needed.

Usage:
  scripts/cronet-ios/package_prebuilt.py [--version 107.0.5304.114] [--out out] [--with-dsym]

--out must resolve to a directory under the current directory.
"""

import argparse
import hashlib
import json
import os
import plistlib
import shutil
import subprocess
import sys
import urllib.parse
import urllib.request
import zipfile

BUCKET = "chromium-cronet"
API = f"https://storage.googleapis.com/storage/v1/b/{BUCKET}/o"
DL = f"https://storage.googleapis.com/{BUCKET}/"
VARIANTS = ["Release-iphoneos", "Release-iphonesimulator", "Release-m1simulator"]
FRAMEWORK = "Cronet.framework"


def inside(root, *parts):
    """`root/parts...` with symlinks and `..` resolved; exits if the result is not under `root`."""
    root = os.path.realpath(root)
    path = os.path.realpath(os.path.join(root, *parts))
    if not path.startswith(root + os.sep):
        sys.exit(f"error: {path} is outside {root}")
    return path


def list_objects(prefix):
    items, token = [], None
    while True:
        q = {"prefix": prefix, "maxResults": "1000"}
        if token:
            q["pageToken"] = token
        with urllib.request.urlopen(f"{API}?{urllib.parse.urlencode(q)}") as r:
            data = json.load(r)
        items += data.get("items", [])
        token = data.get("nextPageToken")
        if not token:
            return items


def download(version, dest, with_dsym):
    for variant in VARIANTS:
        items = list_objects(f"ios/{version}/{variant}/")
        if not items:
            sys.exit(f"error: gs://{BUCKET}/ios/{version}/{variant}/ not found")
        for it in items:
            name = it["name"]
            if "dSYM" in name and not with_dsym:
                continue
            path = inside(dest, name[len(f"ios/{version}/"):])
            if os.path.exists(path) and os.path.getsize(path) == int(it["size"]):
                continue
            os.makedirs(os.path.dirname(path), exist_ok=True)
            print(f"  download {name}")
            urllib.request.urlretrieve(DL + urllib.parse.quote(name), path)


def lipo_tool():
    for tool in ("lipo", "llvm-lipo", *(f"llvm-lipo-{v}" for v in range(30, 10, -1))):
        if shutil.which(tool):
            return tool
    sys.exit("error: need `lipo` (macOS) or `llvm-lipo` (Linux)")


def lipo_archs(path):
    out = subprocess.run([lipo_tool(), "-archs", path], check=True, capture_output=True, text=True)
    return out.stdout.split()


def lipo_create(inputs, output):
    """Merge binaries. Inputs are first thinned: Google ships single-arch *fat*
    files, and llvm-lipo cannot merge fat static archives directly."""
    thin = []
    for i, path in enumerate(inputs):
        for arch in lipo_archs(path):
            t = f"{output}.{i}.{arch}.thin"
            subprocess.run([lipo_tool(), path, "-thin", arch, "-output", t], check=True)
            thin.append(t)
    os.remove(output) if os.path.exists(output) else None
    subprocess.run([lipo_tool(), "-create", *thin, "-output", output], check=True)
    for t in thin:
        os.remove(t)


def copy_framework(src, dst, dynamic_src):
    """Copy a framework; give static frameworks the Info.plist/Modules they lack."""
    shutil.copytree(src, dst, symlinks=True)
    for extra in ("Info.plist", "Modules"):
        target = os.path.join(dst, extra)
        if not os.path.exists(target):
            source = os.path.join(dynamic_src, extra)
            (shutil.copytree if os.path.isdir(source) else shutil.copy2)(source, target)


def build_xcframework(dl, out_dir, kind):
    sub = f"Static/{FRAMEWORK}" if kind == "static" else FRAMEWORK
    name = "Cronet-Static.xcframework" if kind == "static" else "Cronet.xcframework"
    xcf = os.path.join(out_dir, name)
    shutil.rmtree(xcf, ignore_errors=True)

    fw = lambda variant: os.path.join(dl, variant, "cronet", sub)
    dyn = lambda variant: os.path.join(dl, variant, "cronet", FRAMEWORK)

    # Device slice: copied as-is.
    device = os.path.join(xcf, "ios-arm64", FRAMEWORK)
    copy_framework(fw("Release-iphoneos"), device, dyn("Release-iphoneos"))

    # Simulator slice: x86_64 (Release-iphonesimulator) + arm64 (Release-m1simulator).
    sim = os.path.join(xcf, "ios-arm64_x86_64-simulator", FRAMEWORK)
    copy_framework(fw("Release-iphonesimulator"), sim, dyn("Release-iphonesimulator"))
    lipo_create(
        [os.path.join(fw("Release-iphonesimulator"), "Cronet"),
         os.path.join(fw("Release-m1simulator"), "Cronet")],
        os.path.join(sim, "Cronet"),
    )
    # The merged binary no longer matches the original signature; Xcode re-signs on embed.
    shutil.rmtree(os.path.join(sim, "_CodeSignature"), ignore_errors=True)

    libraries = [
        {
            "LibraryIdentifier": "ios-arm64",
            "LibraryPath": FRAMEWORK,
            "SupportedArchitectures": ["arm64"],
            "SupportedPlatform": "ios",
        },
        {
            "LibraryIdentifier": "ios-arm64_x86_64-simulator",
            "LibraryPath": FRAMEWORK,
            "SupportedArchitectures": ["arm64", "x86_64"],
            "SupportedPlatform": "ios",
            "SupportedPlatformVariant": "simulator",
        },
    ]
    with open(os.path.join(xcf, "Info.plist"), "wb") as f:
        plistlib.dump(
            {
                "AvailableLibraries": libraries,
                "CFBundlePackageType": "XFWK",
                "XCFrameworkFormatVersion": "1.0",
            },
            f,
        )
    for doc in ("LICENSE", "AUTHORS", "VERSION"):
        src = os.path.join(dl, "Release-iphoneos", "cronet", doc)
        if os.path.exists(src):
            shutil.copy2(src, os.path.join(xcf, doc))
    return xcf


def zip_dir(path):
    """Zip `path` (keeping its top-level folder name) with stable timestamps."""
    archive = path + ".zip"
    base = os.path.dirname(path)
    with zipfile.ZipFile(archive, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as z:
        for root, dirs, files in os.walk(path):
            dirs.sort()
            for fn in sorted(files):
                full = os.path.join(root, fn)
                info = zipfile.ZipInfo(os.path.relpath(full, base), date_time=(2020, 1, 1, 0, 0, 0))
                info.external_attr = (os.stat(full).st_mode & 0xFFFF) << 16
                info.compress_type = zipfile.ZIP_DEFLATED
                with open(full, "rb") as fh:
                    z.writestr(info, fh.read())
    return archive


def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--version", default="107.0.5304.114")
    ap.add_argument("--out", default="out")
    ap.add_argument("--with-dsym", action="store_true", help="also download dSYM archives (~36 MB each)")
    args = ap.parse_args()

    # Both options come from the command line: everything written stays under the current directory.
    out_dir = inside(os.getcwd(), args.out, args.version)
    dl = os.path.join(out_dir, "download")
    print(f"Downloading Cronet iOS {args.version} ...")
    download(args.version, dl, args.with_dsym)

    lines = []
    for kind in ("dynamic", "static"):
        xcf = build_xcframework(dl, out_dir, kind)
        archive = zip_dir(xcf)
        digest = sha256(archive)
        size = os.path.getsize(archive) / 1e6
        lines.append(f"{digest}  {os.path.basename(archive)}")
        print(f"  {os.path.basename(archive)}  {size:.1f} MB  sha256={digest}")
    with open(os.path.join(out_dir, "checksums.txt"), "w") as f:
        f.write("\n".join(lines) + "\n")
    print(f"Done: {out_dir}")


if __name__ == "__main__":
    main()
