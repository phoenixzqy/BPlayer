# Current BPlayer UX archive

31 views and representative states, each captured at **1280 × 800 desktop** and **390 × 844 compact/mobile** logical pixels, at 1×. Source: `20f6bb5` with Flutter 3.47.5 on Windows, English and the default light palette. These are Flutter widget renders, not screenshots of physical phones, Windows window chrome, or native system overlays. Layouts are rendered at their recorded viewport, not resized from another layout.

The captures use the real widgets and deterministic fixtures: synthetic albums, creators, diagnostic entries, download state, and an inert login QR target. No real account, credentials, API calls, downloads, or media files are required. The video frames show the app's controls with a fake video surface, not decoded video. The settings page uses fixture data and the sign-in captures use the signed-out content of the account gate. This is a baseline of the app's pages and selected states, not all transient dialogs, OS pickers, or platform states.

| Page or state | Desktop | Compact/mobile |
| --- | --- | --- |
| Sign-in gate | [View](desktop/sign-in.png) | [View](mobile/sign-in.png) |
| Sign-in waiting for QR scan | [View](desktop/sign-in-qr.png) | [View](mobile/sign-in-qr.png) |
| Library · empty | [View](desktop/empty-library.png) | [View](mobile/empty-library.png) |
| Library · populated | [View](desktop/library.png) | [View](mobile/library.png) |
| Album detail | [View](desktop/album.png) | [View](mobile/album.png) |
| Liked chapters | [View](desktop/like-album.png) | [View](mobile/like-album.png) |
| New album | [View](desktop/new-album.png) | [View](mobile/new-album.png) |
| Discover · search and import | [View](desktop/discover-start.png) | [View](mobile/discover-start.png) |
| Discover · results | [View](desktop/discover-results.png) | [View](mobile/discover-results.png) |
| Discover · collection preview | [View](desktop/collection-preview.png) | [View](mobile/collection-preview.png) |
| Discover · Following | [View](desktop/following.png) | [View](mobile/following.png) |
| Creator · videos | [View](desktop/creator-videos.png) | [View](mobile/creator-videos.png) |
| Creator · playlists | [View](desktop/creator-playlists.png) | [View](mobile/creator-playlists.png) |
| Now playing | [View](desktop/player.png) | [View](mobile/player.png) |
| Now playing · buffering | [View](desktop/buffering.png) | [View](mobile/buffering.png) |
| Now playing · failure | [View](desktop/playback-error.png) | [View](mobile/playback-error.png) |
| Queue | [View](desktop/queue.png) | [View](mobile/queue.png) |
| Bookmarks | [View](desktop/bookmarks.png) | [View](mobile/bookmarks.png) |
| Bookmarks · empty | [View](desktop/bookmarks-empty.png) | [View](mobile/bookmarks-empty.png) |
| Bookmarks · failure | [View](desktop/bookmarks-error.png) | [View](mobile/bookmarks-error.png) |
| Bookmarks · failure on a scrolled list | [View](desktop/bookmarks-scrolled-error.png) | [View](mobile/bookmarks-scrolled-error.png) |
| Car mode | [View](desktop/car-mode.png) | [View](mobile/car-mode.png) |
| Video · inline | [View](desktop/video-inline.png) | [View](mobile/video-inline.png) |
| Video · fullscreen controls | [View](desktop/video-fullscreen.png) | [View](mobile/video-fullscreen.png) |
| Offline | [View](desktop/offline.png) | [View](mobile/offline.png) |
| Offline · chapter details | [View](desktop/offline-details.png) | [View](mobile/offline-details.png) |
| History · albums | [View](desktop/history-albums.png) | [View](mobile/history-albums.png) |
| History · timeline | [View](desktop/history-timeline.png) | [View](mobile/history-timeline.png) |
| Settings | [View](desktop/settings.png) | [View](mobile/settings.png) |
| Backup and restore | [View](desktop/backup-restore.png) | [View](mobile/backup-restore.png) |
| Failure logs | [View](desktop/failure-logs.png) | [View](mobile/failure-logs.png) |

## Capture method

Render the English/light rows of [`app_golden_test.dart`](../../test/visual/app_golden_test.dart) from a disposable checkout of the source commit with `flutter test --flavor demo --update-goldens --name en-light test/visual/app_golden_test.dart` on Windows. Do not update the checked-in goldens for an archive-only refresh. The additional captures use the same test font loader, `RepaintBoundary`, and Windows platform variant. They drive the real shell with the repository's [app fixture](../../test/support/app_fixture.dart), [following fixture](../../tool/following_fixture.dart), [history fixture](../../test/support/history_fixture.dart), [backup fixture](../../test/support/backup_fixture.dart), and [video fakes](../../test/support/video_fakes.dart).
