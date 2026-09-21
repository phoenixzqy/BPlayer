"""Generate BPlayer catalogs, multi-resolution ICO and safe-zone web icons.

Requires Pillow and `dart` on PATH. Run `flutter pub get` first.
"""

from pathlib import Path
import json
import subprocess

from PIL import Image


def main():
    root = Path(__file__).resolve().parent.parent
    master = Image.open(root / "assets/branding/icon-master.png").convert("RGBA")
    wordmark = Image.open(
        root / "assets/branding/wordmark-stacked.png"
    ).convert("RGBA")
    # Keep Xcode metadata intact; 0.14.4 rewrites unrelated ASSETCATALOG keys.
    ios = Image.new("RGB", master.size, "#252b37")
    ios.paste(master, (0, 0), master)
    catalog = root / "ios/Runner/Assets.xcassets/AppIcon.appiconset"
    for entry in json.loads((catalog / "Contents.json").read_text())["images"]:
        filename = entry["filename"]
        if Path(filename).name != filename or not filename.endswith(".png"):
            raise ValueError(f"Invalid icon filename: {filename}")
        size = round(float(entry["size"].split("x")[0]) *
                     float(entry["scale"].removesuffix("x")))
        ios.resize((size, size), Image.Resampling.LANCZOS).save(
            catalog / filename, optimize=True
        )
    subprocess.run(["dart", "run", "flutter_launcher_icons"], cwd=root, check=True)
    master.save(
        root / "windows/runner/resources/app_icon.ico",
        sizes=[(n, n) for n in (16, 24, 32, 48, 64, 128, 256)],
    )
    master.resize((32, 32), Image.Resampling.LANCZOS).save(root / "web/favicon.png")
    # The launcher generator leaves maskable PNGs transparent and unpadded.
    for size in (192, 512):
        scale = min(size * .56 / wordmark.width, size * .56 / wordmark.height)
        mark = wordmark.resize(
            (round(wordmark.width * scale), round(wordmark.height * scale)),
            Image.Resampling.LANCZOS,
        )
        canvas = Image.new("RGB", (size, size), "#252b37")
        offset = (size - mark.width) // 2
        canvas.paste(mark, (offset, (size - mark.height) // 2), mark)
        canvas.save(root / f"web/icons/Icon-maskable-{size}.png", optimize=True)


if __name__ == "__main__":
    main()
