from pathlib import Path
import contextlib
import io
import tempfile
import unittest
from unittest.mock import patch

import check_file_lengths


class FileLengthCheckTest(unittest.TestCase):
    def test_counts_physical_lines_with_or_without_final_newline(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "sample.dart"
            path.write_bytes(b"one\ntwo\n")
            self.assertEqual(check_file_lengths.count_lines(path), 2)
            path.write_bytes(b"one\ntwo")
            self.assertEqual(check_file_lengths.count_lines(path), 2)

    def test_rejects_new_oversized_authored_file(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            path = root / "large.dart"
            path.write_text("line\n" * 801)
            with patch.object(check_file_lengths, "LEGACY_LIMITS", {}):
                violations = check_file_lengths.check_files(root, ["large.dart"])
            self.assertEqual(len(violations), 1)
            self.assertIn(
                "exceeds the 800-line default limit",
                violations[0].message,
            )

    def test_path_groups_override_default_limit(self):
        self.assertEqual(
            check_file_lengths.limit_for("integration_test/live/probe.dart"),
            ("A", 1600),
        )
        self.assertEqual(
            check_file_lengths.limit_for("test/artwork_test.dart"),
            ("A", 1600),
        )
        self.assertEqual(
            check_file_lengths.limit_for("test/journeys/app_journeys_test.dart"),
            ("A", 1600),
        )
        self.assertEqual(
            check_file_lengths.limit_for("lib/core/models.dart"),
            ("B", 400),
        )
        self.assertEqual(
            check_file_lengths.limit_for("lib/features/player/view.dart"),
            ("default", 800),
        )
        self.assertEqual(
            check_file_lengths.limit_for(".github/scripts/nested/tool.py"),
            ("default", 800),
        )

    def test_overlapping_path_groups_are_rejected(self):
        groups = (
            check_file_lengths.LimitGroup("A", 1600, ("lib/**/*.dart",)),
            check_file_lengths.LimitGroup("B", 400, ("lib/core/*.dart",)),
        )
        with (
            patch.object(check_file_lengths, "LIMIT_GROUPS", groups),
            self.assertRaisesRegex(ValueError, "multiple file-length groups"),
        ):
            check_file_lengths.limit_for("lib/core/models.dart")

    def test_legacy_file_cannot_grow_beyond_frozen_baseline(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            path = root / "legacy.py"
            path.write_text("line\n" * 902)
            with patch.object(
                check_file_lengths,
                "LEGACY_LIMITS",
                {"legacy.py": 901},
            ):
                violations = check_file_lengths.check_files(root, ["legacy.py"])
            self.assertEqual(len(violations), 1)
            self.assertIn("frozen legacy baseline of 901", violations[0].message)

    def test_resolved_legacy_entry_must_be_removed(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            path = root / "legacy.py"
            path.write_text("line\n" * 800)
            with patch.object(
                check_file_lengths,
                "LEGACY_LIMITS",
                {"legacy.py": 901},
            ):
                violations = check_file_lengths.check_files(root, ["legacy.py"])
            self.assertEqual(len(violations), 1)
            self.assertIn("obsolete LEGACY_LIMITS entry", violations[0].message)

    def test_non_source_data_is_not_line_limited(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            path = root / "large.json"
            path.write_text("line\n" * 2000)
            with patch.object(check_file_lengths, "LEGACY_LIMITS", {}):
                violations = check_file_lengths.check_files(root, ["large.json"])
            self.assertEqual(violations, [])

    def test_generated_source_is_not_line_limited(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            path = root / "ios/Runner/GeneratedPluginRegistrant.h"
            path.parent.mkdir(parents=True)
            path.write_text("line\n" * 2000)
            with patch.object(check_file_lengths, "LEGACY_LIMITS", {}):
                violations = check_file_lengths.check_files(
                    root,
                    ["ios/Runner/GeneratedPluginRegistrant.h"],
                )
            self.assertEqual(violations, [])

    @patch.dict("os.environ", {"GITHUB_ACTIONS": "true"})
    def test_github_annotation_escapes_path_and_message(self):
        output = io.StringIO()
        violation = check_file_lengths.Violation(
            "lib/bad,\nname:100%.dart",
            801,
            "too long\r\n::warning::100%",
        )
        with contextlib.redirect_stdout(output):
            check_file_lengths.emit_violation(violation)
        self.assertEqual(
            output.getvalue(),
            "::error file=lib/bad%2C%0Aname%3A100%25.dart::"
            "too long%0D%0A::warning::100%25\n",
        )


if __name__ == "__main__":
    unittest.main()
