#!/bin/zsh
# Package the release bundle after running the checks against that same build.
set -euo pipefail
cd "${0:A:h:h}"
app="${LATTICE_APP_DIR:-$HOME/Applications}/Lattice.app"
app="${app:a}"
info="$app/Contents/Info.plist"
plutil -lint "$info"
[[ "$(plutil -extract CFBundleIdentifier raw "$info")" == local.matrixmacos.Lattice ]]
[[ -s "$app/Contents/Resources/MatrixRustSDK-LICENSE.txt" ]]
[[ -s "$app/Contents/Resources/Sparkle-LICENSE.txt" ]]
[[ -s "$app/Contents/Resources/WebRTC-LICENSE.txt" ]]
[[ -x "$app/Contents/Frameworks/Sparkle.framework/Versions/Current/Autoupdate" ]]
[[ -s "$app/Contents/Frameworks/libLatticeMedia.dylib" ]]
[[ -s "$app/Contents/Frameworks/LiveKitWebRTC.framework/LiveKitWebRTC" ]]
[[ -s "$app/Contents/Frameworks/RustLiveKitFFI.framework/RustLiveKitFFI" ]]
otool -L "$app/Contents/MacOS/Lattice" | grep -F '@rpath/Sparkle.framework/' >/dev/null
codesign --verify --strict --deep "$app"
version=$(plutil -extract CFBundleShortVersionString raw "$info")
build=$(plutil -extract CFBundleVersion raw "$info")
arch=$(lipo -archs "$app/Contents/MacOS/Lattice")
name="Lattice-$version-$build-$arch.zip"
out="${1:-$PWD/work/releases}"
mkdir -p "$out"
cd "$out"
ditto -c -k --keepParent --norsrc "$app" "$name"
shasum -a 256 "$name" > "$name.sha256"
shasum -a 256 -c "$name.sha256"
python3 - "$name" <<'PY'
import pathlib, subprocess, sys, tempfile
with tempfile.TemporaryDirectory() as output:
    subprocess.run(["ditto", "-x", "-k", sys.argv[1], output], check=True)
    app = pathlib.Path(output) / "Lattice.app"
    subprocess.run(["codesign", "--verify", "--deep", "--strict", app], check=True)
PY
echo "Verified $PWD/$name"
