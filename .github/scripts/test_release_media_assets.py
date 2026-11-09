import hashlib
from io import BytesIO
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
from urllib.error import HTTPError

import prefetch_media_kit as media


class ReleaseMediaAssetsTest(unittest.TestCase):
    def test_retries_http_failure_and_keeps_only_verified_file(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "asset.jar"
            expected = "md5:" + hashlib.md5(b"valid").hexdigest()
            with patch.object(media, "urlopen", side_effect=[
                HTTPError("https://example.test/asset", 504, "Gateway Timeout", {}, None),
                BytesIO(b"valid"),
            ]) as download, patch.object(media.time, "sleep"):
                media.fetch("https://example.test/asset", expected, path)
            self.assertEqual(download.call_count, 2)
            self.assertEqual(path.read_bytes(), b"valid")
            self.assertFalse(path.with_name("asset.jar.download").exists())

    def test_retries_hash_mismatch_without_promoting_bad_bytes(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "asset.jar"
            expected = "sha256:" + hashlib.sha256(b"valid").hexdigest()
            with patch.object(media, "urlopen", side_effect=[BytesIO(b"bad"), BytesIO(b"valid")]), \
                    patch.object(media.time, "sleep"):
                media.fetch("https://example.test/asset", expected, path)
            self.assertEqual(path.read_bytes(), b"valid")

    def test_exhausted_downloads_fail_without_cache_file(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "asset.jar"
            with patch.object(media, "urlopen", return_value=BytesIO(b"bad")), \
                    patch.object(media.time, "sleep"):
                with self.assertRaisesRegex(RuntimeError, "Could not fetch verified asset"):
                    media.fetch("https://example.test/asset", "md5:" + "0" * 32, path, attempts=2)
            self.assertFalse(path.exists())
            self.assertFalse(path.with_name("asset.jar.download").exists())

    def test_verified_cache_skips_network(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "asset.jar"
            path.write_bytes(b"valid")
            with patch.object(media, "urlopen") as download:
                media.fetch("https://example.test/asset", "md5:" + hashlib.md5(b"valid").hexdigest(), path)
            download.assert_not_called()

    def test_cache_paths_match_plugin_build_directories(self):
        root, pub_cache = Path("/repo"), Path("/pub")
        self.assertEqual(
            [path for _, _, path in media.assets("android", root, pub_cache)],
            [root / f"build/media_kit_libs_android_video/v1.1.7/default-{abi}.jar"
             for abi in ("arm64-v8a", "armeabi-v7a", "x86_64", "x86")],
        )
        self.assertEqual(
            [path.parent for _, _, path in media.assets("windows", root, pub_cache)],
            [root / "build/windows/x64"] * 2,
        )
        self.assertEqual(
            media.assets("macos", root, pub_cache)[0][2].parent,
            pub_cache / "hosted/pub.dev/media_kit_libs_macos_video-1.1.4/macos/.cache/xcframeworks",
        )

    def test_resolves_exact_release_asset_via_api(self):
        browser_url = "https://github.com/media-kit/libmpv-darwin-build/releases/download/v0.6.0/libmpv.tar.gz"
        release = {"assets": [
            {"name": "other.tar.gz", "url": "https://api.github.com/other"},
            {"name": "libmpv.tar.gz", "url": "https://api.github.com/assets/123"},
        ]}
        with patch.object(media, "urlopen", return_value=BytesIO(json.dumps(release).encode())) as open_url:
            self.assertEqual(media.release_asset_api_url(browser_url), "https://api.github.com/assets/123")
        self.assertIn("/releases/tags/v0.6.0", open_url.call_args.args[0].full_url)

    def test_api_download_uses_same_hash_and_falls_back_to_release_url(self):
        browser_url = "https://github.com/example/repo/releases/download/v1/asset.jar"
        expected = "md5:" + hashlib.md5(b"valid").hexdigest()
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "asset.jar"
            with patch.object(media, "release_asset_api_url", return_value="https://api.github.com/assets/123"), \
                    patch.object(media, "urlopen", side_effect=[
                        *[HTTPError("https://api.github.com/assets/123", 503, "Unavailable", {}, None)
                          for _ in range(4)],
                        BytesIO(b"valid"),
                    ]) as open_url, patch.object(media.time, "sleep"):
                media.fetch_release_asset(browser_url, expected, path)
            self.assertEqual(path.read_bytes(), b"valid")
            self.assertEqual(open_url.call_count, 5)
            self.assertEqual(open_url.call_args.args[0].full_url, browser_url)

    def test_release_builds_prefetch_before_plugin_configuration(self):
        workflow = (Path(__file__).parents[1] / "workflows/release.yml").read_text()
        for platform, next_job in (("android", "  ios:"), ("macos", "  windows:"),
                                   ("windows", "  publish:")):
            section = workflow.split(f"  {platform}:\n", 1)[1].split(next_job, 1)[0]
            self.assertLess(section.index("flutter pub get --enforce-lockfile"),
                            section.index(f"prefetch_media_kit.py {platform}"))
            self.assertLess(section.index(f"prefetch_media_kit.py {platform}"),
                            section.index(f"flutter build {platform if platform != 'android' else 'apk'}"))
        macos = workflow.split("  macos:\n", 1)[1].split("  windows:", 1)[0]
        self.assertIn('make -C "$plugin"', macos)
        self.assertIn('test -d "$plugin/Frameworks/.symlinks/mpv/macos"', macos)


if __name__ == "__main__":
    unittest.main()
