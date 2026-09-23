"""Run the preserved CI gates locally, optionally validating a Git push."""

from __future__ import annotations

import argparse
import os
from pathlib import Path
import subprocess
import sys
from typing import Iterable


ROOT = Path(__file__).resolve().parents[2]


def git(root: Path, *arguments: str) -> str:
    return subprocess.check_output(
        ["git", *arguments], cwd=root, text=True,
    ).strip()


def push_target(root: Path, updates: Iterable[str]) -> str | None:
    commits = set()
    for update in updates:
        fields = update.split()
        if len(fields) != 4:
            raise ValueError("Invalid pre-push input; expected four fields.")
        _, local_oid, _, _ = fields
        if local_oid and set(local_oid) == {"0"}:
            continue
        commits.add(git(root, "rev-parse", "--verify", f"{local_oid}^{{commit}}"))
    if not commits:
        return None
    head = git(root, "rev-parse", "HEAD")
    if commits != {head}:
        raise ValueError(
            "Push only the checked-out HEAD (or tags pointing to it). "
            "Check out other tips and push them separately so each is validated.",
        )
    assert_clean(root, head)
    return head


def assert_clean(root: Path, head: str) -> None:
    if git(root, "rev-parse", "HEAD") != head:
        raise ValueError("HEAD changed during validation; retry the push.")
    if git(root, "status", "--porcelain", "--untracked-files=all"):
        raise ValueError(
            "Local CI requires a clean checkout for pushes. "
            "Commit or move aside staged, unstaged, and untracked changes first.",
        )


def gate_commands(root: Path) -> list[list[str]]:
    scripts = root / ".github" / "scripts"
    commands = [
        [sys.executable, "-m", "unittest", "discover", "-s", str(scripts),
         "-p", "test_*.py"],
        [sys.executable, str(scripts / "check_file_lengths.py")],
    ]
    if os.name == "nt":
        commands.append([
            "powershell.exe", "-NoProfile", "-NonInteractive",
            "-ExecutionPolicy", "Bypass", "-File",
            str(scripts / "flutter-win.ps1"), "-Action", "ci",
            "-SourceRoot", str(root),
        ])
    else:
        commands.append(["bash", str(scripts / "flutter-win.sh"), "ci"])
    return commands


def run_gates(root: Path) -> None:
    for command in gate_commands(root):
        print(f"==> {subprocess.list2cmdline(command)}", flush=True)
        subprocess.run(command, cwd=root, check=True)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--pre-push", action="store_true")
    args = parser.parse_args(argv)
    try:
        head = push_target(ROOT, sys.stdin) if args.pre_push else None
        if args.pre_push and head is None:
            print("No commits to validate (empty or deletion-only push).")
            return 0
        run_gates(ROOT)
        if head is not None:
            assert_clean(ROOT, head)
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        print(f"Local CI failed: {error}", file=sys.stderr)
        return 1
    print("All local CI gates passed.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
