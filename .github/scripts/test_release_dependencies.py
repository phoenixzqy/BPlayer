from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import prefetch_release_dependencies as dependencies


class ReleaseDependenciesTest(unittest.TestCase):
    def test_sqlite_assets_use_plugin_hashes_and_shared_hook_cache(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            pub_cache = root / "pub"
            (root / "pubspec.lock").write_text('  sqlite3:\n    version: "3.5.2"\n')
            hashes = (pub_cache / "hosted/pub.dev/sqlite3-3.5.2/lib/src/hook/asset_hashes.dart")
            hashes.parent.mkdir(parents=True)
            hashes.write_text("\n".join(
                f"'{name}': '{digest}'," for assets in dependencies.SQLITE_ASSETS.values()
                for name, digest, _ in assets
            ))
            for platform, expected_count in (("macos", 2), ("ios", 1), ("windows", 1)):
                assets = dependencies.sqlite_assets(root, pub_cache, platform)
                self.assertEqual(len(assets), expected_count)
                for url, expected, destination in assets:
                    digest = expected.removeprefix("sha256:")
                    self.assertIn(f"sqlite3-3.5.2/", url)
                    self.assertEqual(destination.parent.name, f"download-{digest[:8]}")
                    self.assertEqual(destination.parents[1],
                                     root / ".dart_tool/hooks_runner/shared/sqlite3/build")
            hashes.write_text("// changed upstream hashes\n")
            with self.assertRaisesRegex(RuntimeError, "package hash differs"):
                dependencies.sqlite_assets(root, pub_cache, "windows")

    def test_gradle_prefetch_uses_verified_zip_from_local_file_url(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            wrapper = root / "android/gradle/wrapper/gradle-wrapper.properties"
            wrapper.parent.mkdir(parents=True)
            original = (f"distributionUrl=https\\://services.gradle.org/distributions/"
                        f"{dependencies.GRADLE_NAME}\n"
                        f"distributionSha256Sum={dependencies.GRADLE_SHA256}\n")
            wrapper.write_text(original)
            with patch.object(dependencies, "fetch_release_asset") as fetch:
                dependencies.prefetch_gradle(root, root / "temp")
            self.assertEqual(fetch.call_args.args[1],
                             f"sha256:{dependencies.GRADLE_SHA256}")
            self.assertEqual(fetch.call_args.args[2], root / "temp" / dependencies.GRADLE_NAME)
            self.assertIn("distributionUrl=file\\:///", wrapper.read_text())
            self.assertIn(f"distributionSha256Sum={dependencies.GRADLE_SHA256}",
                          wrapper.read_text())
            wrapper.write_text(original.replace("all.zip", "bin.zip"))
            with self.assertRaisesRegex(RuntimeError, "wrapper version or digest differs"):
                dependencies.prefetch_gradle(root, root / "temp")

    def test_release_builds_prefetch_before_hooks_and_verify_only_skips_publish(self):
        workflow = (Path(__file__).parents[1] / "workflows/release.yml").read_text()
        for platform, next_job in (("android", "  ios:"), ("ios", "  macos:"),
                                   ("macos", "  windows:"), ("windows", "  publish:")):
            section = workflow.split(f"  {platform}:\n", 1)[1].split(next_job, 1)[0]
            prefetch = f"prefetch_release_dependencies.py {platform if platform != 'android' else 'gradle'}"
            self.assertLess(section.index("flutter pub get --enforce-lockfile"), section.index(prefetch))
            build = f"flutter build {platform if platform != 'android' else 'apk'}"
            self.assertLess(section.index(prefetch), section.index(build))
        self.assertIn("    if: ${{ !inputs.verify_only }}", workflow.split("  publish:\n", 1)[1])


if __name__ == "__main__":
    unittest.main()
