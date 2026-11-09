"""Fetch pinned media_kit native assets before release builds invoke plugins.

The pinned plugins download these files during CocoaPods, Gradle, or CMake
configuration without reliable retries. Populate their existing cache paths so
their own integrity checks still run during the build.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import sys
import time
from http.client import HTTPException
from urllib.parse import quote, unquote, urlparse
from urllib.request import Request
from urllib.request import urlopen


VERSIONS = {
    "android": ("media_kit_libs_android_video", "1.3.8"),
    "macos": ("media_kit_libs_macos_video", "1.1.4"),
    "windows": ("media_kit_libs_windows_video", "1.0.11"),
}

ANDROID_BASE = "https://github.com/media-kit/libmpv-android-video-build/releases/download/v1.1.7"
WINDOWS_MPV_BASE = "https://github.com/media-kit/libmpv-win32-video-build/releases/download/2023-09-24"


def assets(platform: str, root: Path, pub_cache: Path) -> list[tuple[str, str, Path]]:
    """Return (URL, plugin-pinned digest, plugin cache path)."""
    if platform == "macos":
        name = "libmpv-xcframeworks-v0.6.0-macos-universal.tar.gz"
        url = (
            "https://github.com/media-kit/libmpv-darwin-build/releases/download/v0.6.0/"
            "libmpv-xcframeworks_v0.6.0_macos-universal-video-default.tar.gz"
        )
        path = (pub_cache / "hosted/pub.dev/media_kit_libs_macos_video-1.1.4"
                / "macos/.cache/xcframeworks" / name)
        return [(url, "sha256:84d2ad98e046e82c6dc34d8547d76c2afeaee89c0f53032773be8985c95536d6", path)]
    if platform == "android":
        cache = root / "build/media_kit_libs_android_video/v1.1.7"
        return [
            (f"{ANDROID_BASE}/{name}.jar", f"md5:{digest}", cache / f"{name}.jar")
            for name, digest in (
                ("default-arm64-v8a", "83df25b61193af8fa815e373143ac9af"),
                ("default-armeabi-v7a", "22e21526fefc0a2b8f17adbec9f57590"),
                ("default-x86_64", "6fa26bf0459b11f1c0b0dbc29e5b940d"),
                ("default-x86", "0d742b756dc9d1fcd84ea271d8b68f32"),
            )
        ]
    cache = root / "build/windows/x64"
    mpv = "mpv-dev-x86_64-20230924-git-652a1dd.7z"
    return [
        (f"{WINDOWS_MPV_BASE}/{mpv}", "md5:a832ef24b3a6ff97cd2560b5b9d04cd8", cache / mpv),
        ("https://github.com/alexmercerind/flutter-windows-ANGLE-OpenGL-ES/releases/download/v1.0.1/ANGLE.7z",
         "md5:e866f13e8d552348058afaafe869b1ed", cache / "ANGLE.7z"),
    ]


def check_package(root: Path, pub_cache: Path, platform: str) -> None:
    package, version = VERSIONS[platform]
    lock = (root / "pubspec.lock").read_text(encoding="utf-8")
    match = re.search(rf"(?ms)^  {re.escape(package)}:\n(.*?)(?=^  \S|\Z)", lock)
    if not match or not re.search(rf'^    version: "{re.escape(version)}"$', match[1], re.M):
        raise RuntimeError(f"{package} must be locked to {version}; update native asset pins with the plugin")
    plugin = pub_cache / "hosted/pub.dev" / f"{package}-{version}"
    if not plugin.is_dir():
        raise RuntimeError(f"Plugin not found after flutter pub get: {plugin}")


def digest_file(path: Path, algorithm: str) -> str:
    digest = hashlib.new(algorithm)
    with path.open("rb") as source:
        for chunk in iter(lambda: source.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def fetch(url: str, expected: str, destination: Path, *, attempts: int = 4,
          headers: dict[str, str] | None = None) -> None:
    algorithm, value = expected.split(":", 1)
    if destination.exists() and digest_file(destination, algorithm) == value:
        print(f"Verified cached asset: {destination}")
        return
    destination.parent.mkdir(parents=True, exist_ok=True)
    temporary = destination.with_name(destination.name + ".download")
    for attempt in range(1, attempts + 1):
        try:
            print(f"Fetching {url} (attempt {attempt}/{attempts})", flush=True)
            digest = hashlib.new(algorithm)
            request = Request(url, headers={"User-Agent": "BPlayer-release", **(headers or {})})
            with urlopen(request, timeout=90) as response, temporary.open("wb") as output:
                for chunk in iter(lambda: response.read(1024 * 1024), b""):
                    output.write(chunk)
                    digest.update(chunk)
            if digest.hexdigest() != value:
                raise ValueError(f"{algorithm} mismatch for {url}")
            os.replace(temporary, destination)
            print(f"Verified asset: {destination}")
            return
        except (OSError, ValueError, HTTPException) as error:
            temporary.unlink(missing_ok=True)
            if attempt == attempts:
                raise RuntimeError(f"Could not fetch verified asset {url}: {error}") from error
            print(f"Asset fetch failed: {error}; retrying", file=sys.stderr, flush=True)
            time.sleep(min(2 ** attempt, 8))


def release_asset_api_url(browser_url: str) -> str:
    """Find the same public asset via GitHub's release API CDN route."""
    parsed = urlparse(browser_url)
    match = re.fullmatch(r"/([^/]+)/([^/]+)/releases/download/([^/]+)/([^/]+)", parsed.path)
    if parsed.netloc != "github.com" or not match:
        raise ValueError(f"Not a GitHub release asset URL: {browser_url}")
    owner, repository, tag, name = (unquote(part) for part in match.groups())
    release_url = (f"https://api.github.com/repos/{quote(owner)}/{quote(repository)}"
                   f"/releases/tags/{quote(tag, safe='')}")
    request = Request(release_url, headers={
        "Accept": "application/vnd.github+json", "User-Agent": "BPlayer-release",
    })
    with urlopen(request, timeout=30) as response:
        release = json.load(response)
    for asset in release["assets"]:
        if asset["name"] == name:
            return asset["url"]
    raise ValueError(f"Release asset not found through GitHub API: {browser_url}")


def fetch_release_asset(url: str, expected: str, destination: Path) -> None:
    algorithm, value = expected.split(":", 1)
    if destination.exists() and digest_file(destination, algorithm) == value:
        print(f"Verified cached asset: {destination}")
        return
    try:
        api_url = release_asset_api_url(url)
        fetch(api_url, expected, destination,
              headers={"Accept": "application/octet-stream"})
    except (OSError, ValueError, KeyError, HTTPException, RuntimeError) as error:
        print(f"GitHub asset API failed: {error}; trying release URL", file=sys.stderr)
        fetch(url, expected, destination)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("platform", choices=VERSIONS)
    args = parser.parse_args()
    root = Path.cwd()
    pub_cache = Path(os.environ.get("PUB_CACHE", Path.home() / ".pub-cache"))
    check_package(root, pub_cache, args.platform)
    for url, expected, destination in assets(args.platform, root, pub_cache):
        fetch_release_asset(url, expected, destination)


if __name__ == "__main__":
    main()
