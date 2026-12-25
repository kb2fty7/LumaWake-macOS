#!/bin/bash
# Build the same macOS app for Intel and Apple Silicon. No Xcode project needed.
set -euo pipefail
cd "$(dirname "$0")"
minimum=$(/usr/bin/plutil -extract LSMinimumSystemVersion raw -o - Info.plist)
sdk=$(/usr/bin/xcrun --sdk macosx --show-sdk-path)
mkdir -p build
work=$(mktemp -d "$PWD/build/.stage.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
app="$work/LumaWake.app"
binary="$app/Contents/MacOS/LumaWake"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
sources=(L10n.swift Main.swift Session.swift ClosedLid.swift View.swift)
for arch in arm64 x86_64; do
    printf 'Compiling LumaWake for %s, macOS %s+\n' "$arch" "$minimum"
    /usr/bin/xcrun --sdk macosx swiftc -parse-as-library -swift-version 5 -O \
        -sdk "$sdk" -target "$arch-apple-macosx$minimum" \
        -module-cache-path "$work/cache-$arch" \
        "${sources[@]}" -o "$work/LumaWake-$arch"
done
/usr/bin/lipo -create "$work/LumaWake-arm64" "$work/LumaWake-x86_64" -output "$binary"
/usr/bin/lipo "$binary" -verify_arch arm64 x86_64
/usr/bin/plutil -lint Info.plist
/bin/cp -X Info.plist "$app/Contents/"
/bin/cp -X LumaWake.icns Bay.png "$app/Contents/Resources/"
for strings in Localizations/*.lproj/Localizable.strings; do
    /usr/bin/plutil -lint -s "$strings"
    locale=$(basename "$(dirname "$strings")")
    mkdir -p "$app/Contents/Resources/$locale"
    /bin/cp -X "$strings" "$app/Contents/Resources/$locale/"
done
/usr/bin/codesign --force --sign - --timestamp=none "$app"
/usr/bin/codesign --verify --all-architectures --strict --verbose "$app"
/bin/rm -rf build/LumaWake.app
/bin/mv "$app" build/LumaWake.app
echo "Built $PWD/build/LumaWake.app"
