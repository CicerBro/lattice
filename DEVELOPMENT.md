# Developing Lattice

[Back to Lattice](README.md) · [Architecture](ARCHITECTURE.md)

## Build and launch

Run `./build.sh --open` with Swift 6.2 or newer. The first build downloads the pinned Matrix, LiveKit, WebRTC and Sparkle packages. The script installs a signed local build at `/Applications/Lattice.app` by default. Quit a running copy before opening a rebuild. A full Xcode installation enables the Icon Composer asset compiler. Command Line Tools alone use the SVG icon fallback.

For an isolated build, set `export LATTICE_APP_DIR="$PWD/work/install"` before running the build and test commands. Use **Explore local preview** or the disposable test server for automated checks. Never run them against a personal account. Launching with `--preview` skips session restoration. Choosing **Exit preview** checks for a saved Matrix device before offering a new login. If another session was saved during sign-in, choose **Resume session**.

## Conversations

- Drag a room, Space or folder toward the top or bottom of a row in the same section. A line marks where it will move. To group two items, drop one on the center of the other. You can also drag onto a folder, reorder items inside it or drag an item back out. Click the header to collapse it. Right-click the folder to rename or ungroup it. Right-click a grouped room or Space to remove it from the folder. The local layout is saved with the session and removed at sign-out. Search results, Favourites, People and Outside stay flat.
- Click a room or DM to reuse the current tab. Shift-click, ⌘-click, or right-click and choose **Open in New Tab** to open a separate tab. Selecting a room that is already open focuses its tab. Drag a tab left or right to change its position. When the tabs no longer fit, scroll horizontally or use **Show all tabs** to pick a room. With multiple tabs open, click the × to close a tab or press ⌘W or ⌃W to close the active one.
- Press ⌘K to switch between joined rooms and direct messages across Spaces. Use the arrow keys and Return, or Escape to cancel. The sidebar field filters the current list.
- Right-click a room or Space to mark it as read without opening it. This respects the public receipt preference. **Mute Notifications** silences alerts and hides unread indicators on this Mac without marking messages as read. A muted Space covers its nested rooms, including new ones. Unmuting it preserves independent room mutes. Local mutes survive restarts and clear at sign-out.
- Right-click a message to reply, react, jump to the original, or start a thread. The speech bubbles in the header open the thread browser. Press ⌘[ to return to the room. Drafts are separate for each thread. A failed message has retry and discard actions.
- Press ⌘F to search locally by sender or text. Search older loads up to five more pages per request. Room and thread bookmarks retain up to 128 reading positions during this session.
- Press ⇧⌘M for members. Your row reflects this Mac’s connection. Other rows refresh every minute while the panel is active. If the server reports someone offline but shows activity in the last five minutes, the panel says **Active recently**. A bare offline response can mean presence is disabled, so the panel shows the Matrix ID instead.
- Type @ and part of a name to insert a Matrix ID. Typing notices and public receipts are opt-in under Settings → Activity. Room details control server-side muting.
- Drop one file onto the composer or paste an image. Review it and press Return to send. File selections do not survive a restart. Click a received image to zoom or save the original.
- Press ⌘N and choose Discover to find public rooms and Spaces. Edit your profile or sign out another device under Settings → Account. Device removal supports password reauthentication when required.

## Calls

Use the plus beside Voice rooms in a Space to join a persistent room or create one with the required permissions. Selecting the room opens the lobby. Joining starts the microphone. Choose audio only to skip video. Browse other rooms while connected and use the controls above your account to return or leave. Closing the main window ends the call.

Calls require a MatrixRTC deployment advertising a compatible LiveKit service. This build uses one homeserver-advertised service. It does not ring the room. Calls use transport encryption and the media server can access the streams. Lattice blocks calls in encrypted rooms. Other clients may not recognize the voice room type or use the same service.

## Local release

After verifying the release build, run `tools/package.sh`. It packages the installed app, hashes the ZIP and validates the signature on the extracted copy. The output goes to `work/releases` by default. Use `LATTICE_APP_DIR` consistently for a staged build and its tests. The default signature is ad hoc. The v0.10.5 GitHub release uses this signature and is not notarized. For Developer ID distribution, sign with a Developer ID Application identity, notarize and staple the app before packaging, and review the bundled third-party notices.

Swift Package Manager resolves the pinned Matrix Swift bindings in `.build/checkouts/matrix-rust-components-swift`. The package downloads MatrixSDKFFI.xcframework to `.build/artifacts/matrix-rust-components-swift/MatrixSDKFFI`. Its macOS static archive is linked into the executable. Launching the installed app does not require the project, the checkout or a Rust toolchain.

### Sparkle and GitHub Releases

The app checks for updates from the latest public GitHub release when you choose Check for Updates. Daily checks are opt-in under Settings → Updates. Preview and snapshot modes skip the updater. Keep the signing private key on the release Mac. The pinned public key in `Info.plist.in` must match the Sparkle account `CicerBro.lattice`.

Run `tools/release.sh --dry-run` to validate packaging. Run `tools/release.sh` to generate and verify the signed appcast and archive. The script prints a separate publication command. Tag the matching commit and publish the ZIP, checksum and `appcast.xml` together as a stable release. The feed URL resolves through `releases/latest/download/appcast.xml`, while each archive URL points to a specific tag. Sparkle signatures do not replace Apple distribution signing and notarization.

For a fork, set `LATTICE_GITHUB_REPO` and `SPARKLE_PUBLIC_KEY` for the build and `SPARKLE_ACCOUNT` if the Keychain account differs. Set `SPARKLE_PUBLIC_KEY=''` to disable updates.

## Run the checks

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

Use `RTC_STICKY=1 tools/selftest.sh --live` for the sticky-event MatrixRTC path. The default tests the legacy OpenID path. Both use a local authorization fixture and check the server for membership changes and ringing events.

For a separate video benchmark, put `livekit-server` on PATH or set `LIVEKIT_SERVER` to its location, then run the following command.

```sh
uv run --python 3.12 --with livekit --with livekit-api python tools/call-benchmark.py
```

The test starts an isolated server on loopback ports 17880–17882. A synthetic participant publishes a 640 × 360 video. The app samples its physical footprint before joining, while rendering and after disconnecting. It checks that video subscriptions follow tile visibility. This test does not use a physical camera, microphone or personal account.

## Performance measurements

The [0.10.0 release build](https://github.com/CicerBro/lattice/commit/8f370d92598fa3092d97c7ad81a5383219e32a58) ran on Apple silicon with macOS 27.3. Two runs against disposable Synapse accounts alternated between a history room and an encrypted room. The first run overlapped part of the preview checks. The second ran separately. The table shows physical footprint sampled at checkpoints, including every 50 switches. These samples can miss short peaks.

| Test | After sync | Highest sample | Three seconds after 500 switches | First event p95 |
| --- | ---: | ---: | ---: | ---: |
| Legacy MatrixRTC fixture | 129 MiB | 135 MiB | 108 MiB | 94.6 ms |
| Sticky MatrixRTC fixture | 126 MiB | 309 MiB | 117 MiB | 90.6 ms |

Neither chat test joined a call. The second run reached 309 MiB at switch 400 and fell to 140 MiB by switch 450. First event timing measures data delivery, excluding drawing. The app exceeds the 100 MB chat goal.

The offline preview sampled every 25 ms peaked at 279 MiB on launch and 249 MiB during 200 switches, then settled at 75 MiB after four seconds. The macOS footprint report attributed 171 MB to unmapped graphics memory during interaction, versus 3 MB while idle. This explains the preview spike. The synced runs only recorded totals.

In a separate loopback video test, the offline preview used 88 MiB before loading LiveKit, 277 MiB while rendering a single synthetic stream and 89 MiB four seconds after disconnecting. The remote video subscription count went from zero to one and back to zero as the view appeared and disappeared. This excludes local capture and encoding.

### Earlier baseline

The [0.7.0 release build](https://github.com/CicerBro/lattice/commit/a4b8f8a2e924327a6c2cfe3cbc9d8979db851190) ran on Apple silicon with macOS 27.3 and a local Synapse server. The test switched 500 times between a room with message history and an encrypted room.

| Checkpoint | Physical memory footprint |
| --- | ---: |
| After initial sync | 103 MiB |
| 100 switches | 104 MiB |
| 250 switches | 108 MiB |
| 500 switches | 114 MiB |
| Three seconds later | 115 MiB |

The arithmetic mean of these five samples was 108.8 MiB, about 114 MB. This is a checkpoint average. Short spikes can fall between samples. A separate offline preview run peaked at 274 MiB during launch and 257 MiB during room switching.

The 95th percentile from room selection to the first message data reaching the app was 78.6 ms. That excludes the time to draw the screen. These figures cover local chat only. No Electron client was measured under the same conditions.

## Device verification and recovery

Open **Settings → Account** to check this device and whether the homeserver has a key backup. Use Refresh after making changes on another device.

1. Choose **Verify With Another Device** and accept the request on an already verified device. An incoming request from your own account also appears above the timeline. Only accept requests you initiated.
2. Compare all seven emoji or all three numbers, in order, on both screens. If anything differs, select **Don’t Match**. Confirm on both devices only when the sequences agree.
3. Check the device status. A successful comparison and a verified device status are separate SDK signals. See the [Matrix verification specification](https://spec.matrix.org/latest/client-server-api/#short-authentication-string-sas-verification) for details.

A fresh password login can leave both rooms and direct messages missing old keys. Keep any working sessions signed in. Verify with a trusted session or use the existing recovery key. Lattice retries decryption in the open timeline after verification or recovery. **Retry** checks again as keys arrive. A new backup cannot restore keys that all devices have already lost.

On a verified device with recovery disabled and no existing server backup, **Set Up Recovery** creates a key. Save it securely before dismissing the sheet. Choose **Use Recovery Key** to restore backed-up history on a new device. Lattice does not reset an existing identity or replace a backup. A server that requires additional authentication to create a signing identity may need setup in another Matrix client.

## Local data

A separate UUID directory in `~/Library/Application Support/Lattice` holds the SDK's SQLite stores. The SDK receives a random passphrase. Keychain stores the session and passphrase. Passwords and recovery keys are not saved by the app. The SDK saves room and thread drafts locally. Message searches run on this Mac. Signing out asks the homeserver to revoke this device and removes local data. Keep another verified client and a saved recovery method before signing out.

This is a development build. Ad hoc signing can cause macOS to request Keychain permission again after a rebuild. It has not been notarized. Browser sign-in and QR verification are unavailable.
