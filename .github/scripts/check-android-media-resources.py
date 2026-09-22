#!/usr/bin/env python3
"""Check the packaged APK, not just source XML, for runtime-loaded media icons."""

import argparse
import pathlib
import re
import subprocess


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--aapt2", required=True, type=pathlib.Path)
    parser.add_argument("apk", type=pathlib.Path)
    args = parser.parse_args()
    result = subprocess.run(
        [str(args.aapt2), "dump", "resources", str(args.apk)],
        check=True,
        capture_output=True,
        text=True,
    )
    packaged = set(re.findall(
        r"^\s*resource 0x[0-9a-f]+ drawable/([a-z0-9_]+)\b",
        result.stdout,
        re.MULTILINE,
    ))
    required = {
        "ic_stat_audio",
        "audio_service_play_arrow",
        "audio_service_pause",
        "audio_service_stop",
        "audio_service_skip_next",
        "audio_service_skip_previous",
        "audio_service_fast_forward",
        "audio_service_fast_rewind",
    }
    missing = sorted(required - packaged)
    if missing:
        parser.exit(1, f"Missing packaged Android media icons: {', '.join(missing)}\n")
    print(f"Verified {len(required)} runtime-loaded Android media icons in {args.apk.name}")


if __name__ == "__main__":
    main()
