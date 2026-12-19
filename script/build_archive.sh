#!/bin/bash
# Build locally with Command Line Tools, retaining v1.8.4 compiled assets and login helper.
set -euo pipefail
cd "$(dirname "$0")/.."
base="${1:-/Applications/QuickDoc.app}"
app="$PWD/build/QuickDoc.app"
ext="$app/Contents/PlugIns/QuickDocFinderSync.appex"
script/native_archive.sh
mkdir -p build
ditto "$base" "$app"
swiftc -swift-version 5 -O -whole-module-optimization -module-name QuickDocFinderSync -application-extension -emit-executable -Xlinker -e -Xlinker _NSExtensionMain -parse-as-library QuickDocFinderSync/*.swift QuickDoc/Support/{QuickDocLocalization,ArchiveRequest}.swift -o "$ext/Contents/MacOS/QuickDocFinderSync"
swiftc -swift-version 5 -O -whole-module-optimization -module-name QuickDoc -I NativeArchive/include build/native/libquickdoc_archive.a QuickDoc/*.swift QuickDoc/{Models,Services,Stores,Support}/*.swift QuickDoc/Views/*/*.swift -o "$app/Contents/MacOS/QuickDoc"
# The base may be a previous custom release. Drop its obsolete executable.
rm -f "$app/Contents/MacOS/7zz"
rm -rf "$app/Contents/Resources/SevenZip"
python3 script/archive_notices.py > "$app/Contents/Resources/NativeArchive-Licenses.txt"
codesign -fs - --entitlements QuickDocFinderSync/QuickDocFinderSync.entitlements "$ext"
codesign -fs - --entitlements QuickDoc/QuickDoc.entitlements "$app"
codesign --verify --deep --strict "$app"
