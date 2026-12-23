#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
dest=$(mktemp -d /tmp/Lattice-shots.XXXXXX)
app="${1:-${LATTICE_APP_DIR:-$HOME/Applications}/Lattice.app/Contents/MacOS/Lattice}"
swift -suppress-warnings tools/video-fixture.swift "$dest/Colour bars.mp4"
export APP_STORE=$dest/test APP_SNAPSHOT=$dest
"$app"
swift tools/check-layout.swift --unit 0.5 "$dest"/*-layout.json
"$app" --image-check
"$app" --benchmark
