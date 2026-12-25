#!/bin/bash
# Universal per-user installer. No postinstall script or privileged helper installed.
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
if [[ $# != 2 || "$1" != *.app || "$2" != *.pkg || ! -d "$1" || -L "$2" || -d "$2" ]]; then
    echo "Usage: $0 build/LumaWake.app dist/LumaWake-1.0.pkg" >&2
    exit 64
fi
app=$(cd "$1" && pwd -P)
version=$(plutil -extract CFBundleShortVersionString raw -o - "$app/Contents/Info.plist")
[[ "$version" =~ ^[0-9]+([.][0-9]+)*$ ]]
codesign --verify --strict --all-architectures "$app"
lipo "$app/Contents/MacOS/LumaWake" -verify_arch arm64 x86_64
mkdir -p "$(dirname "$2")"
base=$(cd "$(dirname "$2")" && pwd -P)
out="$base/$(basename "$2")"
case "$out" in "$app"/*) exit 64;; esac
tmp=$(mktemp -d "$base/.package.XXXXXXXX")
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/root" "$tmp/resources"
ditto --norsrc "$app" "$tmp/root/LumaWake.app"
pkgbuild --analyze --root "$tmp/root" "$tmp/components.plist"
plutil -replace 0.BundleIsRelocatable -bool NO "$tmp/components.plist"
id="$(plutil -extract CFBundleIdentifier raw -o - "$app/Contents/Info.plist").pkg"
[[ "$id" == app.yuhware.LumaWake.pkg ]]
pkgbuild --root "$tmp/root" --component-plist "$tmp/components.plist" \
    --identifier "$id" --version "$version" --install-location /Applications \
    "$tmp/Application.pkg"
welcome_text() {
    plutil -extract "$1" raw -o - "$strings" | sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g'
}
for strings in "$app"/Contents/Resources/*.lproj/Localizable.strings; do
    locale=$(basename "$(dirname "$strings")" .lproj)
    folder="$tmp/resources/$locale.lproj"
    mkdir -p "$folder"
    intro=$(welcome_text welcomeIntro)
    title=$(welcome_text welcomeTitle)
    pathText=$(welcome_text welcomePath)
    safety=$(welcome_text welcomeSafety)
    cat > "$folder/welcome.html" <<HTML
<!doctype html><html lang="$locale"><head><meta charset="utf-8"><style>
body {font: 14px -apple-system; line-height:1.45;}
h1 {font-size:26px; margin-bottom:0;} h2 {font-size:16px;}
</style></head><body>
<h1>LumaWake</h1>
<p>$intro</p>
<h2>$title</h2>
<p>$pathText</p>
<p>$safety</p>
</body></html>
HTML
done
cp -X "$tmp/resources/en.lproj/welcome.html" "$tmp/resources/welcome.html"
cat > "$tmp/distribution.xml" <<XML
<?xml version="1.0" encoding="utf-8"?>
<installer-gui-script minSpecVersion="2">
  <title>LumaWake $version</title>
  <welcome file="welcome.html" mime-type="text/html"/>
  <options customize="never" require-scripts="false" hostArchitectures="arm64,x86_64"/>
  <domains enable_anywhere="false" enable_currentUserHome="true" enable_localSystem="false"/>
  <volume-check><allowed-os-versions><os-version min="14.0"/></allowed-os-versions></volume-check>
  <choices-outline><line choice="app"/></choices-outline>
  <choice id="app" visible="false" title="LumaWake"><pkg-ref id="$id"/></choice>
  <pkg-ref id="$id" version="$version" onConclusion="none">Application.pkg</pkg-ref>
</installer-gui-script>
XML
productbuild --distribution "$tmp/distribution.xml" --package-path "$tmp" \
    --resources "$tmp/resources" "$tmp/product.pkg"

# Keep the payload and its file manifest free of AppleDouble metadata.
pkgutil --expand "$tmp/product.pkg" "$tmp/product"
component="$tmp/product/Application.pkg"
lsbom "$component/Bom" | grep -v '/\._' > "$tmp/files"
mkbom -i "$tmp/files" "$tmp/clean.bom"
mv "$tmp/clean.bom" "$component/Bom"
tar -czf "$component/Payload" --format cpio --no-mac-metadata --no-xattrs \
    --uid 0 --gid 0 -C "$tmp/root" .
tar -tf "$component/Payload" | sed 's:/$::' | LC_ALL=C sort > "$tmp/paths"
cut -f1 "$tmp/files" | LC_ALL=C sort | diff - "$tmp/paths"
count=$(awk 'END {print NR}' "$tmp/files")
sed -i '' -E "s/numberOfFiles=\"[0-9]+\"/numberOfFiles=\"$count\"/" "$component/PackageInfo"

# Distribution mode omits the build machine's user and group names.
(
    cd "$tmp/product"
    chmod 755 Resources Resources/*.lproj Application.pkg
    xar -cf "$tmp/LumaWake.pkg" --distribution --compression none \
        --toc-cksum=sha256 --file-cksum=sha256 Distribution Resources Application.pkg
)
pkgutil --expand-full "$tmp/LumaWake.pkg" "$tmp/check"
unpacked="$tmp/check/Application.pkg/Payload/LumaWake.app"
diff -qr "$app" "$unpacked"
codesign --verify --strict --all-architectures "$unpacked"
mv -f "$tmp/LumaWake.pkg" "$out"
echo "Created $out"
