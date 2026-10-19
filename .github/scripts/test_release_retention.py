import contextlib
import io
import json
import os
from pathlib import Path
import subprocess
import unittest
from unittest.mock import call, patch

import release_retention


CURRENT = "bplayer-v0.7.6+13"
OLD = "bplayer-v0.7.5+12"


def listing(pages):
    return subprocess.CompletedProcess([], 0, json.dumps(pages))


def release(tag, *, draft=False):
    return {"tag_name": tag, "draft": draft}


class ReleaseRetentionTest(unittest.TestCase):
    @patch("release_retention.subprocess.run")
    def test_deletes_all_old_builds_across_pages_and_keeps_the_published_tag(self, run):
        # Deliberately place the retained release after old entries: API order
        # must not decide which build remains available to the manifest.
        older = [f"bplayer-v0.6.{number}+{number}" for number in range(105)]
        run.side_effect = [
            listing([
                [release(tag) for tag in older[:100]],
                [release(tag) for tag in older[100:]] + [release(CURRENT)],
            ]),
            *[subprocess.CompletedProcess([], 0) for _ in older],
        ]
        release_retention.prune_releases("owner/private", "private-token", CURRENT)
        self.assertEqual(run.call_count, 106)
        self.assertEqual(run.call_args_list[0].args[0], [
            "gh", "api", "--paginate", "--slurp",
            "repos/owner/private/releases?per_page=100",
        ])
        self.assertEqual(
            [entry.args[0] for entry in run.call_args_list[1:]],
            [["gh", "release", "delete", tag, "--repo", "owner/private",
              "--cleanup-tag", "--yes"] for tag in sorted(older)],
        )
        for entry in run.call_args_list:
            self.assertEqual(entry.kwargs["env"]["GH_TOKEN"], "private-token")
            self.assertTrue(entry.kwargs["check"])

    @patch("release_retention.subprocess.run")
    def test_preserves_unrelated_releases_and_drafts(self, run):
        run.return_value = listing([[
            release(CURRENT), release("other-v1"),
            release("bplayer-v0.7.7+14", draft=True),
        ]])
        release_retention.prune_releases("owner/public", "token", CURRENT)
        self.assertEqual(run.call_count, 1)

    @patch("release_retention.subprocess.run")
    def test_missing_or_draft_current_release_prevents_deletion(self, run):
        for current in ([], [release(CURRENT, draft=True)]):
            with self.subTest(current=current):
                run.reset_mock()
                run.return_value = listing([[release(OLD), *current]])
                with self.assertRaisesRegex(ValueError, "not a published release"):
                    release_retention.prune_releases("owner/repo", "token", CURRENT)
                self.assertEqual(run.call_count, 1)

    @patch("release_retention.subprocess.run")
    def test_invalid_listing_prevents_any_deletion(self, run):
        for pages in (
            {"message": "error"}, [{}], [[{}]],
            [[release(CURRENT), release(OLD)], [{"tag_name": 1, "draft": False}]],
            [[release(CURRENT), {"tag_name": OLD, "draft": "false"}]],
        ):
            with self.subTest(pages=pages):
                run.reset_mock()
                run.return_value = listing(pages)
                with self.assertRaises(ValueError):
                    release_retention.prune_releases("owner/repo", "token", CURRENT)
                self.assertEqual(run.call_count, 1)

    @patch("release_retention.subprocess.run")
    def test_lookup_failure_prevents_deletion(self, run):
        run.side_effect = subprocess.CalledProcessError(1, ["gh", "api"])
        with self.assertRaises(subprocess.CalledProcessError):
            release_retention.prune_releases("owner/repo", "token", CURRENT)
        self.assertEqual(run.call_count, 1)

    @patch("release_retention.subprocess.run")
    def test_deletion_failure_stops_cleanup(self, run):
        run.side_effect = [
            listing([[release(OLD), release("bplayer-v0.7.4+11"), release(CURRENT)]]),
            subprocess.CalledProcessError(1, ["gh", "release", "delete"]),
        ]
        with self.assertRaises(subprocess.CalledProcessError):
            release_retention.prune_releases("owner/repo", "token", CURRENT)
        self.assertEqual(run.call_count, 2)

    @patch("release_retention.subprocess.run")
    def test_unrelated_retained_tag_fails_before_network(self, run):
        with self.assertRaises(ValueError):
            release_retention.prune_releases("owner/repo", "token", "other-v1")
        run.assert_not_called()

    @patch.dict(os.environ, {
        "GITHUB_REPOSITORY": "owner/private", "PRIVATE_TOKEN": "private-token",
        "PAGES_REPOSITORY": "owner/public", "PAGES_TOKEN": "public-token",
        "TAG": CURRENT,
    })
    @patch("release_retention.prune_releases")
    def test_cli_cleans_both_repositories_with_their_own_tokens(self, prune):
        self.assertEqual(release_retention.main(), 0)
        self.assertEqual(prune.call_args_list, [
            call("owner/private", "private-token", CURRENT),
            call("owner/public", "public-token", CURRENT),
        ])

    @patch.dict(os.environ, {
        "GITHUB_REPOSITORY": "owner/private", "PRIVATE_TOKEN": "private-token",
        "PAGES_REPOSITORY": "owner/public", "PAGES_TOKEN": "public-token",
        "TAG": CURRENT,
    })
    @patch("release_retention.prune_releases", side_effect=ValueError("lookup failed"))
    def test_cli_reports_cleanup_failure(self, prune):
        with contextlib.redirect_stderr(io.StringIO()) as errors:
            self.assertEqual(release_retention.main(), 1)
        self.assertIn("Release retention failed: lookup failed", errors.getvalue())
        self.assertEqual(prune.call_count, 1)


class ReleaseRetentionWorkflowTest(unittest.TestCase):
    def test_cleanup_runs_after_publication_with_the_published_tag(self):
        workflow = (Path(__file__).parents[1] / "workflows/release.yml").read_text()
        cleanup = workflow[workflow.index("      - name: Retain "):]
        self.assertIn("TAG: ${{ needs.prepare.outputs.tag }}", cleanup)
        self.assertIn("release_retention.py", cleanup)
        self.assertLess(
            workflow.index("git -C pages-site push origin HEAD:main"),
            workflow.index("release_retention.py"),
        )


if __name__ == "__main__":
    unittest.main()
