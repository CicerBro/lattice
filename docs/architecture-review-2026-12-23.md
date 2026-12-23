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

## Recommendation

Keep the current interfaces for this release. Move to RoomDraft before adding multiple files or persistent drafts. The present code has one attachment per message and passes the existing room-switch tests.

## Alternatives considered

Keep SDK listener types separate. Each handles a different generated enum. A common abstraction would still require each switch. Retain the native table and session image cache, both of which handle reuse and cancellation for multiple views.
