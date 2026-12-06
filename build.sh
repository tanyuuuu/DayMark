#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
destination=${1:-"$PWD/build"}
mkdir -p "$destination"
destination=$(cd "$destination" && pwd)
stage=$(mktemp -d "${TMPDIR:-/tmp}/daymark.XXXXXX")
trap 'rm -rf "$stage"' EXIT
app="$stage/Daymark.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp -X Info.plist "$app/Contents/Info.plist"
xcrun swiftc -module-cache-path "$destination/.module-cache" -O -target "$(uname -m)-apple-macosx14.0" \
    App.swift Dial.swift PhoneCalendar.swift Schedule.swift SelfCheck.swift Views.swift \
    -o "$app/Contents/MacOS/Daymark"
cp -X Daymark.icns "$app/Contents/Resources/Daymark.icns"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
"$app/Contents/MacOS/Daymark" --check
ditto --norsrc --noextattr --noacl "$app" "$destination/Daymark.app"
ditto -c -k --norsrc --keepParent "$app" "$destination/Daymark.zip"
