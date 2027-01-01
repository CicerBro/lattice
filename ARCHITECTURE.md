# Lattice architecture

Swift Package Manager builds two executables. Both depend on LatticeKit, which alone imports MatrixRustSDK. The deployment target is macOS 26.

## LatticeKit

Account manages login, restoration and the Matrix client. Vault stores session credentials and the database passphrase in Keychain. DirectorySync owns the room and Space subscriptions. Conversation opens an SDK timeline, sends messages and toggles reactions. SDK listener callbacks project events into Sendable values before yielding them to AsyncStream. The ordered edit arrays preserve SDK offsets, including hidden events.

DirectorySync projects room summaries in order so async unread counts stay aligned with indexed room edits. A separate bounded stream holds up to 64 Matrix notifications with room metadata and flags. When previews are enabled, Incoming includes up to 240 characters of plain text or a media caption. LocalAlerts rechecks the preference before delivery. Raw events and media sources stay out of the stream. Conversation retries only the missing sessions in the loaded timeline after recovery.

Attachment retains a local file URL or the SDK media source description. Encrypted media descriptions can contain decryption keys. Keep them out of logs. The SDK handles encrypted transfers. ImageIO reads image dimensions and downsamples thumbnails outside the UI target.

DeviceCheck owns the Matrix verification controller and filters incoming requests to the signed-in user. Verification applies its events on the main actor. Only an explicit match for the current comparison can approve a request. The SDK supplies both the verification sequence and the independent device trust state. DeviceSecurity checks the server for a backup before enabling recovery. The recovery key stays in the setup sheet until the user confirms saving it.

## Lattice

SwiftUI owns navigation, Settings and the composer controls. Chat applies directory and timeline changes on the main actor. A generation token protects room changes against delayed responses. A room can retain its draft, reply and selected file while another room is open. Uploads keep their originating conversation until completion. Signing out clears drafts, cancels remaining uploads and replaces the account's image cache.

ReadingPosition checks window focus, visibility, the bottom row and a 650 ms dwell before asking Chat to acknowledge the latest visible message. LocalAlerts consumes the notification stream for the active sync, remembers the last 128 event IDs and checks the receiving device before routing clicks. UserNotifications permission is requested in response to a setting change.

Explicit sidebar read actions use Matrix room receipts and clear manual unread flags without switching timelines. NotificationMutes stores deadlines in the account directory and recomputes affected rooms when Space membership changes. LocalAlerts waits for the first Space snapshot before filtering incoming alerts. These local mutes leave account-wide Matrix push rules unchanged.

TimelineSlot keeps each SDK event’s receipt positions, including those on hidden events, and excludes the current user. After each batch, visiblePosts places each reader once on the latest message at or before that position from a different sender. Only receipts on that message retain their timestamps. Visible receipts share the room roster and avatar cache.

AppKit reuses the table, message cells and text editor. Pictures coalesces requests by source and uses NSCache with a 32 MiB cost target and 512 entries per session. Views keep their displayed images. These limits exclude in-flight transfers and SDK storage.

## Room and media lifecycle

The list projection keeps invitation positions intact. Chat derives joined rooms and pending invitations separately. SpaceObserver coalesces membership and filter changes and reads child events from the local SDK state. SpaceGraph follows each edge iteratively with cycle detection and tracks the parents of shared children. Opening Spaces checks the homeserver’s joined room IDs against the SDK’s membership and room type data before reporting an empty list.

RoomFind searches loaded messages on a concurrent executor. A selection change clears its results. The table caches text measurements by row identity, current width and text for up to 4,096 entries. Reused rows refresh the remaining geometry independently. Pictures bounds concurrent work at four loads per session and rechecks cancellation after waiting.

InlinePlayback allocates its AVPlayer on demand. A retained SDK file handle owns the temporary media during playback. Starting another player or removing the row stops the previous player and releases its item, observations and file. Saved downloads remain separate.

## Local organization and threads

SidebarFolders projects a personal layout over the current SDK directory. It only groups items visible in the current section. It saves room IDs, per-section order, folder names and expansion state to a local JSON file in the account directory, separate from the encrypted SDK database. Sign-out removes that directory. A process-local drag payload includes a session identifier to reject stale drops.

Room and thread timelines share the SDK projection, rendering, search and pagination paths. Their draft keys and scroll anchors include the thread root where applicable. Text and reply targets persist in the SDK store. Files remain in memory or temporary local storage for this session.

## Voice and updates

LatticeKit owns MatrixRTC transport discovery, authorization and membership. VoiceSession starts the media engine on explicit join through MediaBridge. The separately packaged LatticeMedia dynamic library links LiveKit and WebRTC. The main executable does not link them. The lobby and room list use Matrix state. Leaving releases capture and rendering resources independently of the network request to remove membership.

Sparkle checks the signed appcast hosted on GitHub Releases. Signing keys remain in the release Mac’s Keychain. No updater starts in preview or automated checks.

## Checks

The Checks executable imports LatticeKit. A disposable Synapse instance exercises real SDK behavior. APP_SNAPSHOT selects the app's separate verification path for local fixtures, native controls and loopback performance measurements. Preview and snapshot modes bypass account restoration.
