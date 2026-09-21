"""Validate the checked-in raster branding without access to the source sheet."""

import unittest
from pathlib import Path

from PIL import Image


class BrandAssetsTest(unittest.TestCase):
    def test_transparent_bounded_assets(self):
        root = Path(__file__).resolve().parent.parent / "assets" / "branding"
        names = ["wordmark-tv", "wordmark-stacked", "wordmark-play",
                 "symbol", "icon-master"]
        total = 0
        for name in names:
            with self.subTest(asset=name):
                path = root / f"{name}.png"
                total += path.stat().st_size
                with Image.open(path) as image:
                    self.assertEqual(image.mode, "RGBA")
                    self.assertLessEqual(max(image.size), 1024)
                    alpha = image.getchannel("A")
                    self.assertEqual(alpha.getextrema(), (0, 255))
                    bounds = alpha.getbbox()
                    self.assertIsNotNone(bounds)
                    self.assertGreaterEqual(bounds[0], 7)
                    self.assertGreaterEqual(bounds[1], 7)
                    self.assertLessEqual(bounds[2], image.width - 7)
                    self.assertLessEqual(bounds[3], image.height - 7)
                    if name == "icon-master":
                        self.assertEqual(image.size, (1024, 1024))
                        self.assertGreaterEqual(bounds[0], 100)
                        self.assertGreaterEqual(bounds[1], 100)
                        self.assertEqual(image.getpixel((512, 512))[3], 255)
                    if name in ("wordmark-tv", "wordmark-play"):
                        self.assertGreater(image.width / image.height, 2)
        self.assertLess(total, 1024 * 1024)


if __name__ == "__main__":
    unittest.main()
