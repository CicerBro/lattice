#!/bin/zsh
set -euo pipefail
bin="$1"
contents="$2"
frameworks="$contents/Frameworks"
resources="$contents/Resources"
mkdir -p "$frameworks" "$resources"
cp "$bin/libLatticeMedia.dylib" "$frameworks/"
# Other SwiftPM products may remove staged frameworks while packaging.
for module in webrtc-xcframework/LiveKitWebRTC livekit-ffi-xcframework/RustLiveKitFFI; do
    name="${module:t}"
    ditto --arch "$(uname -m)" ".build/artifacts/$module/$name.xcframework/macos-arm64_x86_64/$name.framework" "$frameworks/$name.framework"
done
ditto "$bin/LiveKit_LiveKit.bundle" "$resources/LiveKit_LiveKit.bundle"
for name in client-sdk-swift webrtc-xcframework livekit-ffi-xcframework; do
    install -m 644 ".build/checkouts/$name/LICENSE" "$resources/$name-LICENSE.txt"
done
install -m 644 .build/artifacts/webrtc-xcframework/LiveKitWebRTC/LiveKitWebRTC.xcframework/LICENSE "$resources/WebRTC-LICENSE.txt"
install -m 644 .build/checkouts/client-sdk-swift/Sources/LiveKit/Broadcast/NOTICE "$resources/LiveKit-Broadcast-NOTICE.txt"
install -m 644 .build/checkouts/client-sdk-swift/NOTICE "$resources/LiveKit-NOTICE.txt"
install -m 644 .build/checkouts/client-sdk-swift/Sources/CLiveKitProto/LICENSE-nanopb.txt "$resources/"
