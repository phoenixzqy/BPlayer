# Web icon resources

This directory contains a static icon preview, favicon and PWA icon/manifest
resources generated from BPlayer's selected TV symbol. It is **not a Flutter
web player**: native playback, storage and session adapters have not been ported
or validated for browsers. Android, iOS, Windows and macOS remain the product
targets. The preview loads no scripts, third-party fonts or network services.

Regenerate with `python -m tool.generate_platform_icons` after `flutter pub get`,
with Dart on PATH and Pillow installed. The wrapper corrects maskable PNG
opacity/safe-zone padding and emits a multi-resolution Windows ICO as well.
