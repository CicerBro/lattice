#!/bin/zsh
set -euo pipefail
cd "${0:A:h}"
config=release
[[ " $* " == *" --debug "* ]] && config=debug
swift build -c "$config" --product Lattice
bin="$(swift build -c "$config" --show-bin-path)/Lattice"
app="${LATTICE_APP_DIR:-$HOME/Applications}/Lattice.app"
if [[ -e "$app" && "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" != local.matrixmacos.Lattice ]]; then
    echo "Another app is installed at $app" >&2
    exit 1
fi
mkdir -p "${app:h}"
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
contents="$temp/Lattice.app/Contents"
mkdir -p "$contents/MacOS" "$contents/Resources"
cp "$bin" "$contents/MacOS/Lattice"
if [[ "$config" == release ]]; then
    # Keep the original in SwiftPM for diagnosis. Sign the stripped copy below.
    strip -S -x -no_code_signature_warning "$contents/MacOS/Lattice"
fi
install -m 644 .build/checkouts/matrix-rust-components-swift/LICENSE "$contents/Resources/MatrixRustSDK-LICENSE.txt"
sed -e "s/__BUILD__/$(date +%Y%m%d%H%M)/" Info.plist.in > "$contents/Info.plist"
if xcrun --find actool >/dev/null 2>&1; then
    tools/make_icon.sh
    cp -X Resources/{Assets.car,AppIcon.icns} "$contents/Resources/"
else
    mkdir "$temp/AppIcon.iconset"
    swift tools/icon.swift "$temp/AppIcon.iconset" Icon/AppIcon.icon/Assets
    iconutil -c icns "$temp/AppIcon.iconset" -o "$contents/Resources/AppIcon.icns"
    plutil -remove CFBundleIconName "$contents/Info.plist"
fi
identity="${SIGN_IDENTITY:-}"
if [[ -z "$identity" ]]; then
    identity=$(security find-identity -v -p codesigning 2>/dev/null | grep -m1 -o '"Apple Development: [^"]*"' | tr -d '"' || true)
fi
xattr -cr "$temp/Lattice.app"
codesign --force --sign "${identity:--}" "$temp/Lattice.app"
codesign --verify --strict "$temp/Lattice.app"
if [[ -d "$app" ]]; then mv "$app" "$temp/old.app"; fi
mv "$temp/Lattice.app" "$app" || { mv "$temp/old.app" "$app"; exit 1; }
echo "Installed $app"
if [[ " $* " == *" --open "* ]]; then open "$app"; fi
