"""Extract the owner's three selected marks without uploading the source sheet.

Requires Pillow. Source coordinates refer to the supplied 1024x1024 sheet.
"""

import argparse
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter


def extract(source, box, interiors):
    image = source.crop(box).convert("RGBA")
    protected = Image.new("L", image.size)
    draw = ImageDraw.Draw(protected)
    for polygon in interiors:
        draw.polygon([(x - box[0], y - box[1]) for x, y in polygon], fill=255)
    pixels = image.load()
    keep = protected.load()
    silhouette = Image.new("L", image.size)
    outline = silhouette.load()
    for y in range(image.height):
        for x in range(image.width):
            outline[x, y] = 255 if keep[x, y] or max(pixels[x, y][:3]) >= 110 else 0
    silhouette = silhouette.filter(ImageFilter.MaxFilter(5))
    outline = silhouette.load()
    for y in range(image.height):
        for x in range(image.width):
            r, g, b, _ = pixels[x, y]
            if keep[x, y]:
                continue
            # Remove the textured navy matte; retain enclosed TV/triangle detail.
            coverage = (
                max(0.0, min(1.0, (max(r, g, b) - 40) / 40))
                if outline[x, y] else 0
            )
            if coverage == 0:
                pixels[x, y] = (0, 0, 0, 0)
            else:
                rgb = [
                    round(max(0, min(255, (v - bg * (1 - coverage)) / coverage)))
                    for v, bg in zip((r, g, b), (5, 6, 16))
                ]
                pixels[x, y] = (*rgb, round(coverage * 255))
    bounds = image.getbbox()
    if bounds is None:
        raise ValueError("The selected logo is empty")
    image = image.crop(bounds)
    result = Image.new("RGBA", (image.width + 16, image.height + 16))
    result.paste(image, (8, 8))
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("--output", type=Path, default=Path("assets/branding"))
    parser.add_argument("--preview", type=Path)
    args = parser.parse_args()
    source = Image.open(args.source).convert("RGB")
    if source.size != (1024, 1024):
        raise ValueError("Expected the original 1024x1024 logo sheet")
    tv = [(548, 235), (563, 224), (647, 225), (660, 239),
          (662, 281), (654, 298), (642, 304), (563, 302), (551, 291)]
    screen = [(159, 632), (378, 632), (381, 742),
              (373, 749), (164, 749), (154, 740), (154, 639)]
    triangle = [(583, 701), (624, 723), (583, 749)]
    triangle_back = [(589, 776), (640, 767), (662, 756), (668, 743)]
    marks = {
        "wordmark-tv": extract(source, (515, 157, 965, 340), [tv]),
        "wordmark-stacked": extract(source, (133, 550, 405, 855), [screen]),
        "wordmark-play": extract(
            source, (529, 607, 961, 804), [triangle, triangle_back]
        ),
        "symbol": extract(source, (133, 550, 405, 769), [screen]),
    }
    args.output.mkdir(parents=True, exist_ok=True)
    for name, mark in marks.items():
        mark.save(args.output / f"{name}.png", optimize=True)
    master = Image.new("RGBA", (1024, 1024))
    ImageDraw.Draw(master).rounded_rectangle(
        (48, 48, 975, 975),
        radius=144,
        fill="#252b37",
    )
    wordmark = marks["wordmark-stacked"]
    scale = min(720 / wordmark.width, 800 / wordmark.height)
    wordmark = wordmark.resize(
        (round(wordmark.width * scale), round(wordmark.height * scale)),
        Image.Resampling.LANCZOS,
    )
    master.alpha_composite(
        wordmark, ((1024 - wordmark.width) // 2, (1024 - wordmark.height) // 2)
    )
    master.save(args.output / "icon-master.png", optimize=True)
    if args.preview:
        preview = Image.new("RGB", (1100, 1120), "#ffffff")
        draw = ImageDraw.Draw(preview)
        draw.rectangle((550, 0, 1100, 1120), fill="#252b37")
        for index, mark in enumerate(marks.values()):
            copy = mark.copy()
            copy.thumbnail((490, 240), Image.Resampling.LANCZOS)
            for column in range(2):
                preview.paste(copy, (column * 550 + 30, index * 280 + 20), copy)
        preview.save(args.preview)


if __name__ == "__main__":
    main()
