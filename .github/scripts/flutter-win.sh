#!/usr/bin/env bash
set -euo pipefail

action="${1:-verify}"
case "$action" in
  doctor|bootstrap|format|analyze|test|integration|decode|streaming|video|live|frames|build|demo|profile|verify|ci|path) ;;
  *)
    printf 'usage: %s {doctor|bootstrap|format|analyze|test|integration|decode|streaming|video|live|frames|build|demo|profile|verify|ci|path}\n' "$0" >&2
    exit 2
    ;;
esac

command -v powershell.exe >/dev/null 2>&1 || {
  printf 'Windows interoperability is unavailable: powershell.exe was not found.\n' >&2
  exit 1
}

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
repo_windows="$(wslpath -w "$repo")"
script_windows="$(wslpath -w "$repo/.github/scripts/flutter-win.ps1")"

powershell.exe -NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File "$script_windows" \
  -Action "$action" -SourceRoot "$repo_windows"
