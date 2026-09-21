# BPlayer branding

Derived locally from the owner's supplied AI-generated 1024x1024 logo sheet.
No third-party background-removal service or artwork was used.

- `wordmark-tv.png`: selected top-right horizontal TV wordmark.
- `wordmark-stacked.png`: selected bottom-left stacked TV wordmark.
- `wordmark-play.png`: selected bottom-right triangular wordmark.
- `symbol.png`: standalone TV symbol from the stacked variant.
- `icon-master.png`: padded 1024px square master derived from that symbol.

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
