---
name: flutter-screenshot
description: Capture deterministic Flutter visual snapshots and real Windows raster screenshots for BPlayer UI changes at compact mobile-shaped and expanded desktop viewports. Use whenever a change alters rendered UI.
---

# Flutter screenshot evidence

Use this skill when a change affects layout, styling, typography, navigation,
player controls, artwork, animation, responsive behavior, or any visible state.
Skip it for provider, persistence, playback-engine, and refactoring changes that
cannot alter pixels.

This follows the useful separation in Voltix's screenshot skills:

- automated snapshots are regression evidence;
- a screenshot is human-reviewable evidence;
- screenshot artifacts belong to the pull request, not the product branch.

## Relationship to the development cycle

Run [`flutter-dev-cycle`](../flutter-dev-cycle/SKILL.md) first. Screenshot
evidence complements formatting, analysis, tests, and the Windows build; it
never replaces them.

Use two evidence layers for visual changes:

1. **Deterministic widget/golden coverage** for repeatable layout regression
   checks.
2. **A real Windows app screenshot** to inspect the native window, font
   rendering, scaling, clipping, and overall composition.

## Required viewports

Capture the surface affected by the change at:

- compact mobile-shaped: `390 x 844` logical pixels;
- expanded desktop: `1280 x 800` logical pixels when the change has an expanded
  layout.

Also test `360 x 800`, `700 x 900`, 200% text scale, and relevant error/empty
states when the change can affect them. Do not claim that a Windows screenshot
proves Android or iOS system integration.

## Deterministic Flutter snapshots

Create a focused widget fixture with fixed:

- viewport and device-pixel ratio;
- theme and brightness;
- locale, text scale, and direction;
- fonts;
- clock, playback position, network images, and provider data.

Set and restore the test view for every case. Use the modern
`tester.view.physicalSize` and `tester.view.devicePixelRatio` APIs supported by
the pinned Flutter SDK. Avoid whole-application goldens when a smaller component
or screen fixture proves the change.

Golden updates require inspection. Never use a bulk update merely to make tests
pass. Explain the intended pixel change in the pull request.

## Real Windows capture

Build and run the Windows application through the checked-in bridge:

```bash
.github/scripts/flutter-win.sh build
```

Launch the built application on Windows, resize the client content to the
required logical viewport, navigate to deterministic fixture data, and capture
the affected window or focused region. Record:

- commit or build identity;
- viewport and Windows display scaling;
- theme and application state;
- exact navigation or fixture used.

The repository includes a Windows client-area capture utility. From Windows
PowerShell, supply the verified PID of the app you launched and an absolute
scratch path outside the checkout:

```powershell
& .github/scripts/capture-windows.ps1 -ProcessId 12345 `
  -Width 390 -Height 844 -OutputPath C:\scratch\bplayer-compact.png
```

It accounts for the window's DPI, checks the resulting client dimensions and
screen bounds, and writes a JSON sidecar with actual dimensions and capture
method. A foreground window uses a screen copy; otherwise it requests that
window's client rendering with `PrintWindow`, which must be inspected for blank
GPU content. It never screen-copies another foreground app. It does not
manufacture app state or prove that the frame is correct: inspect the PNG.
Never resize a PNG
after capture and label it as an app rendered at a different logical viewport.

For real native fullscreen evidence, add `-PreserveGeometry` instead of resizing
the window. It captures the current client bounds and records their actual
logical dimensions without restoring, moving, or shrinking the fullscreen app.
Do not label that monitor-sized capture as a compact viewport.

Disconnected Remote Desktop can make the OS compositor return black images.
Reject those captures. For additional evidence, the opt-in
`tool/demo_fixture.dart` native app exports its real Flutter framebuffer when
`BPLAYER_CAPTURE_DIR` is set in the Windows launch environment. Resize its
native window with the same capture utility, inspect the resulting
`frame-WIDTHxHEIGHT.png` and metadata, and label it as native Flutter rendering,
not an OS-compositor capture. Window chrome and platform overlays remain
unverified until an interactive desktop capture is possible.

Prefer a focused crop when it contains all relevant context. Capture the whole
window for navigation, responsive-layout, title-bar, or system-integration
changes.

Before publishing, inspect the image for:

- overflow, clipping, unexpected scrollbars, or occlusion;
- alignment, spacing, hierarchy, and contrast;
- long-title truncation and text scaling;
- correct compact versus expanded navigation;
- stable primary playback controls;
- accidental private account data, cookies, filesystem paths, notifications, or
  unrelated desktop content.

## Artifact policy

Screenshots are review evidence, not repository source:

- write them to the Copilot session artifact directory or another scratch
  directory outside the worktree;
- never add screenshot files or temporary golden output to the feature branch;
- commit golden baselines only when they are deliberate test fixtures;
- use descriptive names such as `pr-123-now-playing-compact.png`;
- remove or redact personal and authentication data before upload.

When opening or updating a GitHub pull request, use the available
`github-pr-media` skill to upload the inspected image and embed it in the full PR
description.

The PR description must contain:

```markdown
## Screenshots

![Compact now-playing view](IMAGE_URL)

Windows, 390x844 logical px, 100% scaling, dark theme.
Reproduction: `<fixture or navigation steps>`.
```

For a responsive change, place compact and expanded images together with clear
labels. Confirm the rendered PR loads each image and confirm `git status
--short` contains no screenshot artifact.

## Definition of done

1. The Windows-first verification cycle passes.
2. Deliberate golden changes were inspected, not blindly accepted.
3. A real Windows screenshot shows each materially changed visual surface at the
   required viewport.
4. The screenshot was checked for layout defects and sensitive data.
5. The PR description renders the evidence with reproduction details.
6. No review-only screenshot is tracked by Git.

## References

- [Flutter `matchesGoldenFile`](https://api.flutter.dev/flutter/flutter_test/matchesGoldenFile.html)
- [Flutter widget testing](https://docs.flutter.dev/cookbook/testing/widget/introduction)
- [Flutter adaptive design](https://docs.flutter.dev/ui/adaptive-responsive)
- [GitHub: Uploading assets](https://docs.github.com/repositories/working-with-files/using-files/working-with-non-code-files)
