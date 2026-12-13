# Vextera

Vextera is a personal fork of Extera made for my own use, almost entirely vibe
coded with AI assistance. It is not affiliated with or supported by Extera.
Use it at your own risk.

## What differs from upstream

Vextera includes everything Extera has, plus these changes:

**Chat list and navigation**
- Optional unified chat list across all accounts, titled with the app name.
  Switch accounts from Settings without leaving it; drafts are kept per account.
- Bottom navigation for search and settings, with the spaces rail hidden in
  column mode. New-chat button in the app bar and a contextual mark-all-read button.
- Unread options: start in the Unread tab, or hide it when empty.
- Draft badges on chats with unsent text.
- Quick switcher for recent chats: Ctrl+K on desktop, swipe up on the input bar on mobile.

**Bridged chats (Telegram, WhatsApp, Signal, ...)**
- Small bridge badge on chat avatars and bridge details in message info.
- A setting to mute notifications from bridged chats.
- Read receipts that work with bridges: a reaction or reply from the other
  person counts as read, which fixes the stuck single check in Telegram chats.

**Messaging**
- Double tap your own message to edit it.
- Emoji autocomplete also matches short names. Composer suggestions work with the keyboard.
- Option to hide the emoji and sticker button.
- Telegram-style "Media, links & files" overview in chat details, and a
  trimmed chat details page (admin items grouped, unused ones hidden in bridged chats).
  Long-press an item to jump to its message, save or share it; swipe between
  images and videos in the viewer.
- Voice message recording on Linux and Windows.

**Settings and look**
- Search in Settings.
- Dracula and Dracula AMOLED themes.

**Linux and Android**
- Inline video playback on Linux (media_kit/mpv) and saving several files at once.
- Arch Linux package in a pacman repository.
- ARM64-only Android APK for a smaller download.

**Branding**
- Vextera name and logo, an optional minimal Android launcher icon, a line
  notification icon, a Vextera downloads folder, and in-app source and
  changelog links to GitHub.

## Install

- Android (ARM64). [Download the APK from the latest release](https://github.com/Velcorn/Vextera/releases/latest).
- Arch Linux (x86_64). Install `vextera` from the pacman repository. See the [setup instructions](VEXTERA.md#arch-linux).

Vextera has its own app ID and installs alongside Extera.

## Building

You need Flutter and a checkout of the Matrix Dart SDK at `../matrix-dart-sdk`.
Run `scripts/vextera/rebrand.sh` before building. GitHub Actions builds and
publishes releases. See the [maintainer notes](VEXTERA.md) for details.

## Privacy and license

See the [Vextera privacy notice](VEXTERA_PRIVACY.md). Vextera is licensed under
the [AGPL-3.0](LICENSE).

## Credits

Vextera is based on [Extera](https://source.extera.xyz/Extera/Extera), which is
based on [FluffyChat](https://github.com/krille-chan/fluffychat).
