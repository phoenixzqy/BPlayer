"""Retain only the just-published BPlayer release in each publication repository."""

from __future__ import annotations

import json
import os
import subprocess
import sys


PREFIX = "bplayer-v"


def prune_releases(repository: str, token: str, keep_tag: str) -> None:
    if not keep_tag.startswith(PREFIX):
        raise ValueError("The retained tag must be a BPlayer release tag.")
    env = {**os.environ, "GH_TOKEN": token}
    result = subprocess.run(
        ["gh", "api", "--paginate", "--slurp",
         f"repos/{repository}/releases?per_page=100"],
        env=env, check=True, capture_output=True, text=True,
    )
    pages = json.loads(result.stdout)
    if not isinstance(pages, list) or any(not isinstance(page, list) for page in pages):
        raise ValueError(f"Invalid release listing for {repository}.")
    published = set()
    for page in pages:
        for release in page:
            if (not isinstance(release, dict)
                    or not isinstance(release.get("tag_name"), str)
                    or not isinstance(release.get("draft"), bool)):
                raise ValueError(f"Invalid release entry for {repository}.")
            tag = release["tag_name"]
            if not release["draft"] and tag.startswith(PREFIX):
                published.add(tag)
    if keep_tag not in published:
        raise ValueError(
            f"Cannot prune {repository}: {keep_tag} is not a published release.",
        )
    for tag in sorted(published - {keep_tag}):
        subprocess.run(
            ["gh", "release", "delete", tag, "--repo", repository,
             "--cleanup-tag", "--yes"],
            env=env, check=True,
        )


def main() -> int:
    try:
        for repository, token in (
            (os.environ["GITHUB_REPOSITORY"], os.environ["PRIVATE_TOKEN"]),
            (os.environ["PAGES_REPOSITORY"], os.environ["PAGES_TOKEN"]),
        ):
            prune_releases(repository, token, os.environ["TAG"])
    except (KeyError, OSError, ValueError, subprocess.CalledProcessError) as error:
        print(f"Release retention failed: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
