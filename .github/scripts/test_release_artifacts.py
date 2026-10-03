import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest
import zipfile

import release_artifacts as artifacts


class ReleaseArtifactsTest(unittest.TestCase):
    def test_bundle_removes_mapping_and_signatures_preserves_payload(self):
        with tempfile.TemporaryDirectory() as directory:
            source, output = Path(directory) / "in.aab", Path(directory) / "out.aab"
            with zipfile.ZipFile(source, "w") as archive:
                for name in ("BUNDLE-METADATA/com.android.tools.build.obfuscation/proguard.map",
                             "META-INF/MANIFEST.MF", "META-INF/RELEASE.RSA",
                             "META-INF/RELEASE.SF", "BUNDLE-METADATA/com.android.tools.build.debugsymbols/arm64/libapp.so.sym",
                             "base/dex/classes.dex", "BundleConfig.pb"):
                    archive.writestr(name, name.encode())
            artifacts.prepare_aab(source, output)
            with zipfile.ZipFile(output) as archive:
                self.assertEqual(archive.namelist(), ["base/dex/classes.dex", "BundleConfig.pb"])
                self.assertEqual(archive.read("base/dex/classes.dex"), b"base/dex/classes.dex")

    def test_final_archive_rejects_each_debug_companion(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "package.zip"
            for name in ("app.pdb", "app.js.map", "app.dSYM/Contents/info", "mapping.txt", "libapp.so.dbg",
                         "BUNDLE-METADATA/com.android.tools.build.debugsymbols/arm64/libapp.so.sym",
                         "BUNDLE-METADATA/com.android.tools.build.obfuscation/proguard.map"):
                with self.subTest(name=name):
                    with zipfile.ZipFile(path, "w") as archive:
                        archive.writestr(name, b"private")
                    with self.assertRaisesRegex(ValueError, "Debug artifacts"):
                        artifacts.check_archive(path)

    def test_clean_tree_preserves_binaries(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "app.exe").write_bytes(b"binary")
            (root / "app.pdb").write_bytes(b"symbols")
            nested = root / "app.dSYM" / "Contents"
            nested.mkdir(parents=True)
            (nested / "symbols").write_bytes(b"symbols")
            artifacts.clean_tree(root)
            self.assertEqual(list(root.iterdir()), [root / "app.exe"])

    @unittest.skipUnless(shutil.which("keytool") and shutil.which("jarsigner"), "JDK required")
    def test_sanitized_bundle_can_be_signed_and_verified(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            store, bundle, output = root / "signing.jks", root / "signed.aab", root / "public.aab"
            env = {**os.environ, "TEST_STORE_PASS": "fixture-password"}
            subprocess.run(["keytool", "-genkeypair", "-alias", "release", "-keyalg", "RSA",
                            "-keystore", str(store), "-storepass:env", "TEST_STORE_PASS",
                            "-keypass:env", "TEST_STORE_PASS", "-dname", "CN=Fixture", "-validity", "1"],
                           env=env, check=True, capture_output=True)
            with zipfile.ZipFile(bundle, "w") as archive:
                archive.writestr("base/dex/classes.dex", b"fixture")
                archive.writestr("BUNDLE-METADATA/com.android.tools.build.obfuscation/proguard.map", b"map")
            sign = ["jarsigner", "-keystore", str(store), "-storepass:env", "TEST_STORE_PASS",
                    "-keypass:env", "TEST_STORE_PASS"]
            subprocess.run([*sign, str(bundle), "release"], env=env, check=True, capture_output=True)
            artifacts.prepare_aab(bundle, output)
            subprocess.run([*sign, str(output), "release"], env=env, check=True, capture_output=True)
            result = subprocess.run(["jarsigner", "-verify", str(output)], check=True, capture_output=True, text=True)
            self.assertIn("jar verified.", result.stdout)
            artifacts.check_archive(output)


if __name__ == "__main__":
    unittest.main()
