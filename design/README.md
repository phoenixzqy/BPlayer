# BPlayer UI design audit

Open [`BPlayer-UI.fig`](BPlayer-UI.fig) in OpenPencil and start on **00 / Start here**. The design documents the Still Current interface and compares it with the original capture archive.

## B-Player logo concepts

Open **13 / B-Player logo concepts** in the `.fig` or see the [shortlist preview](BPlayer-Logo-Concepts.png). **Headroom** keeps the original uppercase B and headphones. **Undertow** combines Headroom's headphones with a lowercase b and a play triangle cut into its bowl. Both editable concepts include light and dark B-Player lockups, iOS-style and Android-style launcher masks, and a 24 px legibility check. The app ships [Undertow](../assets/branding/README.md); Headroom stays in the design doc. The masks are design previews, not native validation.

## Review 潮汐 · Still Current

Still Current is the only redesign direction in the file. It extends the tidal artwork, mineral surfaces, coral transport accent, and frosted playback controls across the app. **03 / 潮汐 design system** shows the editable color variables and control patterns. Text and icons share a vertically centered control row; rail and bottom-nav items share a centered icon/label stack. Actions use targets of at least 48 logical pixels.

The audit covers all 31 views and representative states in the [current UX archive](old/README.md), for **62 editable artboards** at 1280 × 800 desktop and 390 × 844 compact/mobile. Each review board has desktop on the left and compact on the right, with a matching name in the archive index.

| OpenPencil page | Views | What to audit |
| --- | --- | --- |
| **04 / Library** | Populated and empty Library, album detail, Liked chapters, new album | Can users reach the collection and start playing without losing sight of Import? |
| **05 / Discover** | Search and import, results, collection preview, Following, creator videos and playlists | Is preview clearly separated from importing into the local library? |
| **06 / Player & queue** | Now playing, buffering, playback failure, queue | Do chapter context and the primary transport stay stable across states? |
| **07 / Bookmarks** | Saved bookmarks, empty, removal failure, scrolled removal failure | Can users retry without losing their place? |
| **08 / Car & video** | Car mode, inline video, fullscreen video | Do the controls suit each mode without adding clutter? |
| **09 / Offline** | Saved album overview and per-chapter details | Is it clear what’s saved, paused, or missing? |
| **10 / History** | Album resume and timeline | Are the two views distinct and is their relationship clear? |
| **11 / Settings & data** | Settings, backup and restore, failure logs | Are account, privacy, and recovery actions easy to find? |
| **12 / Sign-in** | Signed out and waiting for QR scan | Does the gate explain what stays on the device? |

Typography, color variables, and glass effects are editable. The original tidal artwork is in replaceable image fills. The UX boards use Undertow wherever the app mark appears; page 13 retains the editable logo concepts. Fonts are Ubuntu Sans, Ubuntu Sans Mono, and Noto Sans CJK SC; the baseline uses Liberation Sans/Serif/Mono. The static mockups don’t demonstrate keyboard traversal, screen-reader behavior, large text, motion, or native playback. The QR artwork is illustrative and cannot sign anyone in.

Rendered review follows the project-local [Huashu Design skill](../.github/skills/huashu-design/SKILL.md). Flutter uses bounded static artwork and opaque surfaces instead of live backdrop blur. High-contrast mode uses an artwork-free listening stage.

### Runtime refinements after the design audit

The `.fig` captures the visual direction and screen inventory, not every interaction in the current build. Flutter now keeps the desktop panes together on ultrawide displays, compacts the media stage in short windows, and gives the fullscreen volume slider more room. Discover keeps its search controls above the scrolling results. Search, Following, creator lists, and chronological History load more on scroll. The creator header groups Follow/Unfollow beside the star; the preview omits the creator button and playback notice. Offline measures storage on entry and exposes only the two storage actions.

## Current design system

**01 / Runtime light & dark** contains the Flutter color roles in two variable modes. [`tokens.json`](tokens.json) records the same colors and geometry. High contrast is a separate seed-derived override. **02 / Current library captures** shows the earlier Library layout with only its logos updated for comparison. The [capture archive](old/README.md) preserves the untouched historical screenshots.

| Foundation | Current app |
| --- | --- |
| Typography | Material 3 text roles with platform fonts; headline weights 700, title medium 600. Preserve distinct hierarchy when type grows or localized labels wrap. |
| Surfaces and actions | 24 px card radius, 13 px filled-control radius, 16 px gap, 24 px page inset, 48 px minimum interactive target. Distinguish the primary action and show selected, focused, disabled, retry, and unavailable states without relying on color alone. |
| Navigation | Below 600 logical px, use bottom navigation with the mini player above it during listening. At 600 px and wider, use a rail; the persistent player pane starts at 1040 px in current code. Keep Queue and Car mode accessible from the shell. |
| Playback | Chapter and album context precede seek/time and transport. Play/pause is the dominant control. Speed, sleep, bookmarks, and queue stay secondary. Keep chapter context through buffering and failure. |

Source of truth: [`still_current_colors.dart`](../lib/app/still_current_colors.dart), [`player_theme.dart`](../lib/app/player_theme.dart), [`player_surfaces.dart`](../lib/shared/widgets/player_surfaces.dart), and [`bplayer_app.dart`](../lib/app/bplayer_app.dart).
