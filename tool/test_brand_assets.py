"""Check that Flutter bundles only the selected transparent artwork."""

import unittest

from PIL import Image, ImageChops

from .prepare_brand import BRANDING, PALETTES, render


class BrandAssetsTest(unittest.TestCase):
    def test_only_undertow_rasters_and_vector_remain(self):
        names = {path.name for path in BRANDING.iterdir() if path.suffix in {".png", ".svg"}}
        self.assertEqual(names, {"undertow.svg", *(
            f"undertow-{variant}-{tone}.png"
            for variant in ("symbol", "lockup") for tone in PALETTES
        )})

    def test_transparent_assets_match_vector_and_theme(self):
        total_bytes = 0
        for tone, colors in PALETTES.items():
            for variant, width in (("symbol", 512), ("lockup", 616)):
                with self.subTest(tone=tone, variant=variant):
                    path = BRANDING / f"undertow-{variant}-{tone}.png"
                    total_bytes += path.stat().st_size
                    wordmark = colors["onSurface"] if variant == "lockup" else None
                    expected = render(width, colors["primary"], colors["tertiary"],
                                      wordmark=wordmark)
                    with Image.open(path) as image:
                        self.assertEqual(image.mode, "RGBA")
                        self.assertEqual(image.size, expected.size)
                        self.assertIsNone(ImageChops.difference(image, expected).getbbox(alpha_only=False))
                        self.assertEqual(image.getchannel("A").getextrema(), (0, 255))
                        if variant == "symbol":
                            self.assertEqual(image.getpixel((256, 328))[3], 0)
        self.assertLess(total_bytes, 128 * 1024)


if __name__ == "__main__":
    unittest.main()
