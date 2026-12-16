#!/usr/bin/env python3
"""Fails unless a release version is >= the version of CYLTabBarController on its master branch.

Usage: python3 -I scripts/release/check-version-floor.py <x.y.z>
Reads the s.version line of CYLTabBarController.podspec (line 3 today) from master over HTTPS. An unreachable page or an
unreadable line is a failure, never a pass. CYL_FLOOR_PODSPEC_URL replaces the address (a file:// URL for tests).
"""
import os
import re
import sys
import urllib.request

URL = os.environ.get(
    "CYL_FLOOR_PODSPEC_URL",
    "https://raw.githubusercontent.com/ChenYilong/CYLTabBarController/master/CYLTabBarController.podspec",
)
SEMVER = re.compile(r"^(\d+)\.(\d+)\.(\d+)$")


def parse(text):
    match = SEMVER.match(text)
    return tuple(int(part) for part in match.groups()) if match else None


def main():
    if len(sys.argv) != 2 or parse(sys.argv[1]) is None:
        sys.exit("usage: check-version-floor.py <x.y.z>")
    version = parse(sys.argv[1])
    try:
        with urllib.request.urlopen(URL, timeout=30) as response:
            lines = response.read().decode("utf-8").splitlines()
    except Exception as error:  # fail closed
        sys.exit(f"cannot read the version floor from {URL}: {error}")
    for number, line in enumerate(lines[:20], start=1):
        found = re.match(r'\s*s\.version\s*=\s*"([^"]+)"', line)
        if found:
            floor = parse(found.group(1))
            if floor is None:
                sys.exit(f"line {number} of the podspec is not x.y.z: {found.group(1)}")
            if version < floor:
                sys.exit(f"version {sys.argv[1]} is below {found.group(1)} (CYLTabBarController master, line {number}); "
                         f"release {found.group(1)} or higher")
            print(f"ok: {sys.argv[1]} >= {found.group(1)} (CYLTabBarController master, line {number})")
            return
    sys.exit("no s.version line in the first 20 lines of the podspec")


main()
