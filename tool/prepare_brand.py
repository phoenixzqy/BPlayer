"""Render the in-app Undertow assets from the approved vector artwork."""

import io
import json
import xml.etree.ElementTree as ET
from pathlib import Path

import cairosvg
from PIL import Image


ROOT = Path(__file__).resolve().parent.parent
BRANDING = ROOT / "assets/branding"
PALETTES = json.loads((ROOT / "design/tokens.json").read_text())["colors"]


def render(size, symbol, earcups, *, wordmark=None):
    svg = ET.parse(BRANDING / "undertow.svg").getroot()
    layers = {node.attrib["id"]: node for node in svg}
    layers["symbol"].set("fill", symbol)
    layers["earcups"].set("fill", earcups)
    if wordmark is None:
        svg.set("viewBox", "0 0 100 100")
        svg.remove(layers["wordmark"])
    else:
        layers["wordmark"].set("fill", wordmark)
    height = size if wordmark is None else round(size / 3.08)
    png = cairosvg.svg2png(bytestring=ET.tostring(svg),
                           output_width=size, output_height=height)
    with Image.open(io.BytesIO(png)) as image:
        return image.convert("RGBA")


def main():
    for theme, colors in PALETTES.items():
        render(512, colors["primary"], colors["tertiary"]).save(
            BRANDING / f"undertow-symbol-{theme}.png", optimize=True
        )
        render(616, colors["primary"], colors["tertiary"],
               wordmark=colors["onSurface"]).save(
            BRANDING / f"undertow-lockup-{theme}.png", optimize=True
        )


if __name__ == "__main__":
    main()
