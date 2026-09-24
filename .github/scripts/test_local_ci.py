import contextlib
import io
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

import local_ci
import ci_process


class PushTargetTest(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        self.root = Path(self.directory.name)
        self.git("init", "--quiet")
        self.git("config", "user.name", "Local CI Test")
        self.git("config", "user.email", "test@example.invalid")
        self.git("config", "commit.gpgsign", "false")
        self.git("config", "core.hooksPath", str(self.root / "no-hooks"))
        (self.root / "file.txt").write_text("first\n")
        self.git("add", ".")
        self.git("commit", "--quiet", "-m", "first")
        self.head = self.git("rev-parse", "HEAD")

    def git(self, *arguments):
        return local_ci.git(self.root, *arguments)

    def update(self, oid=None):
        return f"refs/heads/main {oid or self.head} refs/heads/main {'0' * 40}\n"

    def test_clean_head_and_multiple_refs_to_same_commit(self):
        self.assertEqual(
            local_ci.push_target(self.root, [self.update(), self.update()]),
            self.head,
        )

    def test_annotated_tag_resolves_to_checked_out_commit(self):
        self.git("tag", "-a", "v1", "-m", "release")
        tag = self.git("rev-parse", "v1")
        self.assertEqual(
            local_ci.push_target(self.root, [self.update(tag)]), self.head,
        )

    def test_empty_and_deletion_only_push_do_not_need_clean_tree(self):
        (self.root / "untracked").touch()
        self.assertIsNone(local_ci.push_target(self.root, []))
        self.assertIsNone(local_ci.push_target(
            self.root, [self.update("0" * 40)],
        ))

    def test_rejects_unstaged_staged_and_untracked_changes(self):
        path = self.root / "file.txt"
        path.write_text("modified\n")
        with self.assertRaisesRegex(ValueError, "clean checkout"):
            local_ci.push_target(self.root, [self.update()])
        self.git("add", "file.txt")
        with self.assertRaisesRegex(ValueError, "clean checkout"):
            local_ci.push_target(self.root, [self.update()])
        self.git("commit", "--quiet", "-m", "second")
        self.head = self.git("rev-parse", "HEAD")
        (self.root / "untracked").touch()
        with self.assertRaisesRegex(ValueError, "clean checkout"):
            local_ci.push_target(self.root, [self.update()])

    def test_rejects_other_tip_and_mixed_tip_push(self):
        old = self.head
        self.git("commit", "--quiet", "--allow-empty", "-m", "second")
        self.head = self.git("rev-parse", "HEAD")
        for updates in ([self.update(old)], [self.update(), self.update(old)]):
            with self.assertRaisesRegex(ValueError, "checked-out HEAD"):
                local_ci.push_target(self.root, updates)

    def test_rejects_changed_head_after_validation(self):
        self.git("commit", "--quiet", "--allow-empty", "-m", "second")
        with self.assertRaisesRegex(ValueError, "HEAD changed"):
            local_ci.assert_clean(self.root, self.head)

    def test_malformed_input_is_not_success(self):
        with self.assertRaisesRegex(ValueError, "four fields"):
            local_ci.push_target(self.root, ["bad input"])

    def test_hook_invokes_runner_and_propagates_failure(self):
        if os.name == "nt":
            shell = "sh"
        else:
            shell = "/bin/sh"
        scripts = self.root / ".github" / "scripts"
        scripts.mkdir(parents=True)
        (scripts / "local_ci.py").write_text(
            "import sys\n"
            "assert sys.argv[1:] == ['--pre-push']\n"
            "assert sys.stdin.read() == 'push updates\\n'\n"
            "raise SystemExit(17)\n",
        )
        result = subprocess.run(
            [shell, str(local_ci.ROOT / ".github" / "hooks" / "pre-push")],
            input="push updates\n", text=True, cwd=self.root,
        )
        self.assertEqual(result.returncode, 17)

    def test_real_git_push_is_blocked_by_hook_failure(self):
        scripts = self.root / ".github" / "scripts"
        scripts.mkdir(parents=True)
        (scripts / "local_ci.py").write_text(
            "import os\n"
            "from pathlib import Path\n"
            "import subprocess\n"
            "import tempfile\n"
            "assert 'GIT_DIR' not in os.environ\n"
            "assert 'GIT_WORK_TREE' not in os.environ\n"
            "assert 'GIT_INDEX_FILE' not in os.environ\n"
            "with tempfile.TemporaryDirectory() as directory:\n"
            "    subprocess.run(['git', 'init', '--quiet', directory], check=True)\n"
            "    assert Path(directory, '.git').is_dir()\n"
            "raise SystemExit(17)\n"
        )
        self.git(
            "config", "core.hooksPath", str(local_ci.ROOT / ".github" / "hooks"),
        )
        with tempfile.TemporaryDirectory() as remote:
            subprocess.run(
                ["git", "init", "--bare", "--quiet", remote], check=True,
            )
            result = subprocess.run(
                ["git", "push", remote, "HEAD:refs/heads/main"],
                cwd=self.root, capture_output=True, text=True,
            )
            self.assertNotEqual(result.returncode, 0)
            self.assertEqual(
                self.git("--git-dir", remote, "for-each-ref"), "",
            )
            (scripts / "local_ci.py").write_text("raise SystemExit(0)\n")
            subprocess.run(
                ["git", "push", remote, "HEAD:refs/heads/main"],
                cwd=self.root, check=True, capture_output=True, text=True,
            )
            self.assertEqual(
                self.git("--git-dir", remote, "rev-parse", "refs/heads/main"),
                self.head,
            )


class LocalCiTest(unittest.TestCase):
    def test_windows_command_wiring_and_failures(self):
        ci_process.run(
            ci_process.windows_command(
                local_ci.ROOT,
                local_ci.ROOT / ".github/scripts/test-ci-windows.ps1",
            ),
            cwd=local_ci.ROOT, timeout=60, cooperative=True,
        )

    def test_runs_python_suite_size_check_and_windows_bridge(self):
        commands = local_ci.gate_commands(local_ci.ROOT)
        self.assertIn("test_*.py", commands[0])
        self.assertTrue(commands[1][-1].endswith("check_file_lengths.py"))
        self.assertIn("ci", commands[2])
        self.assertEqual(commands[2][0], "powershell.exe")
        self.assertTrue(any("run-ci-windows.ps1" in arg for arg in commands[2]))

    def test_failed_gate_stops_remaining_commands(self):
        with (
            patch.object(local_ci.ci_process, "run") as run,
            contextlib.redirect_stdout(io.StringIO()),
        ):
            run.side_effect = subprocess.CalledProcessError(9, "gate")
            with self.assertRaises(subprocess.CalledProcessError):
                local_ci.run_gates(local_ci.ROOT)
            self.assertEqual(run.call_count, 1)
            self.assertEqual(run.call_args.kwargs["timeout"], 300)

    def test_every_stage_has_a_deadline(self):
        with (
            patch.object(local_ci.ci_process, "run") as run,
            contextlib.redirect_stdout(io.StringIO()),
        ):
            local_ci.run_gates(local_ci.ROOT)
            self.assertEqual(
                [call.kwargs["timeout"] for call in run.call_args_list],
                [300, 60, 2700],
            )
            self.assertTrue(run.call_args_list[-1].kwargs["cooperative"])

    def test_cancel_and_timeout_have_clear_exit_statuses(self):
        for failure, status, message in (
            (KeyboardInterrupt(), 130, "cancelled"),
            (subprocess.TimeoutExpired("gate", 3), 124, "timed out after 3s"),
        ):
            with (
                patch.object(local_ci, "run_gates", side_effect=failure),
                contextlib.redirect_stderr(io.StringIO()) as output,
            ):
                self.assertEqual(local_ci.main([]), status)
                self.assertIn(message, output.getvalue())
                self.assertNotIn("Traceback", output.getvalue())

    def test_main_reports_missing_tools_as_failure(self):
        with (
            patch.object(local_ci, "run_gates", side_effect=FileNotFoundError("tool")),
            contextlib.redirect_stderr(io.StringIO()) as output,
        ):
            self.assertEqual(local_ci.main([]), 1)
            self.assertIn("Local CI failed", output.getvalue())

    def test_pre_push_rechecks_checkout_after_gates(self):
        with (
            patch.object(local_ci, "push_target", return_value="head"),
            patch.object(local_ci, "run_gates") as gates,
            patch.object(local_ci, "assert_clean") as clean,
            contextlib.redirect_stdout(io.StringIO()),
        ):
            self.assertEqual(local_ci.main(["--pre-push"]), 0)
            gates.assert_called_once_with(local_ci.ROOT)
            clean.assert_called_once_with(local_ci.ROOT, "head")

    def test_no_updates_skips_gates(self):
        with (
            patch.object(local_ci, "push_target", return_value=None),
            patch.object(local_ci, "run_gates") as gates,
            contextlib.redirect_stdout(io.StringIO()),
        ):
            self.assertEqual(local_ci.main(["--pre-push"]), 0)
            gates.assert_not_called()

    def test_changes_during_gates_block_push(self):
        with (
            patch.object(local_ci, "push_target", return_value="head"),
            patch.object(local_ci, "run_gates"),
            patch.object(local_ci, "assert_clean", side_effect=ValueError("dirty")),
            contextlib.redirect_stderr(io.StringIO()) as error,
        ):
            self.assertEqual(local_ci.main(["--pre-push"]), 1)
            self.assertIn("dirty", error.getvalue())

    def test_workflow_and_bridge_share_windows_gates(self):
        root = local_ci.ROOT
        workflow = (root / ".github/workflows/ci.yml").read_text()
        triggers = workflow.split("on:\n", 1)[1].split("permissions:", 1)[0]
        self.assertIn("workflow_dispatch:", triggers)
        for trigger in ("pull_request:", "push:", "merge_group:"):
            self.assertNotIn(trigger, triggers)
        for group in ("application", "visual"):
            self.assertIn(f"ci-windows.ps1 -Group {group}", workflow)
        bridge = (root / ".github/scripts/flutter-win.ps1").read_text()
        self.assertIn('"ci" { & "$stage/.github/scripts/ci-windows.ps1" }', bridge)
        self.assertIn('test_*.py', workflow)
        self.assertIn("check_file_lengths.py", workflow)


if __name__ == "__main__":
    unittest.main()
