# B-Player branding

Undertow is the approved lowercase b with a play cutout and headphones from
**13 / B-Player logo concepts** in [`design/BPlayer-UI.fig`](../../design/BPlayer-UI.fig).
Headroom stays in the design doc as an alternate and is not shipped.

`undertow.svg` is the production vector source. The wordmark is outlined from
Ubuntu Sans so regeneration requires no font installation. The four Flutter PNGs
pair the standalone symbol and horizontal lockup with the light and dark
Still Current palettes. Flutter decodes them at display size, capped at 512 px.

With Cairo, CairoSVG, and Pillow available, run from the repository root:

```sh
python -m tool.prepare_brand
python -m tool.generate_platform_icons
python -m unittest tool.test_brand_assets tool.test_platform_icons
```

Platform generations preserve Android's adaptive and legacy resource names and
Apple catalog metadata. Android's system mask applies to a separate foreground
and background. iOS files are opaque, without baked rounded corners; macOS,
Windows, and the regular web icons use a rounded tile. Maskable web icons keep
the mark inside the central 80%-diameter safe circle. This changes neither the
app name nor bundle identifiers, executable names, or data paths.
