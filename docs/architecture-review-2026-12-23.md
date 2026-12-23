# Milestone 2 architecture review

The largest Swift source is Chat.swift at 315 lines. The SDK boundary remains in LatticeKit. The latest feature changed both targets, with most UI changes in the composer and reusable rows.

## Room drafts [Worth exploring]

**Files** include Chat.swift (315 lines), Attachments.swift in Lattice (172 lines), and Composer.swift (82 lines).

**Signal and problem** A single message can now carry text, a reply and a file. Three dictionaries hold these values. Sending, upload completion, failure and sign-out must agree about which values to clear. For example, a user can edit the caption while a file uploads.

**Proposal** Add a RoomDraft value with text, reply and file, keyed by room ID. Give it a method to clear the submitted fields while preserving edits made during an upload. Leave task lifetimes with Chat.

**Benefits** This improves locality for draft changes and enables testing completion and failure as value transitions without AppKit.

**Proof** Check room isolation, failed uploads, concurrent edits, cancellation and send completion. Repeat the keyboard, caption, encrypted reply and screenshot checks and compare the room-switch measurements.

**Plan** First commit the value type and transition tests. Then migrate Chat, the composer and the attachment controls together.

## Milestone 3 check-in

The verification state machine lives in LatticeKit and runs in both the app and Checks. The two-device test exercises rejection, stale confirmation, retry and success through this interface. The app owns the confirmation UI and never computes verification data. No new module split is needed. Verify.swift now spans about 300 lines. Split snapshot capture from the benchmarks when adding more screens.

## Milestone 4 check-in

DirectorySync keeps the ordered room edits separate from the bounded notification stream. The listener projects room metadata and flags without keeping events alive. ReadingPosition owns the focus and scrolling checks, and Chat verifies the room and event before sending receipts. The SDK handles the actual backup import and timeline retry. No urgent structural change emerged.

### Split directory and conversation listeners [Worth exploring]

Streams.swift has grown to 322 lines. Directory updates now run a serial projection task, while timeline changes remain synchronous. Move the two listener families to separate files before adding nested Spaces, keeping the current package interface and ordered edit tests. Compare loopback selection latency and memory after the move. Sharing one listener abstraction would hide the different backpressure requirements.

## Recommendation

Keep the current interfaces for this release. Move to RoomDraft before adding multiple files or persistent drafts. The present code has one attachment per message and passes the existing room-switch tests.

## Alternatives considered

Keep SDK listener types separate. Each handles a different generated enum. A common abstraction would still require each switch. Retain the native table and session image cache, both of which handle reuse and cancellation for multiple views.

## Milestone 5 check-in

RoomFind scans a snapshot of the active conversation off the main actor. The table caches up to 4,096 body heights at the current width. Matrix owns favourites, edits and redactions. Keep the existing boundaries. As membership changes arrive, preserve the original list indices in an unfiltered buffer and expose invitations separately. No major refactor is needed for this change.

## Milestone 6 check-in

The SDK supplies a single ordered list for both invitations and joined rooms. SpaceGraph derives navigation from local child events, and the three-level test exercises the SDK boundary. Keep room actions in LatticeKit. Verify.swift is now over 350 lines, so move fixture rendering out when adding playback tests. Keep player lifetime independent of chat drafts.

## Milestone 7 check-in

SnapshotPages and PlaybackChecks now isolate fixture construction from Verify. The media controls depend on AVKit and LatticeKit's scoped PlaybackFile. Only LatticeKit owns SDK handles. The foreground timeline task starts from selection and cancellation follows the room's lifetime. Keep one live conversation. Before supporting long-running background playback, first design an explicit playback owner and test suspension and logout.

The image scheduler now limits requests before they reach the loader. It skips work for rows that left the screen while waiting. The next performance investigation should target window graphics and the long-history retention policy. The 4,096-entry limit applies to text measurements, not loaded events.
