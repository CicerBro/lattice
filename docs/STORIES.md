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

## Next
Device verification, Space navigation, reactions, notifications and attachments.
