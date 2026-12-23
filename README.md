# Lattice

A native Matrix client for macOS 26+. Lattice is a working name. Browse joined rooms by Space, read paginated history, and exchange messages, replies, reactions and attachments on one account. The SwiftUI window embeds a reusable AppKit table and an NSTextView composer. MatrixRustSDK 26.12.21 handles sync, encryption, delivery and local storage.

## Try it

Run `./build.sh --open` with Swift 6.2 or newer. The first build downloads the pinned Matrix Swift package and binary framework. The script installs a signed local build at `~/Applications/Lattice.app`. Quit a running copy before opening a rebuild. A full Xcode installation enables the Icon Composer asset compiler. Command Line Tools alone use the SVG icon fallback.

Choose **Explore local preview** to try the interface offline. Preview messages disappear when you leave. For a live account enter the HTTPS base URL for the homeserver's Matrix client API and a password-enabled account. This milestone requires Sliding Sync. Use the actual API URL if the server delegates to another host. This build has no browser-based OAuth or SSO flow.

- Dark is the default. Click the gear or press **⌘,** to open Settings. Appearance controls theme, room avatars and topics. Changes apply immediately and persist across launches.
- Select a Space in the left rail to see its joined rooms. The Lattice icon shows all rooms. Open nested Spaces above the room list. Use the up arrow to return to a parent. The rail counts mentions across descendants. Matrix avatars load on demand, with initials when a profile image is unavailable.
- Gray counts show unread messages. Red counts show mentions. A Space with unread rooms shows a dot or its total mentions.
- Open **Settings → Activity** for notifications and read receipts. By default, read positions sync privately when you pause at the bottom of a foreground conversation. Enable sharing to send public receipts.
- Notifications default to off. Choose **Mentions only** or **All allowed messages** and grant macOS permission. Lattice uses Matrix push rules while running, skips the focused room and shows the room name without message text. Click a notification to open its room.
- Press ⌘K to filter rooms, then choose a result. Press ⌘F to search loaded messages and sender names in this room. Use the arrows to navigate, **Load older** to include earlier history and Escape to close.
- Click the plus in the Space rail or press ⌘N to accept or decline invitations, join a room by ID or alias, create a private encrypted room or start a direct chat by full Matrix user ID. Lattice first checks for a joined encrypted direct room with that user.
- Open the info button in a room header to rename the room, change its topic, invite someone or leave. The server controls permissions. Name and topic changes are independent requests.
- Hover over your sent message and click the ellipsis to edit text or remove it. Removal asks for confirmation. Other clients can retain their own copies.
- Click a star in a room header to sync your favourites through Matrix. Preview stars remain local.
- Click the composer and press Return to send or Shift-Return for a newline.
- Click a sender’s name in a message or quote to see their profile and copy their Matrix ID. Hover over a message and click the reply arrow to quote it. Escape cancels the reply. A missing original shows a placeholder until the SDK supplies it or it loads in the active history. The NEW line follows the SDK read marker.
- Hover over a message and click the smiley to react. Choose from common emoji and existing reactions. Click a reaction count to add or remove yours.
- Click **+** and choose one file. Optionally add a caption or reply, then press Return. Click an image preview or file to save a copy. Click Play to download and play supported audio or video inline. Only one player runs at a time. Leaving the room stops playback. Use the file button below the controls to save a copy.
- Scroll to the top and choose **Load older messages**. Only the selected room has a live timeline. Paged history stays in the active conversation until you leave.
- Use the account menu to recover backed-up message keys or sign out. A lock indicates an encrypted room. It does not confirm the sender's identity.

## Device verification and recovery

Open **Settings → Account** to check this device and whether the homeserver has a key backup. Use Refresh after making changes on another device.

1. Choose **Verify With Another Device** and accept the request on an already verified device. An incoming request from your own account also appears above the timeline. Only accept requests you initiated.
2. Compare all seven emoji or all three numbers, in order, on both screens. If anything differs, select **Don’t Match**. Confirm on both devices only when the sequences agree.
3. Check the device status. A successful comparison and a verified device status are separate SDK signals. See the [Matrix verification specification](https://spec.matrix.org/latest/client-server-api/#short-authentication-string-sas-verification) for details.

A fresh password login can leave both rooms and direct messages missing old keys. Keep any working sessions signed in. Verify with a trusted session or use the existing recovery key. Lattice retries decryption in the open timeline after verification or recovery. **Retry** checks again as keys arrive. A new backup cannot restore keys that all devices have already lost.

On a verified device with recovery disabled and no existing server backup, **Set Up Recovery** creates a key. Save it securely before dismissing the sheet. Choose **Use Recovery Key** to restore backed-up history on a new device. Lattice does not reset an existing identity or replace a backup. A server that requires additional authentication to create a signing identity may need setup in another Matrix client.

## Local data

A separate UUID directory in `~/Library/Application Support/Lattice` holds the SDK's SQLite stores. The SDK receives a random passphrase. Keychain stores the session and passphrase. Passwords and recovery keys are not saved by the app. Drafts and message searches stay in memory. Signing out asks the homeserver to revoke this device and removes local data. Keep another verified client and a saved recovery method before signing out.

This is a development build. Ad hoc signing can cause macOS to request Keychain permission again after a rebuild. It has not been notarized. This build does not provide QR verification, Space administration, calls or browser sign-in.

## Local release

After verifying the release build, run `tools/package.sh`. It packages the installed app, hashes the ZIP and validates the signature on the extracted copy. The output goes to `work/releases` by default. Use `LATTICE_APP_DIR` consistently for a staged build and its tests. The default release is for local use. A public release still needs distribution signing, notarization and a review of third-party notices.

Swift Package Manager resolves the pinned Matrix Swift bindings in `.build/checkouts/matrix-rust-components-swift`. The package downloads MatrixSDKFFI.xcframework to `.build/artifacts/matrix-rust-components-swift/MatrixSDKFFI`. Its macOS static archive is linked into the executable. Launching the installed app does not require the project, the checkout or a Rust toolchain.

## Reproduce the checks

Run these commands from the repository root.

```sh
./build.sh
tools/selftest.sh
tools/selftest.sh --live
tools/grid-lint.sh
tools/snap.sh
```

The check target is an executable so it can also run with a toolchain lacking Swift Testing. The live check requires uv, port 18447 on loopback, and the installed build. It creates an ephemeral Synapse instance with two disposable users and an isolated Keychain item. It exercises session restoration, encrypted delivery, edits, redactions, favourites across devices, invitations, room metadata, direct chats, three Space levels, audio transfer, mentions and notification events, private and public receipts, server-side event type, history, Space membership, avatar thumbnails, reaction updates, attachment transfers, recovery of old messages on a new device, rejection and acceptance of a verification request, and switching in the installed app. Set `LONG_RUN=1` for 500 switches. A fresh macOS installation may need Rust to build Synapse.

The snapshot script uses local samples and prints the temporary output directory. It runs the layout checker and starts a separate process to test the composer, scrolling and memory.

Run `python3 tools/profile.py --rooms-only` to sample memory during launch, 200 room switches and four seconds of rest. It starts an isolated preview and writes a CSV and macOS footprint reports to a temporary directory.
