# Lattice

**A native Matrix chat app for Mac, built with Swift, SwiftUI and Rust.**

![Lattice in dark mode showing the Studio Space, a conversation in #general, an image attachment, reactions and a thread](screenshots/lattice-dark.png)

## Lightweight by design

Lattice runs natively on your Mac to keep chat fast and avoid Electron’s extra RAM overhead.

In a local test of Lattice 0.7.0 on Apple silicon, **RAM use averaged 114 MB** across five checkpoints during 500 room switches. For 95% of switches, the app received the first message data in **under 79 ms**. Memory can briefly spike higher, especially at launch. [See the measurements](DEVELOPMENT.md#performance-measurements).

## Features

- **Spaces and direct messages.** Organize rooms by community, star favourites and see where you’ve been mentioned.
- **Replies and threads.** Follow a side conversation, jump to the original message or pick up where you left off.
- **Message tools.** Format text with Markdown, mention people with @, react with emoji and edit sent messages.
- **Photos and files.** Paste a screenshot, drag in a file or play audio and video right in the conversation.
- **Search.** Press **⌘K** to find a room or **⌘F** to search messages and senders, including older history.
- **Private conversations.** Verify devices, restore backed-up encrypted history and choose whether to share read receipts.
- **Mac notifications.** Get alerts for mentions, mute individual rooms or keep notifications off.

## Get started

Lattice requires **macOS 26 or later**. The first download will be available on [GitHub Releases](https://github.com/CicerBro/lattice/releases).

Once it’s available, open the DMG or unzip the ZIP file, then drag **Lattice** into your **Applications** folder.

Open Lattice and choose **Explore local preview** to try it without an account. To sign in, enter your Matrix server address, username and password. Your server needs to support password login and Sliding Sync.

**Missing older encrypted messages?** Keep your other device signed in. Open **Settings → Account** to verify this Mac or [restore your history with a recovery key](DEVELOPMENT.md#device-verification-and-recovery).

[Developer guide](DEVELOPMENT.md) · [Architecture](ARCHITECTURE.md)
