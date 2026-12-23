# Milestone 1

### S-01 Resume my account
Sign in with a homeserver and password and return on the same device.
- [snap] The login window also offers a local preview.
- [self] Reopen the SDK SQLite store using an isolated Keychain entry.
- [manual] Quit and relaunch the signed app to confirm Keychain access.

### S-02 Open a room
Choose a joined room and read older messages.
- [self] Synchronize the joined list and paginate real events.
- [snap] Selection, topic and composer refer to the same room.
- [unit] Inserting history preserves event order, even with invisible state events.

### S-03 Send text
Press Return to send to the selected room.
- [self] A second test account reads the decrypted text.
- [self] Shift-Return inserts a newline. A room switch keeps the draft separate.

### S-04 Check performance
Switch repeatedly and scroll long histories.
- [self] Record release memory with loopback sync and scroll timings with synthetic conversations.

### S-05 Reply to a message
Choose a message, quote it, and send a reply.
- [snap] Show a one-line excerpt and connector. Highlight a reply to the signed-in user.
- [self] Check the reply event ID after decryption by another account.

# Milestone 2

### S-06 Settings
UX: Open Settings from the app menu, ⌘, or the account menu. Select Dark, Light or System.
- [self] Dark is the first-launch default and ⌘, opens Settings.
- [snap] Show the appearance picker in both themes.
Status: done

### S-07 Spaces
UX: Select a Space in the left rail to see its joined rooms. Home clears the filter.
- [self] A real Space includes the correct joined rooms.
Status: done

### S-08 Avatars
UX: Show Matrix avatars in rows and on the rail. Use initials if missing.
- [self] Download and decode an authenticated Matrix avatar.
Status: done

### S-09 Reactions
UX: Hover a message to choose an emoji. Click a chip to toggle it.
- [self] A remote account sees both the reaction and its removal.
Status: done

### S-10 Attachments
UX: Use the plus button, review the file and press Return. Save downloads through a native panel.
- [snap] Show an attached file above the caption field.
- [self] Return sends an attachment and the timeline button chooses the same download.
- [self] Images and files round-trip in encrypted chat.
Status: done

## Milestone 2 follow-up

### S-11 Navigation and names
UX: Use a lighter rounded face in the chat. Show the pointing hand on rooms, Spaces and names. Click a sender or a quoted sender to inspect and copy their Matrix ID.
- [self] Open both profile cards in a populated timeline.
- [snap] Review active and inactive room weights in both appearances.
Status: done

### S-12 Settings window
UX: Open Settings from the gear or ⌘,. Review account details and shortcuts, choose an appearance and control room avatars and topics.
- [self] Default to Dark on first launch and restore preferences from isolated defaults.
- [snap] Show all three panes in both appearances.
Status: done

# Milestone 3

### S-13 Device trust and recovery
UX: Check device trust and backup availability in Account. Offer setup only when safe and restore an existing backup with a recovery key.
- [self] Create recovery on an isolated new account, protect the existing backup and restore on another device.
Status: done

### S-14 Verify another session
UX: Request or accept verification for your own Matrix account. Compare the displayed emoji or numbers on both devices, confirm a match or cancel.
- [self] Compare SDK data on two loopback sessions, cancel a request, then verify and check trust.
- [snap] Show the comparison prompt with sample emoji in both themes and review the signed-in test account.
Status: done

# Milestone 4

### S-15 Profile memory
UX: Separate launch, room switching and profile popovers in the release measurements.
- [self] Compare sampled physical footprint and allocation categories with a new offline preview.
Status: done

### S-16 Recover open history
UX: Explain missing history keys and offer verification, recovery and retry from an affected timeline.
- [self] Sign in on a new device, load unavailable history, restore the backup and read the open timeline.
Status: done

### S-17 Unread counts and mentions
UX: Identify unread rooms and mentions in the room list and Spaces.
- [self] Receive a mention in an encrypted test room and check both counts.
Status: done

### S-18 Read receipts
UX: Mark the visible end of a conversation read and offer control over public read receipts.
- [self] Verify private receipts clear both counts and a public receipt appears on the sender’s timeline.
Status: done

### S-19 Notifications
UX: Opt into macOS notifications for new messages or mentions. Open the correct room from a notification.
- [self] Receive a Matrix notification for a real encrypted mention. Check focus, preferences, duplicates and routing using a preview.
- [manual] Allow notifications in macOS, send a mention from another client and click its banner.
Status: done

# Milestone 5

### S-20 Timeline performance
UX: Switch rooms and page through history with less repeated layout work.
- [self] Measure five height passes through 1,135 rows and compare live switches.
Status: done

### S-21 Message editing and removal
UX: Open the actions menu on your own sent messages to edit text or confirm removal.
- [self] Observe the updated text and redaction on a second device.
Status: done

### S-22 Search
UX: Press ⌘F to find messages in a conversation, navigate matches and load older pages.
- [self] Check case-insensitive search and selection in existing history.
Status: done

### S-23 Persistent favourites
UX: Star rooms and see that choice on the next Matrix sync.
- [self] Verify the Matrix favourite flag after reopening the account.
Status: done

# Milestone 6

### S-24 Invitations and conversations
UX: Use the plus button to accept or decline invitations, start encrypted direct chats and create or join rooms.
- [self] Test membership, invitation responses and direct room reuse on loopback.
Status: done

### S-25 Room management
UX: Use room details to rename a room, change its topic, invite someone or confirm leaving.
- [self] Check metadata and membership changes on the server.
Status: done

### S-26 Nested Spaces
UX: Navigate children from a parent Space, return to its parent and see only relevant rooms.
- [self] Check the parent and child filters on a nested hierarchy.
Status: doing

# Milestone 7

### S-27 Inline playback
UX: Start audio and video inside a message, use native controls, and release playback resources on room change.
- [self] Play local media and check an encrypted transfer.
Status: todo

### S-28 Release preparation
UX: Provide a versioned signed build with repeatable verification and packaging.
- [self] Check the installed bundle, distribution archive, snapshots and performance.
Status: todo
