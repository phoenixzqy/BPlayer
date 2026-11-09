"""Prefetch verified Gradle and SQLite binaries before release build hooks run."""

from __future__ import annotations

import argparse
import os
from pathlib import Path
import re

from prefetch_media_kit import fetch_release_asset


SQLITE_VERSION = "3.5.2"
GRADLE_NAME = "gradle-9.3.1-all.zip"
GRADLE_SHA256 = "17f277867f6914d61b1aa02efab1ba7bb439ad652ca485cd8ca6842fccec6e43"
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


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("dependency", choices=("gradle", *SQLITE_ASSETS))
    args = parser.parse_args()
    root = Path.cwd()
    if args.dependency == "gradle":
        prefetch_gradle(root, Path(os.environ["RUNNER_TEMP"]))
        return
    pub_cache = Path(os.environ.get("PUB_CACHE", Path.home() / ".pub-cache"))
    for url, digest, destination in sqlite_assets(root, pub_cache, args.dependency):
        fetch_release_asset(url, digest, destination)


if __name__ == "__main__":
    main()
