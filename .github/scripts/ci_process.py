"""Bound local gates and cancel only their owned process trees."""

from __future__ import annotations

import os
from pathlib import Path
import signal
import subprocess


def windows_path(path: Path) -> str:
    if os.name == "nt":
        return str(path)
    return subprocess.check_output(
        ["wslpath", "-w", str(path)], text=True, timeout=10,
    ).strip()


def windows_command(root: Path, entry: Path | None = None) -> list[str]:
    command = [
        "powershell.exe", "-NoProfile", "-NonInteractive", "-WindowStyle", "Hidden",
        "-ExecutionPolicy", "Bypass", "-File",
        windows_path(root / ".github/scripts/run-ci-windows.ps1"),
        "-SourceRoot", windows_path(root), "-Action", "ci",
    ]
    if entry is not None:
        command.extend(["-EntryScript", windows_path(entry)])
    return command


def _stop(process: subprocess.Popen, cooperative: bool) -> None:
    if cooperative:
        # EOF reaches the Windows supervisor even across WSL interop.
        process.stdin.close()
        try:
            process.wait(timeout=10)
            return
        except subprocess.TimeoutExpired:
            pass
    if os.name == "nt":
        if process.poll() is None:
            subprocess.run(
                ["taskkill.exe", "/PID", str(process.pid), "/T", "/F"],
                check=True, timeout=10, stdout=subprocess.DEVNULL,
            )
    else:
        try:
            os.killpg(process.pid, signal.SIGTERM)
        except ProcessLookupError:
            pass
        try:
            process.wait(timeout=5)
        except subprocess.TimeoutExpired:
            pass
        try:
            os.killpg(process.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
    process.wait(timeout=10)


def run(
    command: list[str],
    *,
    cwd: Path,
    timeout: float,
    cooperative: bool = False,
) -> None:
    def cancel(_signal, _frame):
        raise KeyboardInterrupt

    options = (
        {"creationflags": subprocess.CREATE_NEW_PROCESS_GROUP | subprocess.CREATE_NO_WINDOW}
        if os.name == "nt" else {"start_new_session": True}
    )
    process = subprocess.Popen(
        command, cwd=cwd,
        stdin=subprocess.PIPE if cooperative else subprocess.DEVNULL,
        **options,
    )
    previous_term = signal.signal(signal.SIGTERM, cancel)
    try:
        code = process.wait(timeout=timeout)
        if code:
            raise subprocess.CalledProcessError(code, command)
    finally:
        previous = signal.signal(signal.SIGINT, signal.SIG_IGN)
        signal.signal(signal.SIGTERM, signal.SIG_IGN)
        try:
            _stop(process, cooperative)
        finally:
            signal.signal(signal.SIGINT, previous)
            signal.signal(signal.SIGTERM, previous_term)
