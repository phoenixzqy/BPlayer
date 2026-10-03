import json
from pathlib import Path
import subprocess
import sys
import tempfile
import time
import unittest
from unittest.mock import patch

import ci_process


ROOT = Path(__file__).resolve().parents[2]


def wait_for_file(path):
    deadline = time.monotonic() + 20
    while not path.exists():
        if time.monotonic() >= deadline:
            raise AssertionError(f"Windows process did not start: {path}")
        time.sleep(0.05)


class CiProcessTest(unittest.TestCase):
    def test_native_exit_status_is_preserved(self):
        with self.assertRaises(subprocess.CalledProcessError) as failure:
            ci_process.run(
                [sys.executable, "-c", "raise SystemExit(7)"],
                cwd=ROOT, timeout=10,
            )
        self.assertEqual(failure.exception.returncode, 7)

    def test_native_process_has_a_real_deadline(self):
        start = time.monotonic()
        with self.assertRaises(subprocess.TimeoutExpired):
            ci_process.run(
                [sys.executable, "-c", "import time; time.sleep(300)"],
                cwd=ROOT, timeout=0.2,
            )
        self.assertLess(time.monotonic() - start, 10)


class WindowsCiProcessTest(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory(prefix="bplayer ci test ")
        self.addCleanup(self.directory.cleanup)
        self.root = Path(self.directory.name)
        self.entry = self.root / "entry.ps1"
        self.record = self.root / "processes.json"

    def command(self):
        return ci_process.windows_command(ROOT, self.entry)

    def create_sleeper(self):
        record = ci_process.windows_path(self.record).replace("'", "''")
        self.entry.write_text(
            'param([string]$SourceRoot, [string]$Action)\n'
            '$ErrorActionPreference = "Stop"\n'
            '$child = Start-Process powershell.exe -NoNewWindow -PassThru -ArgumentList '
            "'-NoProfile -NonInteractive -Command \"Start-Sleep -Seconds 300\"'\n"
            '$owned = @($PID, $child.Id) | ForEach-Object {\n'
            '  $process = Get-Process -Id $_\n'
            '  @{ id = $_; start = $process.StartTime.ToUniversalTime().Ticks.ToString() }\n'
            '}\n'
            f"$owned | ConvertTo-Json | Set-Content -LiteralPath '{record}.tmp'\n"
            f"Move-Item -LiteralPath '{record}.tmp' -Destination '{record}'\n"
            'Start-Sleep -Seconds 300\n',
        )

    def assert_owned_processes_stopped(self):
        wait_for_file(self.record)
        records = json.loads(self.record.read_text(encoding="utf-8-sig"))
        identities = ", ".join(
            f"@{{id={record['id']}; start='{record['start']}'}}"
            for record in records
        )
        probe = (
            f"$owned = @({identities}); "
            "$deadline = [DateTime]::UtcNow.AddSeconds(10); do { "
            "$alive = @($owned | Where-Object { "
            "$p = Get-Process -Id $_.id -ErrorAction SilentlyContinue; "
            "$p -and $p.StartTime.ToUniversalTime().Ticks.ToString() -eq $_.start"
            " }); if (-not $alive.Count) { exit 0 }; Start-Sleep -Milliseconds 100 "
            "} while ([DateTime]::UtcNow -lt $deadline); "
            "$alive | ConvertTo-Json; exit 1"
        )
        result = subprocess.run(
            ["powershell.exe", "-NoProfile", "-NonInteractive", "-WindowStyle", "Hidden", "-Command", probe],
            capture_output=True, text=True, timeout=15,
        )
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_worker_stdin_is_eof_and_native_failure_propagates(self):
        batch = self.root / "native.cmd"
        batch.write_bytes(b"@echo off\r\nset /p value=\r\nexit /b 7\r\n")
        path = ci_process.windows_path(batch).replace("'", "''")
        self.entry.write_text(
            'param([string]$SourceRoot, [string]$Action)\n'
            f"& '{path}'\nexit $LASTEXITCODE\n",
        )
        with self.assertRaises(subprocess.CalledProcessError) as failure:
            ci_process.run(self.command(), cwd=ROOT, timeout=20, cooperative=True)
        self.assertEqual(failure.exception.returncode, 7)

    def test_timeout_stops_windows_worker_and_grandchild(self):
        self.create_sleeper()
        with self.assertRaises(subprocess.TimeoutExpired):
            ci_process.run(self.command(), cwd=ROOT, timeout=8, cooperative=True)
        self.assert_owned_processes_stopped()

    def test_windows_exit_code_cannot_wrap_to_success_in_wsl(self):
        self.entry.write_text("exit 256\n")
        with self.assertRaises(subprocess.CalledProcessError) as failure:
            ci_process.run(self.command(), cwd=ROOT, timeout=20, cooperative=True)
        self.assertEqual(failure.exception.returncode, 1)

    def test_missing_entry_script_fails_before_running_gates(self):
        with self.assertRaises(subprocess.CalledProcessError) as failure:
            ci_process.run(self.command(), cwd=ROOT, timeout=20, cooperative=True)
        self.assertEqual(failure.exception.returncode, 1)

    def test_interrupt_stops_windows_worker_and_grandchild(self):
        self.create_sleeper()
        command = self.command()
        original = subprocess.Popen

        def start(*args, **kwargs):
            process = original(*args, **kwargs)
            wait = process.wait
            interrupted = False

            def interrupt_once(timeout=None):
                nonlocal interrupted
                if not interrupted:
                    interrupted = True
                    wait_for_file(self.record)
                    raise KeyboardInterrupt
                return wait(timeout)

            process.wait = interrupt_once
            return process

        with (
            patch.object(ci_process.subprocess, "Popen", side_effect=start),
            self.assertRaises(KeyboardInterrupt),
        ):
            ci_process.run(command, cwd=ROOT, timeout=30, cooperative=True)
        self.assert_owned_processes_stopped()

    def test_parent_death_closes_control_pipe_and_stops_windows_children(self):
        self.create_sleeper()
        helper = self.root / "parent.py"
        helper.write_text(
            "import sys\nfrom pathlib import Path\n"
            f"sys.path.insert(0, {str(ROOT / '.github/scripts')!r})\n"
            "import ci_process\n"
            f"ci_process.run({self.command()!r}, cwd=Path({str(ROOT)!r}), "
            "timeout=60, cooperative=True)\n",
        )
        parent = subprocess.Popen(
            [sys.executable, str(helper)], stdin=subprocess.DEVNULL,
        )
        try:
            wait_for_file(self.record)
        finally:
            parent.kill()
            parent.wait(timeout=10)
        self.assert_owned_processes_stopped()


if __name__ == "__main__":
    unittest.main()
