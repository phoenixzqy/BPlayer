#!/usr/bin/env bash
set -euo pipefail

action="${1:-verify}"
case "$action" in
  doctor|bootstrap|format|analyze|test|build|verify) ;;
  *)
    printf 'usage: %s {doctor|bootstrap|format|analyze|test|build|verify}\n' "$0" >&2
    exit 2
    ;;
esac

command -v cmd.exe >/dev/null 2>&1 || {
  printf 'Windows interoperability is unavailable: cmd.exe was not found.\n' >&2
  exit 1
}

repo_windows="$(wslpath -w "$(git rev-parse --show-toplevel)")"

case "$repo_windows" in
  *[\ \&\(\)\[\]\{\}\^\=\;\!\',\`\~]*)
    printf 'The Windows bridge does not support this repository path: %s\n' "$repo_windows" >&2
    exit 1
    ;;
esac

(
  cd /mnt/c/Windows
  cmd.exe /d /c "pushd $repo_windows && powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File .github\\scripts\\flutter-win.ps1 $action"
)
