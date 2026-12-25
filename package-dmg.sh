#!/bin/bash
# Build a drag-and-drop installer without mounting a writable image or running Finder.
set -euo pipefail

if [[ $# != 2 || "$1" != *.app || "$2" != *.dmg || ! -d "$1" ]]; then
    echo "Usage: $0 path/to/LumaWake.app path/to/LumaWake.dmg" >&2
    exit 64
fi
app="$(cd "$1" && pwd -P)"
executable=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$app/Contents/Info.plist")
[[ "$executable" == LumaWake && -x "$app/Contents/MacOS/$executable" ]] || {
    echo "Expected an executable LumaWake app." >&2
    exit 1
}
/usr/bin/codesign --verify --strict --deep "$app"

outdir=$(dirname "$2")
mkdir -p "$outdir"
outdir=$(cd "$outdir" && pwd -P)
output="$outdir/$(basename "$2")"
case "$output" in
    "$app"/*) echo "Output must be outside the app." >&2; exit 1 ;;
esac
if [[ -d "$output" || -L "$output" ]]; then
    echo "Expected a regular .dmg destination." >&2
    exit 1
fi
tmp=$(mktemp -d "$outdir/.lumawake-dmg.XXXXXXXX")
trap 'rm -rf "$tmp"' EXIT
trap 'exit 1' HUP INT TERM

mkdir "$tmp/volume"
/usr/bin/ditto --norsrc "$app" "$tmp/volume/LumaWake.app"
/usr/bin/codesign --verify --strict --deep "$tmp/volume/LumaWake.app"
ln -s /Applications "$tmp/volume/Applications"

/usr/bin/hdiutil makehybrid -quiet -hfs -hfs-volume-name LumaWake \
    -hfs-openfolder "$tmp/volume" -o "$tmp/volume.dmg" "$tmp/volume"
/usr/bin/hdiutil convert -quiet "$tmp/volume.dmg" -format UDZO -o "$tmp/LumaWake.dmg"
/usr/bin/hdiutil verify "$tmp/LumaWake.dmg"
mv -f "$tmp/LumaWake.dmg" "$output"
echo "Created $output"
