# BPlayer UI design audit

## For review: Night listening

Open **15 / Night listening** in [BPlayer-UI.fig](BPlayer-UI.fig) or [view the comparison](Night-listening.png). These three 390 × 844 studies show the same chapter at 12:34. The optional **Sunset Tide** dark theme uses A’s palette and artwork with the existing player controls and layout. Still Current remains the default.

![Three player studies: cover, sleep timer and chapter list](Night-listening.png)

- **A — Sunset Tide:** A full-width dusk treatment of the existing tidal artwork meets a midnight blue (`#041439`) player. Coral (`#FF6249`) connects the elapsed track to the primary transport.
- **B — Sleep Orbit:** A violet ring on ink (`#030A28`) replaces the cover while a sleep timer is active. The horizontal track still represents chapter progress.
- **C — Chapter Deck:** A small cover leaves room for the current and next chapters on a raised blue surface (`#0E2452`). The waveform identifies the current chapter without relying on color.

Review the default player first. The timer and chapter views could also open from A without changing the default. Titles and times are illustrative. [Lucide icon notices](Lucide-LICENSE.txt).

Open [`BPlayer-UI.fig`](BPlayer-UI.fig) in OpenPencil and start on **00 / Start here**. The design documents the selected Still Current interface.

## B-Player logo concepts

Open **13 / B-Player logo concepts** in the `.fig` or see the [shortlist preview](BPlayer-Logo-Concepts.png). **Headroom** keeps the original uppercase B and headphones. **Undertow** combines Headroom's headphones with a lowercase b and a play triangle cut into its bowl. Both editable concepts include light and dark B-Player lockups, iOS-style and Android-style launcher masks, and a 24 px legibility check. The app ships [Undertow](../assets/branding/README.md); Headroom stays in the design doc. The masks are design previews, not native validation.

## Review 潮汐 · Still Current

For the next Discover design review, open **14 / Discover list concepts** for five editable desktop/mobile pairs. These exploratory boards compare full-bleed posters, a cover gallery, a wide-cover list, a lead result, and a cover picker. They leave the baseline Discover boards unchanged and are not included in the audit count below.

Still Current remains the approved baseline. It extends the tidal artwork, mineral surfaces, coral transport accent, and frosted playback controls across the app. **03 / 潮汐 design system** shows the editable color variables and control patterns. Text and icons share a vertically centered control row; rail and bottom-nav items share a centered icon/label stack. Actions use targets of at least 48 logical pixels.

The audit covers 32 baseline pairs plus 18 Cover gallery variants at 1280 × 800 desktop and 390 × 844 compact/mobile. Each review board has desktop on the left and compact on the right. The 10 exploratory screens on page 14 are preserved separately.

**Settings → Media layout** selects **Wide-cover list** (default) or **Cover gallery** for the active account. The shared layouts apply to albums and chapters, Discover search and source preview, creator media, queue, downloads, and history. Creator profiles and timestamp-only bookmarks retain their specialized entries. See **03 / 潮汐 design system** for the component contract.

| OpenPencil page | Views | What to audit |
| --- | --- | --- |
| **04 / Library** | Populated and empty Library, album detail, Liked chapters, new album | Can users reach the collection and start playing without losing sight of Import? |
| **05 / Discover** | Search and import, video and collection results, collection preview, Following, creator videos and playlists | Can users distinguish opening a source, previewing audio or video, and importing chapters? |
| **06 / Player & queue** | Now playing, buffering, playback failure, queue | Do chapter context and the primary transport stay stable across states? |
| **07 / Bookmarks** | Saved bookmarks, empty, removal failure, scrolled removal failure | Can users retry without losing their place? |
| **08 / Car & video** | Car mode, inline video, fullscreen video | Do the controls suit each mode without adding clutter? |
| **09 / Offline** | Saved album overview and per-chapter details | Is it clear what’s saved, paused, or missing? |
| **10 / History** | Album resume and timeline | Are the two views distinct and is their relationship clear? |
| **11 / Settings & data** | Settings, backup and restore, failure logs | Are account, privacy, and recovery actions easy to find? |
| **12 / Sign-in** | Signed out and waiting for QR scan | Does the gate explain what stays on the device? |

Typography, color variables, and glass effects are editable. The original tidal artwork is in replaceable image fills. The UX boards use Undertow wherever the app mark appears; page 13 retains the editable logo concepts. Fonts are Ubuntu Sans, Ubuntu Sans Mono, and Noto Sans CJK SC. The static mockups don’t demonstrate keyboard traversal, screen-reader behavior, large text, motion, or native playback. The QR artwork is illustrative and cannot sign anyone in.

Rendered review follows the project-local [Huashu Design skill](../.github/skills/huashu-design/SKILL.md). Flutter uses bounded static artwork and opaque surfaces instead of live backdrop blur. High-contrast mode uses an artwork-free listening stage.

### Current-app parity review

Start on **05 / Discover**. Centered tabs switch between Search & import and Following. Without a query, Discover opens the last category selected by this account, initially For you. Scroll horizontally beside the video and collection icons for Novels, Music, Film & TV, Crosstalk, Storytelling, Podcasts, History, Knowledge and Sleep. Focusing search replaces these chips with hot searches when available. Selecting a keyword submits it; submitting a blank field returns to the saved category. Creator bylines open profiles, while the card opens the source preview. The expanded Library uses the same right-hand player as Discover. Compact mini players use 56 px artwork with a 6 px leading inset.

For you uses the homepage feed. Other categories use paginated video search with curated Chinese terms; Music, Film & TV and Knowledge additionally request the `tids` filter (3, 181 and 36). These are topic searches, not personalized feeds. The [community search reference](https://github.com/bilibili-plugins/bilibili-api-collect/blob/master/docs/search/search_request.md) was checked on 2026-12-15. The separate latest-by-region endpoint returned HTTP 412 and is not used.

On 2026-12-15, anonymous checks of the unofficial Bilibili web endpoints `/x/web-interface/wbi/index/top/feed/rcmd` (10 items, `fresh_idx` and `fresh_idx_1h` set to 1 and then 2) returned distinct pages. `/x/web-interface/wbi/search/square?limit=10` returned `data.trending.list[].keyword`. These are observed consumer website responses, not guaranteed Open Platform contracts. Feed and keyword failures are independent and retryable.

Then compare the paired layouts on **06 / Player & queue**, **04 / Library**, **09 / Offline**, and **10 / History**. The layouts share artwork and text hierarchy while keeping chapter management, queue selection, download management, and history actions specific to each surface.

The `.fig` is a visual reference, not an exhaustive runtime spec. For example, Discover keeps its search controls above the scrolling results, and Search, Following, creator lists, and chronological History load more on scroll. Flutter also compacts the media stage in short windows and gives the fullscreen volume slider more room.

## Current design system

**01 / Runtime light & dark** contains the Flutter color roles in two variable modes. [`tokens.json`](tokens.json) records the same colors and geometry. High contrast is a separate seed-derived override.

| Foundation | Current app |
| --- | --- |
| Typography | Material 3 text roles with platform fonts; headline weights 700, title medium 600. Preserve distinct hierarchy when type grows or localized labels wrap. |
| Surfaces and actions | 24 px card radius, 13 px filled-control radius, 16 px gap, 24 px page inset, 48 px minimum interactive target. Distinguish the primary action and show selected, focused, disabled, retry, and unavailable states without relying on color alone. |
| Navigation | Below 600 logical px, use bottom navigation with the mini player above it during listening. At 600 px and wider, use a rail; the persistent player pane starts at 1040 px in current code. Keep Queue and Car mode accessible from the shell. |
| Playback | Chapter and album context precede seek/time and transport. Play/pause is the dominant control. Speed, sleep, bookmarks, and queue stay secondary. Keep chapter context through buffering and failure. |

Source of truth: [`still_current_colors.dart`](../lib/app/still_current_colors.dart), [`player_theme.dart`](../lib/app/player_theme.dart), [`player_surfaces.dart`](../lib/shared/widgets/player_surfaces.dart), and [`bplayer_app.dart`](../lib/app/bplayer_app.dart).
