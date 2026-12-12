# BPlayer UI design audit

Open [`BPlayer-UI.fig`](BPlayer-UI.fig) in OpenPencil and start on **00 / Start here**. This is a design-only draft. The shipped app, themes, and navigation are unchanged.

## Review the concepts

The three directions start from the supplied desktop Library reference. Each keeps Import audio or video, Discover, New album, and Liked chapters discoverable. Each page has populated and empty Library artboards at desktop (1280 × 800) and compact (390 × 844) sizes. The empty state is the direct comparison to the reference; the populated state shows where the mini player or persistent listening pane fits when playback is active.

| Page | Direction | What to audit |
| --- | --- | --- |
| **03 / After Hours** | Immersive glass. The current chapter takes over the backdrop, with frosted desktop navigation and a floating player. | Does the artwork invite listening without making Import or the Library hard to find? |
| **04 / Frequency** | Electric catalogue. An indexed collection, cobalt cover panel, and lime transport in a dedicated bottom dock. | Is this the fastest layout for finding and resuming an album? |
| **05 / 潮汐 · Still Current** | Contemporary ink. A glass transport overlays a tidal scene, with the queue and collection separated into their own regions. | Does the player-first layout leave enough room for browsing? |

The OpenPencil layers, typography, color variables, and glass effects are editable. Artwork is original procedural imagery placed in replaceable image fills; the BPlayer symbol is the existing repository asset. Concept fonts are Ubuntu Sans, Ubuntu Sans Mono, and Noto Sans CJK SC. The baseline uses Liberation Sans/Serif/Mono. The mockups are static: keyboard traversal, screen-reader semantics, large text, motion, and native playback are not demonstrated by the `.fig`.

This round uses the project-local [Huashu Design skill](../.github/skills/huashu-design/SKILL.md) for contrasting directions and rendered review. The visual effects are prototype treatments, not a runtime decision: measure the cost of backdrop blur on compact devices and provide an opaque equivalent before shipping it.

## Current design system

**01 / Current design system** contains the live app's color roles in four variable modes (Spotify and Bilibili palettes, light and dark) and reusable component examples. [`tokens.json`](tokens.json) records the same colors and documented geometry. The colors come from Flutter's `playerTheme`, not pixel sampling; the explicit high-contrast option regenerates the seed scheme and is not one of the four sampled modes. **02 / Current library captures** puts the current desktop and compact empty state on the canvas. The [full current-screen archive](old/README.md) includes the rest of the app.

| Foundation | Current app |
| --- | --- |
| Typography | Material 3 text roles with platform fonts; headline weights 700, title medium 600. Preserve distinct hierarchy when type grows or localized labels wrap. |
| Surfaces and actions | 24 px card radius, 18 px filled-control radius, 16 px gap, 24 px page inset, 48 px minimum interactive target. Distinguish the primary action and show selected, focused, disabled, retry, and unavailable states without relying on color alone. |
| Navigation | Below 600 logical px, use bottom navigation with the mini player above it during listening. At 600 px and wider, use a rail; the persistent player pane starts at 1040 px in current code. Keep Queue and Car mode accessible from the shell. |
| Playback | Chapter and album context precede seek/time and transport. Play/pause is the dominant control. Speed, sleep, bookmarks, and queue stay secondary. Keep chapter context through buffering and failure. |

Source of truth: [`player_theme.dart`](../lib/app/player_theme.dart), [`player_surfaces.dart`](../lib/shared/widgets/player_surfaces.dart), and [`bplayer_app.dart`](../lib/app/bplayer_app.dart). A later implementation should validate EN/简体中文, text scaling, high contrast, keyboard focus, and compact/medium/expanded layouts before changing the shipped UI.
