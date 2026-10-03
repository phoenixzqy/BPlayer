"""Remove debug companions before signing; reject them in final release archives."""
from __future__ import annotations

import argparse
from pathlib import Path, PurePosixPath
import re
import stat
import zipfile

DEBUG_SUFFIXES = (".map", ".pdb", ".debug", ".symbols", ".dsym", ".dwo", ".dwp", ".sym", ".dbg")


def is_debug(name: str) -> bool:
    parts = PurePosixPath(name.replace("\\", "/")).parts
    return any(part.lower().endswith(DEBUG_SUFFIXES) or
               part.lower() in {"mapping.txt", "obfuscation", "debug-symbols", "com.android.tools.build.debugsymbols"}
               for part in parts)


def check_archive(path: Path) -> None:
    with zipfile.ZipFile(path) as archive:
        leaked = [entry.filename for entry in archive.infolist() if is_debug(entry.filename)]
        if leaked:
            raise ValueError(f"Debug artifacts in {path.name}: {', '.join(leaked)}")
        if archive.testzip() is not None:
            raise ValueError(f"Corrupt archive: {path.name}")


def clean_tree(root: Path) -> None:
    if root.is_symlink() or not root.is_dir():
        raise ValueError("Expected a regular release directory")
    for path in sorted(root.rglob("*"), key=lambda p: len(p.parts), reverse=True):
        if path.is_symlink():
            if is_debug(path.relative_to(root).as_posix()):
                path.unlink()
            continue
        if is_debug(path.relative_to(root).as_posix()):
            if path.is_dir():
                path.rmdir()
            else:
                path.unlink()


def prepare_aab(source: Path, output: Path) -> None:
    """Produce an unsigned bundle; the workflow signs these sanitized bytes afresh."""
    if output.exists() or source.resolve() == output.resolve():
        raise ValueError("AAB output must be a new file")
    output.parent.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(source) as original, zipfile.ZipFile(output, "w") as public:
        seen = set()
        for entry in original.infolist():
            name = entry.filename
            parts = PurePosixPath(name).parts
            if name in seen or name.startswith("/") or ".." in parts or "\\" in name:
                raise ValueError(f"Unsafe bundle member: {name}")
            seen.add(name)
            if stat.S_ISLNK(entry.external_attr >> 16):
                raise ValueError(f"Bundle symlink: {name}")
            signature = re.fullmatch(r"META-INF/(MANIFEST\.MF|[^/]+\.(SF|RSA|DSA|EC))", name, re.I)
            if not is_debug(name) and not signature:
                public.writestr(entry, original.read(entry))
    check_archive(output)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="action", required=True)
    clean = sub.add_parser("clean-tree")
    clean.add_argument("path", type=Path)
    aab = sub.add_parser("prepare-aab")
    aab.add_argument("source", type=Path)
    aab.add_argument("output", type=Path)
    check = sub.add_parser("check")
    check.add_argument("paths", nargs="+", type=Path)
    args = parser.parse_args()
    if args.action == "clean-tree":
        clean_tree(args.path)
    elif args.action == "prepare-aab":
        prepare_aab(args.source, args.output)
    else:
        for path in args.paths:
            check_archive(path)


if __name__ == "__main__":
    main()
