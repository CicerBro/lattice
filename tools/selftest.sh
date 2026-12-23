#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
swift build -c release --product Checks
checks="$(swift build -c release --show-bin-path)/Checks"
if [[ "${1:-}" == --live ]]; then
    uv run --python 3.12 --with 'matrix-synapse==1.167.1' python tools/synapse.py "$checks" "${LATTICE_APP_DIR:-$HOME/Applications}/Lattice.app/Contents/MacOS/Lattice"
else
    "$checks"
fi
