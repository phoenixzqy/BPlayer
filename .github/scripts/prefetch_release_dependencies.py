"""Prefetch verified Gradle and SQLite binaries before release build hooks run."""

from __future__ import annotations

import argparse
import os
from pathlib import Path
import re

from prefetch_media_kit import fetch, fetch_release_asset


SQLITE_VERSION = "3.5.2"
GRADLE_NAME = "gradle-9.3.1-all.zip"
GRADLE_SHA256 = "17f277867f6914d61b1aa02efab1ba7bb439ad652ca485cd8ca6842fccec6e43"
KOTLIN_COMPILERS = (
    ("2.2.21", "9588fa696ac5507af764fd5660df6894185e12704ec1bc3f5cb772af4987f295",
     "0b33c64f2622ba3bc8283378bdb7505f2be330a2275807038ad54359b33ddf9b"),
    ("2.4.0", "c2b25e8c1c93ec416ba4327f5e31eaec0f0c8847241b9353e294b8db9dce564f",
     "f5d78540108e7bbc9162253ce52c42507ead2e530945213dd2a3b793b590c53c"),
)
SQLITE_ASSETS = {
    "macos": (
        ("libsqlite3.x64.macos.dylib", "4ee3335ce95e17c36e4002bfeede2a3b2f77d9ac8434d0b7ed421d3e2205b216", "libsqlite3.dylib"),
        ("libsqlite3.arm64.macos.dylib", "6d80ba56cff1fa44f62bebc3e6b6b71513cc628862a9745c223c7bea8bf813f3", "libsqlite3.dylib"),
    ),
    "ios": (
        ("libsqlite3.arm64.ios.dylib", "f1bc69a4304a21e472c15f849c34ae46539483cfa7ce901f54175c6d6cc17991", "libsqlite3.dylib"),
    ),
    "windows": (
        ("sqlite3.x64.windows.dll", "2bf39f2aadafdc59a90b260f582a8fccebc5b89eb94175fdbaa9148c1e1f084d", "sqlite3.dll"),
    ),
}


def sqlite_assets(root: Path, pub_cache: Path, platform: str) -> list[tuple[str, str, Path]]:
    lock = (root / "pubspec.lock").read_text(encoding="utf-8")
    section = re.search(r"(?ms)^  sqlite3:\n(.*?)(?=^  \S|\Z)", lock)
    if not section or not re.search(rf'^    version: "{SQLITE_VERSION}"$', section[1], re.M):
        raise RuntimeError(f"sqlite3 must be locked to {SQLITE_VERSION}; review the native asset pins")
    hashes = (pub_cache / "hosted/pub.dev" / f"sqlite3-{SQLITE_VERSION}"
              / "lib/src/hook/asset_hashes.dart").read_text(encoding="utf-8")
    shared = root / ".dart_tool/hooks_runner/shared/sqlite3/build"
    result = []
    for source_name, digest, output_name in SQLITE_ASSETS[platform]:
        if f"'{source_name}': '{digest}'" not in hashes:
            raise RuntimeError(f"sqlite3 package hash differs from pinned release asset: {source_name}")
        url = ("https://github.com/simolus3/sqlite3.dart/releases/download/"
               f"sqlite3-{SQLITE_VERSION}/{source_name}")
        result.append((url, f"sha256:{digest}", shared / f"download-{digest[:8]}" / output_name))
    return result


def prefetch_gradle(root: Path, temporary: Path) -> None:
    wrapper = root / "android/gradle/wrapper/gradle-wrapper.properties"
    properties = wrapper.read_text(encoding="utf-8")
    expected_url = f"distributionUrl=https\\://services.gradle.org/distributions/{GRADLE_NAME}"
    expected_hash = f"distributionSha256Sum={GRADLE_SHA256}"
    if expected_url not in properties.splitlines() or expected_hash not in properties.splitlines():
        raise RuntimeError("Gradle wrapper version or digest differs from the verified release asset")
    destination = temporary / GRADLE_NAME
    url = ("https://github.com/gradle/gradle-distributions/releases/download/"
           f"v9.3.1/{GRADLE_NAME}")
    fetch_release_asset(url, f"sha256:{GRADLE_SHA256}", destination)
    local_url = destination.resolve().as_uri().replace(":", r"\:")
    wrapper.write_text(properties.replace(expected_url, f"distributionUrl={local_url}"), encoding="utf-8")


def prefetch_kotlin_compiler(root: Path, gradle_home: Path) -> None:
    """Use a verified local copy when Maven Central redirects the JAR to GitHub."""
    settings = (root / "android/settings.gradle.kts").read_text(encoding="utf-8")
    if 'id("org.jetbrains.kotlin.android") version "2.4.0"' not in settings:
        raise RuntimeError("Android Kotlin plugin version changed; review compiler asset pins")
    repository = gradle_home / "verified-maven"
    for version, jar_sha256, pom_sha256 in KOTLIN_COMPILERS:
        relative = (f"org/jetbrains/kotlin/kotlin-compiler-embeddable/{version}/"
                    f"kotlin-compiler-embeddable-{version}")
        fetch(f"https://maven-central.storage-download.googleapis.com/maven2/{relative}.jar",
              f"sha256:{jar_sha256}", repository / f"{relative}.jar")
        fetch(f"https://repo.maven.apache.org/maven2/{relative}.pom",
              f"sha256:{pom_sha256}", repository / f"{relative}.pom")
    init_dir = gradle_home / "init.d"
    init_dir.mkdir(parents=True, exist_ok=True)
    (init_dir / "bplayer-verified-kotlin.gradle").write_text(
        """def verifiedMaven = new File(gradle.gradleUserHomeDir, 'verified-maven')
gradle.beforeSettings { settings ->
    settings.dependencyResolutionManagement.repositories.maven {
        url = verifiedMaven.toURI()
        content { includeModule('org.jetbrains.kotlin', 'kotlin-compiler-embeddable') }
    }
}
""", encoding="utf-8")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("dependency", choices=("gradle", *SQLITE_ASSETS))
    args = parser.parse_args()
    root = Path.cwd()
    if args.dependency == "gradle":
        prefetch_gradle(root, Path(os.environ["RUNNER_TEMP"]))
        prefetch_kotlin_compiler(root, Path(os.environ["GRADLE_USER_HOME"]))
        return
    pub_cache = Path(os.environ.get("PUB_CACHE", Path.home() / ".pub-cache"))
    for url, digest, destination in sqlite_assets(root, pub_cache, args.dependency):
        fetch_release_asset(url, digest, destination)


if __name__ == "__main__":
    main()
