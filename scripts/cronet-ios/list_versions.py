#!/usr/bin/env python3
"""List the newest Cronet builds in Google's public bucket `gs://chromium-cronet/`, without a login.

Version numbers alone do not tell which build is newest: a `.0` patch number is a trunk snapshot, and a stable-branch
build with a lower number can be uploaded later. So each version is printed with its upload date.

Usage:
  scripts/cronet-ios/list_versions.py [--platform ios] [--last 15]
"""

import argparse
import http.client
import json
import sys
import time
import urllib.parse
import urllib.request

API = "https://storage.googleapis.com/storage/v1/b/chromium-cronet/o?"
# A version counts only if this folder of it has files.
REQUIRED = {"ios": "Release-iphoneos", "android": "api"}


def get(query):
    url = API + urllib.parse.urlencode(query)
    for attempt in range(6):
        try:
            with urllib.request.urlopen(url, timeout=60) as response:
                return json.load(response)
        except (OSError, ValueError, http.client.HTTPException) as error:  # the listing is sometimes cut off
            print(f"retry {attempt + 1}: {error}", file=sys.stderr)
            time.sleep(1)
    sys.exit("error: the bucket listing failed")


def versions(platform):
    found, token = [], None
    while True:
        query = {"prefix": f"{platform}/", "delimiter": "/", "maxResults": "1000"}
        if token:
            query["pageToken"] = token
        data = get(query)
        found += [p.split("/")[1] for p in data.get("prefixes", [])]
        token = data.get("nextPageToken")
        if not token:
            numbered = [v for v in found if all(part.isdigit() for part in v.split("."))]
            return sorted(numbered, key=lambda v: [int(part) for part in v.split(".")])


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--platform", choices=sorted(REQUIRED), default="ios")
    parser.add_argument("--last", type=int, default=15, help="how many of the highest version numbers to show")
    args = parser.parse_args()

    for version in versions(args.platform)[-args.last:]:
        prefix = f"{args.platform}/{version}/{REQUIRED[args.platform]}/"
        items = get({"prefix": prefix, "maxResults": "1"}).get("items", [])
        print(f"{version:18} {items[0]['timeCreated'][:10] if items else 'no binaries'}")


if __name__ == "__main__":
    main()
