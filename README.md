# Lattice

A native Matrix client for macOS 26+. Lattice is a working name. Browse joined rooms by Space, read paginated history, and exchange messages, replies, reactions and attachments on one account. The SwiftUI window embeds a reusable AppKit table and an NSTextView composer. MatrixRustSDK 26.12.21 handles sync, encryption, delivery and local storage.

## Try it

Run `./build.sh --open` with Swift 6.2 or newer. The first build downloads the pinned Matrix Swift package and binary framework. The script installs a signed local build at `~/Applications/Lattice.app`. Quit a running copy before opening a rebuild. A full Xcode installation enables the Icon Composer asset compiler. Command Line Tools alone use the SVG icon fallback.

Choose **Explore local preview** to try the interface offline. Preview messages disappear when you leave. For a live account enter the HTTPS base URL for the homeserver's Matrix client API and a password-enabled account. This milestone requires Sliding Sync. Use the actual API URL if the server delegates to another host. This build has no browser-based OAuth or SSO flow.

- Dark is the default. Press **⌘,** or choose **Settings** from the account menu to switch to Light or follow the system. The app remembers your choice.
- Select a Space in the left rail to see its joined rooms. The Lattice icon shows all rooms. Spaces appear in a flat list. Matrix avatars load on demand, with initials when a profile image is unavailable.
- Press ⌘K to filter rooms, then choose a result.
- Click a star in a room header to add it to the session's starred list.
- Click the composer and press Return to send or Shift-Return for a newline.
- Hover over a message and click the reply arrow to quote it. Escape cancels the reply. A missing original shows a placeholder until the SDK supplies it or it loads in the active history. The NEW line follows the SDK read marker.
- Hover over a message and click the smiley to react. Choose from common emoji and existing reactions. Click a reaction count to add or remove yours.
- Click **+** and choose one file. Optionally add a caption or reply, then press Return. Click an image preview or file to save a copy. Audio and video appear as downloadable files.
- Scroll to the top and choose **Load older messages**. Only the selected room has a live timeline. Paged history stays in the active conversation until you leave.
- Use the account menu to recover backed-up message keys or sign out. A lock indicates an encrypted room. It does not confirm the sender's identity.

## Local data

A separate UUID directory in `~/Library/Application Support/Lattice` holds the SDK's SQLite stores. The SDK receives a random passphrase. Keychain stores the session and passphrase. Passwords and recovery keys are not saved by the app. Drafts and starred room choices are in memory. Signing out asks the homeserver to revoke this device and removes local data. Keep another verified client and recovery method until verification and backup setup are implemented.

This is a development build. Ad hoc signing can cause macOS to request Keychain permission again after a rebuild. It has not been notarized. Device verification, notifications, Space administration, calls and persistent favourites remain outside this milestone.

## Reproduce the checks

Run these commands from the repository root.

```sh
./build.sh
tools/selftest.sh
tools/selftest.sh --live
tools/grid-lint.sh
tools/snap.sh
```

The check target is an executable so it can also run with a toolchain lacking Swift Testing. The live check requires uv, port 18447 on loopback, and the installed build. It creates an ephemeral Synapse instance with two disposable users and an isolated Keychain item. It exercises session restoration, real encrypted delivery, server-side event type, history, Space membership, avatar thumbnails, reaction updates, attachment transfers and switching in the installed app. Set `LONG_RUN=1` for 500 switches. A fresh macOS installation may need Rust to build Synapse.

The snapshot script uses local samples and prints the temporary output directory. It runs the layout checker and starts a separate process to test the composer, scrolling and memory. See [measurements](docs/PERFORMANCE.md).
