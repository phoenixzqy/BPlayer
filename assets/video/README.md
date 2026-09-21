# Original split-stream fixture

Generated entirely by `python3 tool/generate_video_fixture.py`: 24 seconds of
96×54 moving colour bars (6 fps) and an independent 330 Hz mono tone. The script
uses FFmpeg (`FFMPEG` may name a scoped executable) to encode the original
YUV4MPEG2/PCM sources into separate AVC/AAC fragmented MP4 streams. Native
verification and the visual entry use `original-colour.mp4` and
`original-tone.m4a`; the raw originals remain reproducible inputs, not evidence
of production codec support. No third-party footage or recording is used.
These files are included
only in the `demo` Flutter flavor, never production.

The native video test serves both elementary streams with HTTP range support
and required fixture headers. It checks that one player attaches the audio
track, renders actual AVC video, selects AAC audio, preserves its timeline when
changing media modes or seeking, and retains video mode on chapter changes.
Invalid media must still fail. A separate native check proves automatic
hardware-decoder negotiation can recover to a real frame without treating
an unavailable optional hardware device as a fatal media error.
The split-stream test also reads native cache properties at load time and
before/after split playback: disk caching must be disabled, with 16 MiB forward
and 4 MiB backward packet budgets per demuxer and a 30-second prefetch target.
These are packet-cache limits, not a bound on the entire player process.

Native verification (performed by the Windows owner, not inferred from unit
tests):

```text
flutter test --flavor demo integration_test/native_video_test.dart -d windows
flutter run --flavor demo --target tool/video_fixture.dart -d windows
```

The visual fixture starts paused at five seconds in video mode. It uses a
separate in-memory library and writes only its generated working copies under
`build/video-fixture`. Optional launch environment:

- `BPLAYER_FIXTURE_LOCALE=en` or `zh`
- `BPLAYER_FIXTURE_TEXT_SCALE=2`
- `BPLAYER_FIXTURE_FULLSCREEN=true` (real desktop native fullscreen)
- `BPLAYER_FIXTURE_PLAY=true`
- `BPLAYER_CAPTURE_DIR` uses the existing native framebuffer capture helper.

Capture inline windows at 390×844 and 1280×800; inspect the picture, not only
window chrome. Fullscreen uses the native monitor dimensions on desktop.
Escape/back/exit restores the prior native window and mobile orientation policy
without stopping playback. Mobile orientation lock remains an OS request:
Android 16 large displays and iPad multitasking can ignore it.

API references checked 2026-09-21:
[media_kit and external audio tracks](https://pub.dev/packages/media_kit),
[MIT media_kit_video](https://pub.dev/packages/media_kit_video),
[Flutter orientation restrictions](https://api.flutter.dev/flutter/services/SystemChrome/setPreferredOrientations.html).
