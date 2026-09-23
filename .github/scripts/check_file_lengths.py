"""Enforce maintainable line-count limits for tracked authored files."""

from __future__ import annotations

import argparse
from dataclasses import dataclass
import os
from pathlib import Path, PurePosixPath
import subprocess
import sys
from typing import Iterable


DEFAULT_MAX_LINES = 800

# These formats contain authored executable or declarative source. Documentation,
# lock files, generated project files, and data/localization resources are
# intentionally outside this metric because line count is not a useful proxy for
# their maintainability.
CHECKED_SUFFIXES = frozenset({
    ".c",
    ".cc",
    ".cpp",
    ".dart",
    ".gradle",
    ".h",
    ".hpp",
    ".kt",
    ".kts",
    ".ps1",
    ".py",
    ".sh",
    ".swift",
    ".xml",
    ".yaml",
    ".yml",
})

GENERATED_PATHS = frozenset({
    "ios/Flutter/flutter_export_environment.sh",
    "ios/Runner/GeneratedPluginRegistrant.h",
    "macos/Flutter/GeneratedPluginRegistrant.swift",
    "windows/flutter/generated_plugin_registrant.h",
})


@dataclass(frozen=True)
class LimitGroup:
    name: str
    max_lines: int
    patterns: tuple[str, ...]


# Groups are path-based and intentionally narrow. Add a pattern only when the
# file type has a cohesive reason to differ from the default, not to excuse a
# monolith that should be decomposed.
LIMIT_GROUPS = (
    LimitGroup(
        "A",
        1600,
        (
            "integration_test/*.dart",
            "integration_test/**/*.dart",
            "test/*.dart",
            "test/**/*.dart",
        ),
    ),
    LimitGroup(
        "B",
        400,
        (
            ".github/scripts/*.py",
            "lib/core/*.dart",
            "lib/shared/**/*.dart",
        ),
    ),
)

# Existing debt may not grow. Remove an entry as soon as the file is split below
# its group limit; the checker treats obsolete baseline entries as errors.
LEGACY_LIMITS = {
}


@dataclass(frozen=True)
class Violation:
    path: str
    lines: int | None
    message: str


def limit_for(path: str) -> tuple[str, int]:
    matches = [
        group
        for group in LIMIT_GROUPS
        if any(PurePosixPath(path).match(pattern) for pattern in group.patterns)
    ]
    if len(matches) > 1:
        names = ", ".join(group.name for group in matches)
        raise ValueError(f"{path} matches multiple file-length groups: {names}")
    if matches:
        return matches[0].name, matches[0].max_lines
    return "default", DEFAULT_MAX_LINES


def count_lines(path: Path) -> int:
    content = path.read_bytes()
    return content.count(b"\n") + int(bool(content) and not content.endswith(b"\n"))


def tracked_files(root: Path) -> list[str]:
    result = subprocess.run(
        ["git", "-C", str(root), "ls-files", "-z"],
        check=True,
        stdout=subprocess.PIPE,
    )
    return [
        item.decode("utf-8", errors="surrogateescape")
        for item in result.stdout.split(b"\0")
        if item
    ]


def check_files(root: Path, paths: Iterable[str]) -> list[Violation]:
    violations: list[Violation] = []
    checked_paths = {
        path
        for path in paths
        if Path(path).suffix.lower() in CHECKED_SUFFIXES
        and path not in GENERATED_PATHS
    }

    for path in sorted(checked_paths):
        lines = count_lines(root / path)
        group, max_lines = limit_for(path)
        legacy_limit = LEGACY_LIMITS.get(path)
        if legacy_limit is None and lines > max_lines:
            violations.append(Violation(
                path,
                lines,
                f"{lines} lines exceeds the {max_lines}-line {group} limit",
            ))
        elif legacy_limit is not None and lines > legacy_limit:
            violations.append(Violation(
                path,
                lines,
                f"{lines} lines exceeds its frozen legacy baseline of "
                f"{legacy_limit}; split the file rather than growing it",
            ))
        elif legacy_limit is not None and lines <= max_lines:
            violations.append(Violation(
                path,
                lines,
                f"now meets the {max_lines}-line {group} limit; remove its "
                "obsolete LEGACY_LIMITS entry",
            ))

    for path in sorted(LEGACY_LIMITS.keys() - checked_paths):
        violations.append(Violation(
            path,
            None,
            "legacy baseline points to a missing, renamed, or unchecked file",
        ))

    return violations


def github_command_escape(value: str, *, property_value: bool = False) -> str:
    escaped = value.replace("%", "%25").replace("\r", "%0D").replace("\n", "%0A")
    if property_value:
        escaped = escaped.replace(":", "%3A").replace(",", "%2C")
    return escaped


def emit_violation(violation: Violation) -> None:
    if os.environ.get("GITHUB_ACTIONS") == "true":
        path = github_command_escape(violation.path, property_value=True)
        message = github_command_escape(violation.message)
        print(f"::error file={path}::{message}")
    else:
        print(f"{violation.path}: {violation.message}", file=sys.stderr)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Check tracked authored files against path-based line limits.",
    )
    parser.add_argument(
        "--root",
        type=Path,
        default=Path(__file__).resolve().parents[2],
        help="repository root (defaults to this script's repository)",
    )
    args = parser.parse_args(argv)
    root = args.root.resolve()

    violations = check_files(root, tracked_files(root))
    for violation in violations:
        emit_violation(violation)
    if violations:
        return 1

    print(
        f"File length check passed ({DEFAULT_MAX_LINES}-line default; "
        f"{len(LIMIT_GROUPS)} path groups; "
        f"{len(LEGACY_LIMITS)} frozen legacy file).",
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
