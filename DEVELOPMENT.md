# Developing Lattice

[Back to Lattice](README.md) · [Architecture](ARCHITECTURE.md)

## Build and launch

Run `./build.sh --open` with Swift 6.2 or newer. The first build downloads the pinned Matrix Swift package and binary framework. The script installs a signed local build at `~/Applications/Lattice.app`. Quit a running copy before opening a rebuild. A full Xcode installation enables the Icon Composer asset compiler. Command Line Tools alone use the SVG icon fallback.

For an isolated build, set `export LATTICE_APP_DIR="$PWD/work/install"` before running the build and test commands. Use **Explore local preview** or the disposable test server for automated checks. Never run them against a personal account.

## Local release

After verifying the release build, run `tools/package.sh`. It packages the installed app, hashes the ZIP and validates the signature on the extracted copy. The output goes to `work/releases` by default. Use `LATTICE_APP_DIR` consistently for a staged build and its tests. The default release is for local use. A public release still needs distribution signing, notarization and a review of third-party notices.

Swift Package Manager resolves the pinned Matrix Swift bindings in `.build/checkouts/matrix-rust-components-swift`. The package downloads MatrixSDKFFI.xcframework to `.build/artifacts/matrix-rust-components-swift/MatrixSDKFFI`. Its macOS static archive is linked into the executable. Launching the installed app does not require the project, the checkout or a Rust toolchain.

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

## Performance measurements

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
