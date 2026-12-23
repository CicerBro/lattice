# Lattice
A lightweight desktop client for a single Matrix account. Lattice is a working name.

## Replaces
A browser tab running Cinny.

## Main jobs
1. Sign in once and resume on the same Matrix device.
2. Browse Spaces, switch between joined rooms and scroll back without losing position.
3. Exchange text, replies, emoji reactions and attachments in encrypted conversations.
4. Verify another session and recover backed-up message keys.
5. Find unread conversations and mentions, control receipt sharing and opt into notifications.
6. Edit, remove and find messages. Sync favourites through the account.
7. Respond to invites, create chats and navigate nested Spaces.
8. Play supported audio and video in context.

## Data
The Matrix Rust SDK owns crypto, events and SQLite state. Keychain stores the session and database passphrase. Keep one live conversation and lightweight room summaries in Swift.

## Shape
One macOS 26+ window, SwiftUI navigation, AppKit timeline and composer, internet access to the chosen homeserver.

## System hooks
Keychain, keyboard navigation, native text selection and Notification Center.

## Reference
Discord screenshot supplied in chat, Cinny navigation.

## Look
Dark compact chat with a rail, room list, flat timeline and inset composer. Preserve space for reading.

## Later
Calls, multi-account switching, moderation and Space administration.
