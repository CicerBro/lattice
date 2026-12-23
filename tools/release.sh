#!/bin/zsh
# Prepare one signed, versioned GitHub release. Publishing is a separate step.
set -euo pipefail
cd "${0:A:h:h}"
if (( $# > 1 )) || [[ -n "${1:-}" && "$1" != --dry-run ]]; then
    echo "Usage: tools/release.sh [--dry-run]" >&2
    exit 2
fi

info="${LATTICE_APP_DIR:-$HOME/Applications}/Lattice.app/Contents/Info.plist"
bundle_value() { plutil -extract "$1" raw "$info"; }
version=$(bundle_value CFBundleShortVersionString)
build=$(bundle_value CFBundleVersion)
feed=$(bundle_value SUFeedURL)
key=$(bundle_value SUPublicEDKey)
repo=${feed#https://github.com/}
repo=${repo%/releases/latest/download/appcast.xml}
if ! [[ "$repo" =~ '^[a-zA-Z0-9-]+/[a-zA-Z0-9_][a-zA-Z0-9._-]*$' &&
        "$feed" == "https://github.com/$repo/releases/latest/download/appcast.xml" &&
        "$version" =~ '^[0-9]+\.[0-9]+\.[0-9]+$' && "$build" =~ '^[0-9]+$' ]]; then
    echo "Invalid GitHub feed, version or build number" >&2
    exit 1
fi
for flag in SUVerifyUpdateBeforeExtraction SURequireSignedFeed SURequireFeedBundleIdentifier; do
    [[ "$(bundle_value "$flag")" == true ]] || { echo "Missing $flag" >&2; exit 1; }
done
tag="v$version"
prefix="https://github.com/$repo/releases/download/$tag/"
mkdir -p work/releases
dir=$(mktemp -d "$PWD/work/releases/$tag.XXXXXX")
trap 'rm -rf "$dir"' EXIT
tools/package.sh "$dir"
archives=("$dir"/*.zip)
archive=$archives[1]
if [[ "${1:-}" == --dry-run ]]; then
    echo "PASS release package, update policy and GitHub URLs"
    echo "$feed"
    echo "$prefix${archive:t}"
    echo "Dry run skipped Keychain, signing and publication."
    exit 0
fi

bin=.build/artifacts/sparkle/Sparkle/bin
account=${SPARKLE_ACCOUNT:-${repo/\//.}}
storedKey=$("$bin/generate_keys" --account "$account" -p)
[[ "$key" == "$storedKey" ]] || { echo "Sparkle public key mismatch for $account" >&2; exit 1; }
"$bin/generate_appcast" --account "$account" --maximum-deltas 0 --download-url-prefix "$prefix" "$dir"
"$bin/sign_update" --account "$account" --verify "$dir/appcast.xml"
signature=$(python3 - "$dir/appcast.xml" "$archive" "$prefix" "$build" <<'PY'
from pathlib import Path
import sys, xml.etree.ElementTree as ET

feed, archive, prefix, build = sys.argv[1:]
zipfile = Path(archive)
channel = ET.parse(feed).find("channel")
ns = "{http://www.andymatuschak.org/xml-namespaces/sparkle}"
if channel.findtext(ns + "bundleIdentifier") != "local.matrixmacos.Lattice":
    raise SystemExit("Unexpected appcast bundle ID")
item, = channel.findall("item")
enclosure, = item.findall("enclosure")
if (item.findtext(ns + "version") != build or enclosure.get("url") != prefix + zipfile.name
        or enclosure.get("length") != str(zipfile.stat().st_size)):
    raise SystemExit("Appcast does not match the packaged build")
print(enclosure.attrib[ns + "edSignature"])
PY
)
"$bin/sign_update" --account "$account" --verify "$archive" "$signature"
trap - EXIT
echo "Verified signed appcast and archive in $dir"
echo "After pushing the matching tag, run this command to publish the verified files."
echo "gh release create $tag --repo $repo --verify-tag --latest --generate-notes \"$archive\" \"$archive.sha256\" \"$dir/appcast.xml\""
