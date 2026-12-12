# BPlayer UI design audit

Open [`BPlayer-UI.fig`](BPlayer-UI.fig) in OpenPencil and start on **00 / Start here**. This is a design-only draft. The shipped app, themes, and navigation are unchanged.

## Review the concepts

The three directions start from the supplied desktop Library reference. Each keeps Import audio or video, Discover, New album, and Liked chapters discoverable. Each page has populated and empty Library artboards at desktop (1280 × 800) and compact (390 × 844) sizes. The empty state is the direct comparison to the reference; the populated state shows where the mini player or persistent listening pane fits when playback is active.

| Page | Direction | What to audit |
| --- | --- | --- |
| **03 / Margin Notes** | Modern editorial. Warm paper, oxblood controls, and serif headings. | Do the headline and artwork make the app feel welcoming without competing with import or playback? |
| **04 / 山水之间 · Ink & Stillness** | 中国水墨风. Muted ink-wash mountains, negative space, and a vermilion accent. | Does the artwork feel distinctive while keeping actions and chapters easy to scan? The bilingual heading demonstrates hierarchy, not a localization decision. |
| **05 / Night Signal** | Dark neo-brutalism. Cobalt panels, square corners, and high-contrast lime actions. | Does the strong focus on transport still feel comfortable for long listening sessions? |

The screens are editable, including typography, artwork, and semantic colors. Display fonts are Liberation Sans/Serif/Mono and Noto Sans CJK SC. Install them locally for faithful editing if OpenPencil reports a fallback. The mockups are static: keyboard traversal, screen-reader semantics, large text, motion, and native playback are not demonstrated by the `.fig`.

## Current design system

**01 / Current design system** contains the live app's color roles in four variable modes (Spotify and Bilibili palettes, light and dark) and reusable component examples. [`tokens.json`](tokens.json) records the same colors and documented geometry. The colors come from Flutter's `playerTheme`, not pixel sampling; the explicit high-contrast option regenerates the seed scheme and is not one of the four sampled modes. **02 / Current library captures** puts the current desktop and compact empty state on the canvas. The [full current-screen archive](old/README.md) includes the rest of the app.

| Foundation | Current app |
| --- | --- |
| Typography | Material 3 text roles with platform fonts; headline weights 700, title medium 600. Preserve distinct hierarchy when type grows or localized labels wrap. |
| Surfaces and actions | 24 px card radius, 18 px filled-control radius, 16 px gap, 24 px page inset, 48 px minimum interactive target. Distinguish the primary action and show selected, focused, disabled, retry, and unavailable states without relying on color alone. |
| Navigation | Below 600 logical px, use bottom navigation with the mini player above it during listening. At 600 px and wider, use a rail; the persistent player pane starts at 1040 px in current code. Keep Queue and Car mode accessible from the shell. |
| Playback | Chapter and album context precede seek/time and transport. Play/pause is the dominant control. Speed, sleep, bookmarks, and queue stay secondary. Keep chapter context through buffering and failure. |

Source of truth: [`player_theme.dart`](../lib/app/player_theme.dart), [`player_surfaces.dart`](../lib/shared/widgets/player_surfaces.dart), and [`bplayer_app.dart`](../lib/app/bplayer_app.dart). A later implementation should validate EN/简体中文, text scaling, high contrast, keyboard focus, and compact/medium/expanded layouts before changing the shipped UI.
