<p align="center"><img src="branding/logo.png" width="120" alt="Vextera icon"></p>
<h1 align="center"><b>Vextera</b></h1>
<h4 align="center">A Matrix client for Android and Linux, based on Extera.</h4>
<p align="center">
    <a href="https://github.com/Velcorn/Vextera/actions/workflows/vextera.yaml"><img src="https://github.com/Velcorn/Vextera/actions/workflows/vextera.yaml/badge.svg?branch=dev" alt="Build"></a>
    <a href="https://github.com/Velcorn/Vextera/actions/workflows/tests.yaml"><img src="https://github.com/Velcorn/Vextera/actions/workflows/tests.yaml/badge.svg?branch=dev" alt="Tests"></a>
    <a href="#tests"><img src="https://img.shields.io/endpoint?url=https%3A%2F%2Fraw.githubusercontent.com%2FVelcorn%2FVextera%2Fbadges%2Fcoverage.json" alt="Coverage of Vextera code"></a>
    <a href="https://github.com/Velcorn/Vextera/releases/latest"><img src="https://img.shields.io/github/v/release/Velcorn/Vextera?label=release" alt="Latest release"></a>
    <img src="https://img.shields.io/badge/platform-Android%20%7C%20Linux-1450A8?style=flat" alt="Android and Linux">
    <a href="LICENSE"><img src="https://img.shields.io/badge/license-AGPL%20v3-2B6DBE.svg?style=flat" alt="AGPL v3"></a>
</p>
<p align="center"><b><a href="https://github.com/Velcorn/Vextera/releases">Releases</a></b> · <a href="VEXTERA_PRIVACY.md">Privacy</a> · <a href="VEXTERA.md">Maintainer notes</a></p>

> [!WARNING]
> **Vextera is a personal project**, made for my own use and almost entirely
> vibe coded with AI assistance. Use it at your own risk.

## About

Vextera is a fork of [Extera](https://source.extera.xyz/Extera/Extera), a Matrix
client based on [FluffyChat](https://github.com/krille-chan/fluffychat). It is
**not** affiliated with or supported by Extera, so please don't report its
issues upstream.

## What's different from Extera

Vextera includes everything Extera has, plus these changes:

### Chat list and navigation

- **Header:** shows the app logo instead of the app name and follows the Minimal app icon setting.
- **Unified chat list** (optional) across all accounts. Switch accounts from
  Settings without leaving it; drafts are kept per account.
- **Bottom navigation** for search and settings, with the spaces rail hidden in
  column mode. New-chat button in the app bar and a contextual mark-all-read button.
- **Unread options:** start in the Unread tab, or hide it when empty.
- **Draft badges** on chats with unsent text.
- **Quick switcher** for recent chats: Ctrl+K on desktop, swipe up on the input bar on mobile.
  It shows who is typing and can be limited to chats you were active in.
  Drag it up to see eight chats instead of four.
- **Local chat names** that only you see.

### Bridged chats (Telegram, WhatsApp, Signal, ...)

- **Bridge badge** on chat avatars and bridge details in message info.
- **Muting:** a setting to mute notifications from bridged chats.
- **Read receipts** that work with bridges: in 1:1 chats, any message, sticker or
  reaction from the other person counts as read, which fixes the stuck single check in Telegram chats.

### Search and history

- **Search filters:** Discord-style filters when searching in a chat: who sent it (`from:`), what it
  contains (`has:` link, image, video, file or voice) and when (`before:`,
  `after:`, `on:`). Add them with buttons or by typing. They work in encrypted
  chats because messages are checked on your device.
- **Jump** to a date or to the beginning of a chat.

### Messaging

- **Quick edit:** double tap your own message to edit it.
- **Emoji autocomplete** also matches short names. Composer suggestions work with the keyboard.
- **Emoji and sticker button** can be hidden.
- **Gallery app** (Android): pick photos and videos in a gallery app of your choice, by default
  Fossify Gallery if installed, otherwise the Android photo picker.
- **Attachment menu:** choose what the + button offers.
- **Send dialog:** shows the selected files as tiles; add more or remove some before sending.
- **Image viewer:** double tap zooms in steps (2.5x, then 5x).
- **Media, links & files:** a Telegram-style overview in chat details.
  Long-press an item to jump to its message, save or share it; swipe between
  images and videos in the viewer.
- **Chat details** are trimmed: admin items grouped, unused ones hidden in bridged chats.
- **Voice messages** can be recorded on Linux and Windows. Those recorded on
  Android also play in bridged WhatsApp chats.
- **EXIF removal** no longer recompresses the image.

### Settings and look

- **Search** in Settings.
- **Themes:** Choose Dracula as a base color and optionally enable Pure Black for AMOLED.
  Long-press a color to see its name.
- **Song colors:** colors from the cover of the current song on Android, with
  [Noxio](https://github.com/Velcorn/Noxio) or any other player that shares its
  cover. When the music is paused or has no cover, your chosen color returns.
  Off by default. Requires notification access.
- **Branding:** Vextera name and logo, an optional minimal Android launcher icon, a line
  notification icon, a Vextera downloads folder, and in-app source and
  changelog links to GitHub.

### Linux and Android

- **Inline video playback** on Linux (media_kit/mpv).
- **Saving several files** at once.
- **Arch Linux package** in a pacman repository.
- **ARM64-only Android APK** for a smaller download.

## Install

- **Android (ARM64):** [Download the APK from the latest release](https://github.com/Velcorn/Vextera/releases/latest).
- **Arch Linux (x86_64):** install `vextera` from the pacman repository. See the [setup instructions](VEXTERA.md#arch-linux).

Vextera has its own app ID and installs alongside Extera.

## Building

You need Flutter and a checkout of the Matrix Dart SDK at `../matrix-dart-sdk`.
Run `scripts/vextera/rebrand.sh` before building. GitHub Actions builds and
publishes releases. See the [maintainer notes](VEXTERA.md) for details.

## Tests

```bash
flutter test --coverage
python3 scripts/vextera/coverage.py coverage/lcov.info
```

GitHub Actions runs the analyzer and the tests on every push to `dev`. The
coverage badge counts only the source files Vextera adds, not the code that
comes from Extera.

## Privacy

See the [Vextera privacy notice](VEXTERA_PRIVACY.md).

## Credits & License

Built on [Extera](https://source.extera.xyz/Extera/Extera), which is based on
[FluffyChat](https://github.com/krille-chan/fluffychat). Thanks to all their
contributors.

Free Software under the [GNU Affero General Public License v3.0](https://www.gnu.org/licenses/agpl-3.0.html),
like Extera. See [LICENSE](LICENSE).
