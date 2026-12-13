"""Generate platform launch icons from the Undertow symbol."""

import json

from PIL import Image, ImageDraw

from .prepare_brand import PALETTES, ROOT, render


LIGHT = PALETTES["light"]
BACKGROUND = LIGHT["primary"]
ANDROID_DENSITIES = {"mdpi": 1, "hdpi": 1.5, "xhdpi": 2, "xxhdpi": 3, "xxxhdpi": 4}


def foreground(size):
    return render(size, LIGHT["onPrimary"], LIGHT["tertiaryContainer"])


def tile(size, *, rounded=False, scale=.79):
    mark_size = round(size * scale)
    mark = foreground(mark_size)
    offset = (size - mark_size) // 2
    if not rounded:
        image = Image.new("RGB", (size, size), BACKGROUND)
        image.paste(mark, (offset, offset), mark)
        return image
    image = Image.new("RGBA", (size, size))
    inset = round(size * .047)
    ImageDraw.Draw(image).rounded_rectangle(
        (inset, inset, size - inset - 1, size - inset - 1),
        radius=round(size * .20), fill=BACKGROUND,
    )
    image.alpha_composite(mark, (offset, offset))
    return image


def save_icon(image, path, size):
    image.resize((size, size), Image.Resampling.LANCZOS).save(path, optimize=True)


def write_apple_icons(opaque, rounded):
    for platform, master in (("ios", opaque), ("macos", rounded)):
        catalog = ROOT / platform / "Runner/Assets.xcassets/AppIcon.appiconset"
        for entry in json.loads((catalog / "Contents.json").read_text())["images"]:
            filename = entry["filename"]
            if "/" in filename or "\\" in filename or not filename.endswith(".png"):
                raise ValueError(f"Invalid icon filename: {filename}")
            size = round(float(entry["size"].split("x")[0]) *
                         float(entry["scale"].removesuffix("x")))
            save_icon(master, catalog / filename, size)


def main():
    opaque = tile(1024)
    rounded = tile(1024, rounded=True)
    write_apple_icons(opaque, rounded)
    resources = ROOT / "android/app/src/main/res"
    adaptive = foreground(1024)
    for density, multiplier in ANDROID_DENSITIES.items():
        save_icon(rounded, resources / f"mipmap-{density}/ic_launcher.png", round(48 * multiplier))
        save_icon(adaptive, resources / f"drawable-{density}/ic_launcher_foreground.png",
                  round(108 * multiplier))

    rounded.save(ROOT / "windows/runner/resources/app_icon.ico",
                 sizes=[(size, size) for size in (16, 24, 32, 48, 64, 128, 256)])
    save_icon(rounded, ROOT / "web/favicon.png", 32)
    for size in (192, 512):
        save_icon(rounded, ROOT / f"web/icons/Icon-{size}.png", size)
        tile(size, scale=.74).save(ROOT / f"web/icons/Icon-maskable-{size}.png", optimize=True)


if __name__ == "__main__":
    main()
