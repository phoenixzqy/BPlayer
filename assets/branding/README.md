# BPlayer branding

Derived locally from the owner's supplied AI-generated 1024x1024 logo sheet.
No third-party background-removal service or artwork was used.

- `wordmark-tv.png`: selected top-right horizontal TV wordmark.
- `wordmark-stacked.png`: selected bottom-left stacked TV wordmark.
- `wordmark-play.png`: selected bottom-right triangular wordmark.
- `symbol.png`: standalone TV symbol from the stacked variant.
- `icon-master.png`: stacked wordmark on a rounded slate 1024px icon surface.

The discarded top-left option and original reference sheet are not bundled.
Transparency removes the exterior navy matte while retaining intended dark
screen/triangle interiors. Light lettering requires a dark presentation surface;
use an intentional rounded dark container on light themes, not a hidden matte.
The master is raster-derived: interpolation does not create vector detail.

Reproduce with Pillow and the original owner-supplied sheet:

```sh
python tool/prepare_brand.py /path/to/logo-options.png \
  --preview /absolute/scratch/brand-preview.png
```

Previews are review artifacts and must not be committed or packaged.

## Platform resources

`pubspec.yaml` declares only the four in-app PNGs; source masters and this
document are not runtime assets. The selected marks appear in expanded chrome,
Settings and the empty player; compact chrome uses the standalone symbol.
Image decoding is capped at 512px.

After `flutter pub get`, with Dart on PATH and Pillow available:

```sh
python -m tool.generate_platform_icons
python -m unittest tool.test_brand_assets tool.test_platform_icons
```

The launcher generator handles Android legacy/adaptive, macOS and web catalogs.
The wrapper produces a seven-resolution Windows ICO, 32px favicon, opaque
maskable web PNGs with their artwork inside the central 80%-diameter safe circle,
and opaque iOS images from the existing Xcode catalog. iOS rasterization is local:
launcher-icons 0.14.4 incorrectly blends background channels at alpha edges and
rewrites unrelated `ASSETCATALOG_COMPILER` settings. Regression checks cover
exact iOS compositing and preservation of those settings.

Android uses the transparent stacked wordmark as its foreground; its 20% inset
stays in the 66dp safe zone while the OS controls the mask. iOS uses an opaque
slate background; desktop icons retain transparent rounded corners. Bundle
identifiers, executable names and data paths are unchanged. Platform resources
are not proof of native mobile build/store approval.
