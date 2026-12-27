"""Writes one version into every manifest, iOS pin, skill file and the Claude plugin.

Usage: python3 -I bump.py <version>   also moves the engines of the iOS bridges to the release: `revision: "<commit>"`
                                      becomes `exact: "<version>"` and `mavenLocal()` goes (docs/Release.md)
       python3 -I bump.py --check <version> [<root>]   writes nothing; exits 1 if any RULES file has another version
"""
import pathlib
import re
import sys

CHECK = sys.argv[1] == "--check"
VERSION = sys.argv[2] if CHECK else sys.argv[1]
ANY = r"\d+\.\d+\.\d+"
ROOT = pathlib.Path(sys.argv[3]) if CHECK and len(sys.argv) > 3 else pathlib.Path(__file__).resolve().parents[2]
SKILL = "docs/instructions/skills/cylcurlnetworking/"
FLUTTER_GRADLE = "packages/flutter/cyl_cronet/android/build.gradle.kts"

# (file, pattern whose group 1 is kept in front of the version and group 2 after it)
RULES = [
    # The plugin and the skill carry the same version as the packages (docs/instructions/ci-cd.md).
    # Only the top-level key (two spaces): a nested "version" object must not change.
    (".claude-plugin/plugin.json", rf'(?m)^(  "version": "){ANY}(")'),
    (SKILL + "SKILL.md", rf"(This skill describes version ){ANY}()"),
    (SKILL + "SKILL.md", rf"(shows a version \(){ANY}( in this copy\))"),
    ("android/cylcronet/build.gradle.kts", rf'(?m)^(version = "){ANY}(")'),
    ("android/cyllocalproxy/build.gradle.kts", rf'(?m)^(version = "){ANY}(")'),
    ("android/cylnetworking/build.gradle.kts", rf'(?m)^(version = "){ANY}(")'),
    ("android/cylnetworking-curl/build.gradle.kts", rf'(?m)^(version = "){ANY}(")'),
    ("android/cylnetworking-cronet/build.gradle.kts", rf'(?m)^(version = "){ANY}(")'),
    ("packages/flutter/cyl_cronet/pubspec.yaml", rf"(?m)^(version: ){ANY}()$"),
    (FLUTTER_GRADLE, rf'(?m)^(version = "){ANY}(")'),
    (FLUTTER_GRADLE, rf'(cylCronetVersion = "){ANY}(")'),
    ("packages/react-native/package.json", rf'("version": "){ANY}(")'),
    ("packages/react-native/android/build.gradle", rf'(io\.github\.chenyilong:cyl-curl-networking-cronet:){ANY}(")'),
    ("packages/miniprogram/package.json", rf'("version": "){ANY}(")'),
    ("packages/harmonyos/cyl_cronet/oh-package.json5", rf'("version": "){ANY}(")'),
    ("packages/harmonyos/cyl_curl/oh-package.json5", rf'("version": "){ANY}(")'),
    ("packages/harmonyos/cyl_curl/oh-package.json5", rf'("cyl-curl-networking": "){ANY}(")'),
    ("packages/harmonyos/cyl_curl/src/main/cpp/types/libcylcurlnapi/oh-package.json5", rf'("version": "){ANY}(")'),
    ("packages/flutter/cyl_cronet/ios/cyl_curl_networking/Package.swift",
     rf'(CYLCURLNetworking\.git", exact: "){ANY}(")'),
    ("packages/react-native/ios/Package.swift", rf'(CYLCURLNetworking\.git", exact: "){ANY}(")'),
    ("CYLCURLNetworkingDemo/CYLCURLNetworkingDemo.xcodeproj/project.pbxproj", rf"(minimumVersion = ){ANY}(;)"),
    # The lock files that record the version of our own package: `flutter pub get --enforce-lockfile` and npm ci fail or
    # complain when they differ from the manifest.
    ("packages/flutter/cyl_cronet/example/pubspec.lock",
     rf'(  cyl_curl_networking:\n    dependency: "direct main"\n    description:\n      path: "\.\."\n      relative: true\n    source: path\n    version: "){ANY}(")'),
    ("packages/react-native/package-lock.json", rf'(?m)^(  "version": "){ANY}(")'),
    ("packages/react-native/package-lock.json", rf'("packages": \{{\n    "": \{{\n      "name": "[^"]+",\n      "version": "){ANY}(")'),
    ("packages/miniprogram/package-lock.json", rf'(?m)^(  "version": "){ANY}(")'),
    ("packages/miniprogram/package-lock.json", rf'("packages": \{{\n    "": \{{\n      "name": "[^"]+",\n      "version": "){ANY}(")'),
]
# In the skill and the documents, every pinned form of the version.
PINS = [
    rf"(io\.github\.chenyilong:cyl-curl-networking(?:-cronet|-local-proxy|-engine-curl|-engine-cronet)?:){ANY}()",
    rf'(CYLCURLNetworking\.git", (?:\.upToNextMinor\()?from: "){ANY}(")',
    rf"(minimumVersion = ){ANY}(;)",
    rf"(\bref: ){ANY}()",
    rf"(cyl-curl-networking-(?:react-native|miniprogram)@){ANY}()",
    rf"(--branch ){ANY}()",
    rf"(releases/download/){ANY}(/)",
    rf"((?:cyl-curl-networking-react-native|cyl-curl-networking-miniprogram|cyl-curl-networking-engine-curl|cyl-curl-networking)-){ANY}(\.(?:tgz|har))",
    rf"(This skill describes version ){ANY}()",
    rf"(the newest release is ){ANY}()",
    rf"(shows a version \(){ANY}( in this copy\))",
    rf"(The plugin pins the same version \(){ANY}(\))",
    rf"(\"Up to Next Minor Version\" from ){ANY}()",
]
# The engines branch of the two iOS bridge manifests pins a commit until the first release that has the engines, and the
# Android bridges read the engine artifacts from mavenLocal() until then (docs/Release.md, "Engines of the bridges").
IOS_BRIDGES = ["packages/flutter/cyl_cronet/ios/cyl_curl_networking/Package.swift", "packages/react-native/ios/Package.swift"]
MAVEN_LOCAL = [
    ("packages/react-native/android/build.gradle",
     [r'// With the engines enabled, also look in mavenLocal: they are not released yet\.\n',
      r'def cylUseMavenLocal = project\.findProperty\("cylEnginesVersion"\) != null\n\n?',
      r' *if \(cylUseMavenLocal\) mavenLocal\(\)\n']),
    (FLUTTER_GRADLE,
     [r'// With the engines enabled, also look in mavenLocal: they are not released yet\.\n',
      r'val cylUseMavenLocal = findProperty\("cylEnginesVersion"\) != null\n\n?',
      r' *if \(cylUseMavenLocal\) mavenLocal\(\)\n']),
]
DOCUMENTS = [str(p.relative_to(ROOT)) for p in (ROOT / SKILL).rglob("*.md") if not p.name.startswith("._")]
DOCUMENTS += ["docs/instructions/skills/README.md", "README.md", "docs/Usage-Android.md", "docs/cyllocalproxy.md",
              "docs/cross-platform-feasibility.md", "docs/CYLCURLNetworking.md", "docs/cronet-ios.md", "docs/Network-Engines-Android.md"]


def replace(name, pattern, required):
    path = ROOT / name
    text = path.read_text(encoding="utf-8")
    new, count = re.subn(pattern, lambda m: m.group(1) + VERSION + m.group(2), text)
    if required and not count:
        sys.exit(f"{name}: nothing matches {pattern}")
    if new != text:
        path.write_text(new, encoding="utf-8")


def check():
    wrong = []
    for name, pattern in RULES:
        found = re.findall(pattern.replace(ANY, f"({ANY})", 1), (ROOT / name).read_text(encoding="utf-8"))
        versions = {groups[1] for groups in found}
        if versions != {VERSION}:
            wrong.append(f"{name}: {', '.join(sorted(versions)) or 'no match'}")
    for line in wrong:
        print(f"version differs from {VERSION}: {line}", file=sys.stderr)
    sys.exit(1 if wrong else 0)


def engines_to_release():
    for name in IOS_BRIDGES:
        path = ROOT / name
        text = path.read_text(encoding="utf-8")
        new = re.sub(r'revision: "[0-9a-f]{40}"', f'exact: "{VERSION}"', text)
        if new != text:
            path.write_text(new, encoding="utf-8")
    for name, patterns in MAVEN_LOCAL:
        path = ROOT / name
        text = path.read_text(encoding="utf-8")
        for pattern in patterns:
            text = re.sub(pattern, "", text)
        path.write_text(text, encoding="utf-8")


if CHECK:
    check()
engines_to_release()
for name, pattern in RULES:
    replace(name, pattern, required=True)
for name in DOCUMENTS:
    for pattern in PINS:
        replace(name, pattern, required=False)
