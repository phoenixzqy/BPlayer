---
name: adaptive-player-design
description: Design and review BPlayer's accessible, responsive audiobook UI across compact mobile-shaped windows and expanded desktop layouts. Use for navigation, album, queue, player, controls, theming, and interaction changes.
---

# Adaptive audiobook player design

Use one information architecture across platforms while adapting density,
navigation, input, and pane arrangement. Do not stretch a phone screen across a
desktop window or create unrelated mobile and desktop products.

This skill is informed by the MIT-licensed
[Material 3 skill](https://github.com/hamen/material-3-skill) and grounded in
the official sources listed below. Apply the principles, not copied component
code.

## Canonical surfaces

- **Library:** local albums, recent listening, downloads, and import.
- **Search/import:** source search, URL paste, collection preview, track choice.
- **Album detail:** artwork, metadata, progress, ordered chapters, refresh state.
- **Now playing:** primary transport, seek, chapter navigation, speed, sleep
  timer, bookmark, and queue.
- **Queue:** current context, reorder where local semantics allow it, unavailable
  state, and source attribution.
- **Downloads/settings:** storage use, quality policy, session state, and
  provider diagnostics.

## Adaptive layout

Base decisions on available width, not device labels:

- **Compact (<600 logical px):** one pane, bottom navigation, persistent mini
  player above navigation, full-screen now-playing route.
- **Medium (600-839):** navigation rail, list/detail when it remains readable,
  expanded mini player.
- **Expanded (>=840):** navigation rail or drawer, library/album master-detail,
  persistent now-playing or queue side pane.

The mandatory compact validation size is `390 x 844`. All layouts must also
survive `360 x 800`, `700 x 900`, and `1280 x 800`, window resizing, display
scaling, safe areas, and text scaling.

## Player hierarchy

Keep the primary path visually stable:

1. current title and chapter;
2. progress, elapsed time, and duration;
3. previous/rewind, play-pause, and next/forward;
4. speed, sleep timer, bookmark, and queue;
5. source and technical details.

Play/pause must remain the dominant control. Do not overload icons with
provider-specific actions. Show unavailable, buffering, retrying, offline, and
expired-session states without replacing the user's album context.

## Input and accessibility

- Use at least 48x48 logical-pixel touch targets and adequate spacing.
- Every control needs a semantic label, state, focus indication, keyboard
  activation, and non-color-only feedback.
- Preserve predictable tab order and support Space for play/pause plus
  documented seek/volume shortcuts on desktop.
- Do not make hover necessary. Hover may reveal secondary affordances only.
- Support screen readers, high contrast, reduced motion, large text, long
  localized titles, and right-to-left layout.
- Prefer platform-standard media semantics and publish current media metadata to
  system controls where supported.

## Visual direction

Use Material 3 as the cross-platform foundation with restrained,
content-focused styling:

- artwork supplies accent color but never compromises contrast;
- typography and spacing establish hierarchy before decoration;
- motion communicates state and navigation, not constant activity;
- dense desktop lists may expose more metadata while retaining the same actions;
- compact layouts prioritize one-handed playback and thumb reach;
- avoid fake vinyl, skeuomorphic equipment, excessive gradients, and animation
  that competes with listening.

## Design verification

For each UI change, follow
[`flutter-screenshot`](../flutter-screenshot/SKILL.md) and capture or test:

- compact, medium, and expanded layouts;
- empty, loading, populated, offline, unavailable, and error states;
- long titles and 200% text scaling;
- keyboard-only navigation;
- dark/light and high-contrast behavior;
- active playback while navigating and resizing;
- a large album without eager construction of every row.

## Official references

- [Material 3 adaptive design](https://m3.material.io/foundations/adaptive-design/overview)
- [Flutter adaptive and responsive design](https://docs.flutter.dev/ui/layout/adaptive-responsive)
- [Apple: Playing audio](https://developer.apple.com/design/human-interface-guidelines/playing-audio)
- [Apple: Layout](https://developer.apple.com/design/human-interface-guidelines/layout)
- [Windows responsive design](https://learn.microsoft.com/windows/apps/design/layout/responsive-design)
- [Windows System Media Transport Controls](https://learn.microsoft.com/windows/uwp/audio-video-camera/system-media-transport-controls)
- [WCAG 2.2](https://www.w3.org/TR/WCAG22/)
