# BPlayer

BPlayer is a performance-first, local-first audiobook player built with Flutter.
It turns local media and supported Bilibili videos, multipart videos, seasons,
series, favorites, and individual pages into editable albums that belong to the
user rather than mirroring a remote queue.

Windows is the primary development and verification host. Android and iOS are
the primary product targets, with Windows and macOS desktop support. See
[platform support](docs/platform-support.md) for current validation boundaries.

## Highlights

- Native audio playback with queue navigation, seeking, speed control, sleep
  timer, bookmarks, and persisted resume positions.
- Editable local albums with independent listening history, chapter order, and
  playback modes.
- English and Simplified Chinese interfaces with accessible compact and desktop
  layouts.
- Explicit Bilibili search, collection import, QR login, creator browsing, and
  previewed source synchronization.
- Permission-checked offline audio with bounded downloads, resumable transfers,
  integrity checks, and app-private storage.
- Versioned JSON backup and restore without transferring credentials or offline
  media.
- Native Android/iOS media controls and background-audio integration.

## Getting started

1. Download a package from the repository's Releases page and extract the full
   bundle. On Windows, keep the executable, DLLs, and `data/` directory together.
2. Launch BPlayer and verify a Bilibili account using the login page. Production
   keeps all library and playback navigation behind this account gate.
3. Choose **Import audio or video** for media you own or are authorized to use,
   then create or open an album and start playback.
4. For supported local audio, use the chapter menu's **Save offline** action to
   copy it into app-private storage.

Each verified Bilibili account owns a separate local workspace containing its
albums, history, preferences, and offline media. Logging out unloads but does not
delete that workspace. Restoring the application never starts playback
automatically. The production build contains no demo recordings or silent
fallback provider.

For complete feature behavior, privacy boundaries, backup details, history,
creator browsing, source sync, offline storage, and car mode, read the
[user guide](docs/user-guide.md).

## Features and boundaries

| Area | Implemented |
|---|---|
| Library | Create, rename, delete, import, merge, remove, and reorder album chapters |
| Player | Native decode, queue, seek, skip, speed, sleep timer, bookmarks, resume, audio/video mode |
| History | Album-owned resume and playback modes plus a bounded chronological timeline |
| Offline | Authorized local copies and permission-checked HTTPS audio downloads |
| Discovery | Video search, linked collections, creators, favorites, seasons, and series |
| Account | QR login, secure session storage, explicit status checking, renewal, and local logout |
| Backup | Versioned JSON export and replace-on-next-launch restore |
| UI | Responsive navigation, bounded artwork, keyboard support, and large-text coverage |
| Language | English default with persisted English or Simplified Chinese selection |

Not implemented:

- arbitrary download-URL import or short-link redirects;
- automatic upstream album refresh or remote queue synchronization;
- audio extraction or offline copies from imported local video;
- bypasses for payment, DRM, geographic, account, or provider restrictions;
- Android Auto, CarPlay, or vehicle-platform certification;
- a browser player.

## Documentation

- [User guide](docs/user-guide.md)
- [Platform support](docs/platform-support.md)
- [Signing and releases](docs/releases.md)
- [Temporary local CI and pre-push setup](docs/local-validation.md)
- [Branding and icon regeneration](assets/branding/README.md)

Contributor and automated-agent guidance is intentionally canonical under
`.github` rather than duplicated in general documentation:

- [Repository implementation instructions](.github/copilot-instructions.md)
- [Flutter development cycle](.github/skills/flutter-dev-cycle/SKILL.md)
- [Performance requirements](.github/skills/flutter-performance-first/SKILL.md)
- [Adaptive player design](.github/skills/adaptive-player-design/SKILL.md)
- [Bilibili integration](.github/skills/bilibili/SKILL.md)
- [Android playback debugging](.github/skills/android-playback-debugging/SKILL.md)
- [Screenshot and visual evidence](.github/skills/flutter-screenshot/SKILL.md)

Historical delivery evidence remains in
[`plan/initial-prototype.md`](plan/initial-prototype.md) and
[`plan/visual-upgrade.md`](plan/visual-upgrade.md); it is not current setup
documentation.

## Privacy and responsible use

Credentials and refresh tokens are stored in platform secure storage, never in
SQLite, backups, or application logs. Imported metadata and listening history
remain local unless the user deliberately exports a backup. BPlayer uses an
unofficial Bilibili consumer-web adapter; provider behavior and availability can
change.

Use BPlayer only with media you are authorized to access. Respect service terms,
copyright, payment, regional restrictions, and rights holders. Do not download
or redistribute content without permission.

## License

MIT License — see [LICENSE](LICENSE).
