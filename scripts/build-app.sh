#!/bin/sh
# Builds build/Vein.app: the binary, the icon, Info.plist and the licenses, signed ad hoc.
# Uses only Blood and tools that come with macOS and Xcode.
set -eu
cd "$(dirname "$0")/.."
BLOOD="${BLOOD:-$HOME/.blood/bin/blood}"
app=build/Vein.app
iconset=build/Vein.iconset

rm -rf "$app" "$iconset"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$iconset"

# Images of 64 px and below come from the simplified drawing.
render() { # PIXELS NAME
    if [ "$1" -le 64 ]; then svg=assets/icon/vein-icon-small.svg; else svg=assets/icon/vein-icon.svg; fi
    sips -s format png -z "$1" "$1" "$svg" --out "$iconset/$2.png" >/dev/null
}
for points in 16 32 128 256 512; do
    render "$points" "icon_${points}x${points}"
    render "$((points * 2))" "icon_${points}x${points}@2x"
done
iconutil -c icns "$iconset" -o "$app/Contents/Resources/Vein.icns"

# The accent color. Only Xcode has the tool, not the Command Line Tools; without it macOS uses its own blue.
if actool=$(xcrun --find actool 2>/dev/null); then
    "$actool" packaging/Assets.xcassets --compile "$app/Contents/Resources" --platform macosx \
        --minimum-deployment-target 15.0 --accent-color AccentColor \
        --output-partial-info-plist build/assets.plist >/dev/null
else
    echo "note: no Xcode, so controls keep the system's accent color" >&2
fi

"$BLOOD" build vein.main -o "$app/Contents/MacOS/vein"

version=$(sed -n 's/^ *version: "\(.*\)"$/\1/p' package.blood)
[ -n "$version" ] || { echo "no version in package.blood" >&2; exit 1; }
sed "s/@VERSION@/$version/g" packaging/Info.plist >"$app/Contents/Info.plist"
plutil -lint "$app/Contents/Info.plist" >/dev/null

# The binary contains the converted filter lists, so their license and credit travel with it.
cp LICENSE NOTICE "$app/Contents/Resources/"
cp filterlists/LICENSE "$app/Contents/Resources/LICENSE-filterlists"

codesign --force --sign - "$app"
echo "built $app"
