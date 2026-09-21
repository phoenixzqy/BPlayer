"""Check BPlayer's platform resources without requiring mobile SDKs."""

import json
import unittest
import xml.etree.ElementTree as ET
from pathlib import Path

from PIL import Image, ImageChops


ROOT = Path(__file__).resolve().parent.parent
ANDROID = "{http://schemas.android.com/apk/res/android}"


class PlatformIconsTest(unittest.TestCase):
    def test_apple_catalogs(self):
        project = (ROOT / "ios/Runner.xcodeproj/project.pbxproj").read_text()
        self.assertNotIn(
            "ASSETCATALOG_COMPILER_GENERATE_SWIFT_ASSET_SYMBOL_EXTENSIONS = AppIcon",
            project,
        )
        for platform in ("ios", "macos"):
            directory = ROOT / platform / "Runner/Assets.xcassets/AppIcon.appiconset"
            entries = json.loads((directory / "Contents.json").read_text())["images"]
            self.assertGreater(len(entries), 5)
            for entry in entries:
                with self.subTest(platform=platform, entry=entry):
                    size = round(float(entry["size"].split("x")[0]) *
                                 float(entry["scale"].removesuffix("x")))
                    with Image.open(directory / entry["filename"]) as image:
                        self.assertEqual(image.size, (size, size))
                        if platform == "ios":
                            self.assertEqual(image.mode, "RGB")
            # A catalog full of correctly sized Flutter placeholders must fail.
            name = ("Icon-App-1024x1024@1x.png" if platform == "ios"
                    else "app_icon_1024.png")
            with Image.open(directory / name) as image:
                with Image.open(ROOT / "assets/branding/icon-master.png") as master:
                    self.assertEqual(
                        image.convert("RGB").getpixel((512, 512)),
                        master.convert("RGB").getpixel((512, 512)),
                    )
                    if platform == "ios":
                        expected = Image.new("RGB", master.size, "#252b37")
                        expected.paste(master, (0, 0), master)
                        self.assertIsNone(
                            ImageChops.difference(image, expected).getbbox(),
                            "iOS compositing must preserve every alpha edge",
                        )

    def test_android_legacy_and_adaptive(self):
        directory = ROOT / "android/app/src/main"
        manifest = ET.parse(directory / "AndroidManifest.xml")
        self.assertEqual(manifest.find("application").get(ANDROID + "icon"),
                         "@mipmap/ic_launcher")
        resources = directory / "res"
        densities = {"mdpi": 1, "hdpi": 1.5, "xhdpi": 2, "xxhdpi": 3, "xxxhdpi": 4}
        adaptive = ET.parse(resources / "mipmap-anydpi-v26/ic_launcher.xml")
        inset = adaptive.find("foreground/inset")
        self.assertIsNotNone(inset)
        self.assertEqual(inset.get(ANDROID + "drawable"),
                         "@drawable/ic_launcher_foreground")
        padding = float(inset.get(ANDROID + "inset").removesuffix("%")) / 100
        for density, scale in densities.items():
            with self.subTest(density=density):
                with Image.open(resources / f"mipmap-{density}/ic_launcher.png") as image:
                    self.assertEqual(image.size, (round(48 * scale),) * 2)
                with Image.open(resources / f"drawable-{density}/ic_launcher_foreground.png") as image:
                    self.assertEqual(image.size, (round(108 * scale),) * 2)
                    bounds = image.getchannel("A").getbbox()
                    effective = [padding * 108 + v / scale * (1 - 2 * padding)
                                 for v in bounds]
                    self.assertGreaterEqual(min(effective[:2]), 21)
                    self.assertLessEqual(max(effective[2:]), 87)
                    self.assertGreaterEqual(effective[2] - effective[0], 48)
        background = ET.parse(resources / "values/colors.xml").find(
            "color[@name='ic_launcher_background']")
        self.assertEqual(background.text.lower(), "#252b37")

    def test_windows_icon_contains_small_and_large_frames(self):
        with Image.open(ROOT / "windows/runner/resources/app_icon.ico") as image:
            self.assertEqual(image.ico.sizes(),
                             {(n, n) for n in (16, 24, 32, 48, 64, 128, 256)})

    def test_web_favicon_and_maskable_icons(self):
        directory = ROOT / "web"
        html = (directory / "index.html").read_text()
        self.assertIn('href="favicon.png"', html)
        self.assertIn('href="manifest.json"', html)
        with Image.open(directory / "favicon.png") as favicon:
            self.assertEqual(favicon.size, (32, 32))
        manifest = json.loads((directory / "manifest.json").read_text())
        self.assertEqual(len(manifest["icons"]), 4)
        for entry in manifest["icons"]:
            with self.subTest(icon=entry["src"]):
                with Image.open(directory / entry["src"]) as image:
                    size = int(entry["sizes"].split("x")[0])
                    self.assertEqual(image.size, (size, size))
                    if entry.get("purpose") == "maskable":
                        self.assertEqual(image.mode, "RGB")
                        pixels = image.load()
                        for y in range(size):
                            for x in range(size):
                                if pixels[x, y] != (37, 43, 55):
                                    radius = ((x - size / 2) ** 2 +
                                              (y - size / 2) ** 2) ** .5
                                    self.assertLessEqual(radius, size * .4)


if __name__ == "__main__":
    unittest.main()
