#!/bin/zsh
set -euo pipefail
cd "${0:A:h}"
config=release
[[ " $* " == *" --debug "* ]] && config=debug
swift build -c "$config" --product Lattice
swift build -c "$config" --product LatticeMedia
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
mkdir -p "$contents/MacOS" "$contents/Resources" "$contents/Frameworks"
sparkle=.build/artifacts/sparkle/Sparkle
framework="$contents/Frameworks/Sparkle.framework"
ditto "$sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework" "$framework"
install -m 644 "$sparkle/LICENSE" "$contents/Resources/Sparkle-LICENSE.txt"
tools/embed-media.sh "${bin:h}" "$contents"
cp "$bin" "$contents/MacOS/Lattice"
if [[ "$config" == release ]]; then
    # Keep the original in SwiftPM for diagnosis. Sign the stripped copy below.
    strip -S -x -no_code_signature_warning "$contents/MacOS/Lattice"
    strip -S -x -no_code_signature_warning "$contents/Frameworks/libLatticeMedia.dylib"
fi
install -m 644 .build/checkouts/matrix-rust-components-swift/LICENSE "$contents/Resources/MatrixRustSDK-LICENSE.txt"
sed -e "s/__BUILD__/$(date -u +%Y%m%d%H%M%S)/" Info.plist.in > "$contents/Info.plist"
if [[ -n "${SPARKLE_PUBLIC_KEY:-}" ]]; then
    python3 - <<'PY'
import base64, os
key = os.environ["SPARKLE_PUBLIC_KEY"]
if len(base64.b64decode(key, validate=True)) != 32:
    raise SystemExit("Expected Sparkle's base64-encoded public key")
PY
    plutil -replace SUPublicEDKey -string "$SPARKLE_PUBLIC_KEY" "$contents/Info.plist"
elif [[ -v SPARKLE_PUBLIC_KEY ]]; then
    plutil -remove SUPublicEDKey "$contents/Info.plist"
    plutil -remove SUFeedURL "$contents/Info.plist"
fi
if [[ -n "${LATTICE_GITHUB_REPO:-}" ]]; then
    [[ "$LATTICE_GITHUB_REPO" =~ '^[a-zA-Z0-9-]+/[a-zA-Z0-9_][a-zA-Z0-9._-]*$' && -n "${SPARKLE_PUBLIC_KEY:-}" ]] \
        || { echo "Set LATTICE_GITHUB_REPO=owner/repository and SPARKLE_PUBLIC_KEY for a fork" >&2; exit 1; }
    plutil -replace SUFeedURL -string "https://github.com/$LATTICE_GITHUB_REPO/releases/latest/download/appcast.xml" "$contents/Info.plist"
fi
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
sign=(codesign --force --sign "${identity:--}")
if [[ -n "$identity" && "$identity" != "-" ]]; then
    sign+=(--options runtime)
    if [[ "$identity" == "Developer ID Application:"* ]]; then sign+=(--timestamp); fi
    helpers="$framework/Versions/Current"
    "${sign[@]}" "$helpers/XPCServices/Installer.xpc"
    "${sign[@]}" --preserve-metadata=entitlements "$helpers/XPCServices/Downloader.xpc"
    "${sign[@]}" "$helpers/Autoupdate"
    "${sign[@]}" "$helpers/Updater.app"
    "${sign[@]}" "$framework"
fi
for library in "$contents"/Frameworks/{LiveKitWebRTC.framework,RustLiveKitFFI.framework,libLatticeMedia.dylib}; do
    "${sign[@]}" "$library"
done
"${sign[@]}" "$temp/Lattice.app"
codesign --verify --strict --deep "$temp/Lattice.app"
if [[ -d "$app" ]]; then mv "$app" "$temp/old.app"; fi
mv "$temp/Lattice.app" "$app" || { mv "$temp/old.app" "$app"; exit 1; }
echo "Installed $app"
if [[ " $* " == *" --open "* ]]; then open "$app"; fi
