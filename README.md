# Lattice

A native Matrix client for Mac, built with SwiftUI, AppKit and the Matrix Rust SDK.

**[Download Lattice for Apple silicon](https://github.com/CicerBro/lattice/releases/latest)** · macOS 26 or later · [Build from source](DEVELOPMENT.md#build-and-launch)

![Lattice in dark mode with Spaces, a room folder, an image and a thread](screenshots/lattice-dark.png)

## Install

Download the **arm64 ZIP** from [GitHub Releases](https://github.com/CicerBro/lattice/releases/latest), unzip it and drag **Lattice** into Applications. The matching `.sha256` file contains the archive checksum.

**Lattice v0.10.5 is ad hoc signed and has no Apple notarization.** macOS may block the first launch. Review [Apple’s guidance on opening downloaded apps](https://support.apple.com/en-us/102445) or [build locally](DEVELOPMENT.md#build-and-launch).

Choose **Explore local preview** to try Lattice without an account. To sign in, you need a Matrix homeserver that supports password login and Sliding Sync. Leaving preview resumes your saved session when available.

Choose **Lattice → Check for Updates** to check GitHub Releases. Automatic checks are opt-in under **Settings → Updates**. Sparkle verifies the signed update feed and archive.

## Using Lattice

- **Browse your rooms.** Home shows all joined rooms and direct messages. Favourites shows starred conversations, People lists direct messages, and Outside shows rooms that belong to none of your joined Spaces.
- **Customize the sidebar.** Choose which built-in groups appear on this Mac in **Settings → Sidebar**. If you hide Home, use the back arrow above the room list to return to all rooms.
- **Find your Spaces.** Click **Spaces** in the left sidebar to see the Spaces you’ve joined, including nested ones. A Space groups related rooms. You can join a room on its own or choose **Browse public Spaces** to find communities.
- **Organize conversations.** Drag a room or Space onto another to create a folder. Drop at a row’s edge to reorder items or move a whole folder. Layouts are local to the session and cleared on sign-out.
- **Move between rooms.** Press **⌘K** to jump across Spaces and DMs. Press **⌘F** to search decrypted messages and load older history in batches.
- **Follow a discussion.** Reply in a thread, jump to the original message, mention members and react with emoji. Hover over a reaction to see who used that emoji and when. Rooms and threads keep separate text drafts.
- **Share media.** Paste a screenshot or drop a file into the composer. Zoom images, save originals and play audio or video inline.
- **Get DM alerts.** Notifications are off by default. In Settings → Activity, set **Notify me** to **DMs and mentions** and allow notifications when macOS asks. Lattice respects Matrix notification rules and skips alerts for the conversation you’re viewing.
- **Find unread messages.** A gray dot marks unread conversations. Red badges count DMs and mentions allowed by Matrix and **Settings → Activity → Notify me**. Muted rooms and Spaces show neither. Choose **Off** to keep only gray dots.
- **Check the Dock.** The badge totals those DMs and mentions, counting each message once. Even with **All allowed messages** selected, ordinary room messages only get a gray dot. Turn off badges for Lattice in macOS Notification settings to hide the Dock count while keeping alerts.
- **Choose what alerts reveal.** Turn on **Show message previews** in Settings → Activity to include message text or attachment captions. Room previews start with the sender’s name, or their Matrix ID if the name is missing or ambiguous. Previews may appear on the Lock Screen. Turn the switch off to keep future alerts generic.
- **See who’s read a message.** Each reader’s avatar appears once, beside the latest message from someone else that their Matrix receipt covers. Click the avatars to see names and any receipt times for that message. Choose whether to share your own receipts in Settings → Activity.
- **Manage interruptions.** Right-click a room or Space to mark it as read or mute notifications on this Mac for 15, 30, or 60 minutes, one day, or forever. Right-click again to unmute. Space actions include rooms in nested Spaces.

## Devices and encrypted history

Press **⌘,** and open **Account → Devices**. The first row identifies this Mac. Each session shows its device ID and, when supplied by the homeserver, the last IP address and time seen. **Refresh Devices** requests the latest data. A [Matrix session’s last-seen details](https://spec.matrix.org/v1.17/client-server-api/#get_matrixclientv3devices) can lag by a few minutes. A shared network, proxy or VPN can make several devices show the same address.

If older messages are unreadable, keep any device that can still read them signed in. Under **Account → Security**, verify this Mac with that device or [restore a backup with your recovery key](DEVELOPMENT.md#device-verification-and-recovery).

## Voice and video

Join a persistent voice room in a Space without ringing everyone. Opening a voice room shows the lobby. LiveKit and WebRTC load only when you join. Choose audio only or turn on video. Lattice subscribes to visible video tiles.

Calls require a compatible MatrixRTC and LiveKit deployment. Media is encrypted in transit, but the media server can access it. Lattice blocks calls in encrypted rooms until end-to-end media encryption is supported.

## Performance

In two local Synapse tests of v0.10.0, Lattice used 108 and 117 MiB three seconds after 500 room switches. The highest sampled footprint was 309 MiB. A separate test with one synthetic video stream measured 88 MiB before joining, 277 MiB during playback and 89 MiB after disconnecting. [See the test setup and measurements](DEVELOPMENT.md#performance-measurements).

[Developer guide](DEVELOPMENT.md) · [Architecture](ARCHITECTURE.md)
