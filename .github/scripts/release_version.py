#!/usr/bin/env python3
"""Allocate one native/package version from the two release repositories."""

import argparse
import json
import os
from pathlib import Path
import re
import subprocess
import sys


TAG_PREFIX = "bplayer-v"
NUMBER = r"(?:0|[1-9][0-9]*)"
VERSION = re.compile(rf"({NUMBER})\.({NUMBER})\.({NUMBER})(?:\+({NUMBER}))?")


def parse_version(value: str) -> tuple[tuple[int, int, int], int]:
    match = VERSION.fullmatch(value)
    if match is None:
        raise ValueError(f"Unsupported release version: {value!r}")
    major, minor, patch = (int(match[index]) for index in (1, 2, 3))
    build = int(match[4] or 0)
    if max(major, minor, patch, build) > 65535:
        raise ValueError("Release version exceeds the Windows 16-bit component limit.")
    return (major, minor, patch), build


def history_versions(tags: list[str]) -> list[tuple[tuple[int, int, int], int]]:
    return [
        parse_version(tag.removeprefix(TAG_PREFIX))
        for tag in tags
        if tag.startswith(TAG_PREFIX)
    ]


def allocate(source: str, tags: list[str]) -> str:
    name, build = parse_version(source)
    history = history_versions(tags)
    if history:
        major, minor, patch = max(version[0] for version in history)
        name = max(name, (major, minor, patch + 1))
        build = max(build, max(version[1] for version in history) + 1)
    version = f"{'.'.join(map(str, name))}+{max(1, build)}"
    parse_version(version)
    return version


def check_publish(candidate: str, tags: list[str]) -> None:
    name, build = parse_version(candidate)
    history = history_versions(tags)
    if build < 1 or any(
        name <= old_name or build <= old_build for old_name, old_build in history
    ):
        raise ValueError(
            f"Release {candidate} is already used or older than release history. "
            "Start a new Release workflow dispatch to allocate a fresh version."
        )


def read_history(repository: str, token: str) -> list[str]:
    tags = []
    for endpoint, field in (("tags", "name"), ("releases", "tag_name")):
        result = subprocess.run(
            ["gh", "api", "--paginate", "--slurp",
             f"repos/{repository}/{endpoint}?per_page=100"],
            env={**os.environ, "GH_TOKEN": token},
            check=True,
            stdout=subprocess.PIPE,
            text=True,
        )
        pages = json.loads(result.stdout)
        if not isinstance(pages, list):
            raise ValueError(f"Invalid {endpoint} response from {repository}.")
        for page in pages:
            if not isinstance(page, list):
                raise ValueError(f"Invalid {endpoint} page from {repository}.")
            for item in page:
                if not isinstance(item, dict) or not isinstance(item.get(field), str):
                    raise ValueError(f"Invalid {endpoint} entry from {repository}.")
                tags.append(item[field])
    return tags


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--pubspec", type=Path, default=Path("pubspec.yaml"))
    parser.add_argument("--check-publish", metavar="VERSION")
    args = parser.parse_args(argv)
    try:
        default_branch = os.environ["RELEASE_DEFAULT_BRANCH"]
        if os.environ.get("GITHUB_REF") != f"refs/heads/{default_branch}":
            raise ValueError("Releases must be dispatched from the remote default branch.")
        tags = read_history(os.environ["GITHUB_REPOSITORY"], os.environ["GH_TOKEN"])
        tags += read_history(os.environ["PAGES_REPOSITORY"], os.environ["PAGES_TOKEN"])
        if args.check_publish is not None:
            check_publish(args.check_publish, tags)
            print(f"Release {args.check_publish} is still newer than both repositories.")
            return 0

        versions = re.findall(r"^version:\s*(\S+)\s*$", args.pubspec.read_text(), re.M)
        if len(versions) != 1:
            raise ValueError("pubspec.yaml must contain exactly one release version.")
        version = allocate(versions[0], tags)
        build_name, build_number = version.split("+")
        outputs = (
            f"version={version}\ntag={TAG_PREFIX}{version}\n"
            f"build_name={build_name}\nbuild_number={build_number}\n"
        )
        if output := os.environ.get("GITHUB_OUTPUT"):
            with Path(output).open("a") as stream:
                stream.write(outputs)
        print(outputs, end="")
        return 0
    except (ValueError, KeyError, OSError, subprocess.CalledProcessError) as error:
        print(f"Release version error: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
