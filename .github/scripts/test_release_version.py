import contextlib
import io
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import call, patch

import release_version


class ReleaseVersionTest(unittest.TestCase):
    def test_published_pubspec_version_increments_patch_and_build(self):
        self.assertEqual(
            release_version.allocate("0.7.4+11", ["bplayer-v0.7.4+11"]),
            "0.7.5+12",
        )

    def test_successive_releases_do_not_need_a_pubspec_edit(self):
        self.assertEqual(
            release_version.allocate("0.7.4+11", ["bplayer-v0.7.5+12"]),
            "0.7.6+13",
        )

    def test_orders_versions_numerically_and_tracks_build_independently(self):
        self.assertEqual(
            release_version.allocate(
                "0.7.4+11",
                ["bplayer-v0.7.9+20", "bplayer-v0.7.10+19", "bplayer-v0.6.0+30"],
            ),
            "0.7.11+31",
        )

    def test_pubspec_is_a_floor_for_new_minor_and_build(self):
        self.assertEqual(
            release_version.allocate("0.8.0+50", ["bplayer-v0.7.4+11"]),
            "0.8.0+50",
        )

    def test_new_minor_still_increases_installed_build_number(self):
        self.assertEqual(
            release_version.allocate("0.8.0+1", ["bplayer-v0.7.4+11"]),
            "0.8.0+12",
        )

    def test_first_release_uses_pubspec_floor(self):
        self.assertEqual(release_version.allocate("0.7.4+11", []), "0.7.4+11")
        self.assertEqual(release_version.allocate("0.1.0", []), "0.1.0+1")

    def test_ignores_unrelated_tags_and_accepts_legacy_buildless_versions(self):
        self.assertEqual(
            release_version.allocate("0.7.4+11", ["other-v9", "bplayer-v0.7.5"]),
            "0.7.6+11",
        )

    def test_malformed_versions_fail_explicitly(self):
        for version in ("", "0.7", "0.7.4-beta+11", "0.07.4+11", "0.7.4+abc"):
            with self.subTest(version=version), self.assertRaises(ValueError):
                release_version.allocate(version, [])
        with self.assertRaisesRegex(ValueError, "Unsupported"):
            release_version.allocate("0.7.4+11", ["bplayer-vnot-a-version"])

    def test_windows_version_resource_limits(self):
        for source, tags in (
            ("0.7.4+65536", []),
            ("0.7.4+11", ["bplayer-v0.7.65535+11"]),
            ("0.7.4+11", ["bplayer-v0.7.4+65535"]),
        ):
            with self.subTest(source=source, tags=tags), self.assertRaises(ValueError):
                release_version.allocate(source, tags)

    def test_publish_check_accepts_allocated_version(self):
        release_version.check_publish("0.7.5+12", ["bplayer-v0.7.4+11"])

    def test_publish_check_rejects_collisions_and_delayed_retries(self):
        for candidate in ("0.7.4+11", "0.7.3+12", "0.7.5+10", "0.7.4+12"):
            with self.subTest(candidate=candidate), self.assertRaises(ValueError):
                release_version.check_publish(candidate, ["bplayer-v0.7.4+11"])

    @patch("release_version.subprocess.run")
    def test_reads_all_pages_of_tags_and_releases_with_repository_token(self, run):
        run.side_effect = [
            subprocess.CompletedProcess([], 0, json.dumps([
                [{"name": "bplayer-v0.7.4+11"}],
                [{"name": "bplayer-v0.7.5+12"}],
            ])),
            subprocess.CompletedProcess([], 0, json.dumps([
                [{"tag_name": "bplayer-v0.7.6+13", "draft": True}],
                [],
            ])),
        ]
        tags = release_version.read_history("owner/repo", "test-token")
        self.assertEqual(
            tags,
            ["bplayer-v0.7.4+11", "bplayer-v0.7.5+12", "bplayer-v0.7.6+13"],
        )
        for call, endpoint in zip(run.call_args_list, ("tags", "releases")):
            self.assertEqual(
                call.args[0],
                ["gh", "api", "--paginate", "--slurp",
                 f"repos/owner/repo/{endpoint}?per_page=100"],
            )
            self.assertEqual(call.kwargs["env"]["GH_TOKEN"], "test-token")
            self.assertTrue(call.kwargs["check"])

    @patch("release_version.subprocess.run")
    def test_history_api_failure_is_not_empty_history(self, run):
        run.side_effect = subprocess.CalledProcessError(1, ["gh", "api"])
        with self.assertRaises(subprocess.CalledProcessError):
            release_version.read_history("owner/repo", "test-token")

    @patch("release_version.subprocess.run")
    def test_invalid_api_response_is_not_empty_history(self, run):
        for response in ('{"message":"error"}', '[{}]', '[[{}]]', '[[{"name":1}]]'):
            run.return_value = subprocess.CompletedProcess([], 0, response)
            with self.subTest(response=response), self.assertRaises(ValueError):
                release_version.read_history("owner/repo", "test-token")

    @patch.dict(os.environ, {
        "GITHUB_REF": "refs/heads/main",
        "RELEASE_DEFAULT_BRANCH": "main",
        "GITHUB_REPOSITORY": "owner/private",
        "PAGES_REPOSITORY": "owner/public",
        "GH_TOKEN": "private-token",
        "PAGES_TOKEN": "public-token",
    })
    @patch("release_version.read_history")
    def test_cli_combines_both_repositories_and_writes_consistent_outputs(self, read):
        read.side_effect = [["bplayer-v0.7.4+11"], ["bplayer-v0.7.8+20"]]
        with tempfile.TemporaryDirectory() as directory:
            pubspec = Path(directory) / "pubspec.yaml"
            output = Path(directory) / "output"
            pubspec.write_text("name: bplayer\nversion: 0.7.4+11\n")
            with patch.dict(os.environ, {"GITHUB_OUTPUT": str(output)}):
                with contextlib.redirect_stdout(io.StringIO()):
                    result = release_version.main(["--pubspec", str(pubspec)])
            self.assertEqual(result, 0)
            self.assertEqual(
                output.read_text(),
                "version=0.7.9+21\ntag=bplayer-v0.7.9+21\n"
                "build_name=0.7.9\nbuild_number=21\n",
            )
        self.assertEqual(
            read.call_args_list,
            [call("owner/private", "private-token"), call("owner/public", "public-token")],
        )

    @patch.dict(os.environ, {
        "GITHUB_REF": "refs/heads/main",
        "RELEASE_DEFAULT_BRANCH": "main",
        "GITHUB_REPOSITORY": "owner/private",
        "PAGES_REPOSITORY": "owner/public",
        "GH_TOKEN": "private-token",
        "PAGES_TOKEN": "public-token",
    })
    @patch("release_version.read_history")
    def test_public_history_failure_writes_no_allocation(self, read):
        read.side_effect = [
            ["bplayer-v0.7.4+11"],
            subprocess.CalledProcessError(1, ["gh", "api"]),
        ]
        with tempfile.TemporaryDirectory() as directory:
            output = Path(directory) / "output"
            with patch.dict(os.environ, {"GITHUB_OUTPUT": str(output)}):
                with contextlib.redirect_stderr(io.StringIO()):
                    self.assertEqual(release_version.main([]), 1)
            self.assertFalse(output.exists())

    @patch.dict(os.environ, {
        "GITHUB_REF": "refs/heads/main",
        "RELEASE_DEFAULT_BRANCH": "main",
        "GITHUB_REPOSITORY": "owner/private",
        "PAGES_REPOSITORY": "owner/public",
        "GH_TOKEN": "private-token",
        "PAGES_TOKEN": "public-token",
    })
    @patch("release_version.read_history")
    def test_publish_cli_rechecks_public_history_without_reading_pubspec(self, read):
        read.side_effect = [["bplayer-v0.7.4+11"], ["bplayer-v0.7.5+12"]]
        with contextlib.redirect_stderr(io.StringIO()):
            self.assertEqual(
                release_version.main([
                    "--check-publish", "0.7.5+12", "--pubspec", "/does-not-exist",
                ]),
                1,
            )

    @patch.dict(os.environ, {"GITHUB_REF": "refs/heads/release-default", "RELEASE_DEFAULT_BRANCH": "release-default", "GITHUB_REPOSITORY": "owner/private", "PAGES_REPOSITORY": "owner/public", "GH_TOKEN": "fixture", "PAGES_TOKEN": "fixture"})
    @patch("release_version.read_history", return_value=[])
    def test_remote_default_branch_can_differ_from_main(self, read):
        with contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(release_version.main([]), 0)
        self.assertEqual(read.call_count, 2)

    @patch.dict(os.environ, {"GITHUB_REF": "refs/heads/feature", "RELEASE_DEFAULT_BRANCH": "main"})
    @patch("release_version.read_history")
    def test_non_main_ref_fails_before_network(self, read):
        with contextlib.redirect_stderr(io.StringIO()):
            self.assertEqual(release_version.main([]), 1)
        read.assert_not_called()


class ReleaseWorkflowTest(unittest.TestCase):
    def test_mac_runners_require_explicit_opt_in(self):
        workflow = (Path(__file__).parents[1] / "workflows/release.yml").read_text()
        self.assertRegex(workflow, r"      build_apple:\n(?:        .*\n)*        type: boolean\n        default: false")
        self.assertEqual(workflow.count("runs-on: macos-"), 2)
        for job in ("ios", "macos"):
            self.assertIn(f"  {job}:\n    if: inputs.build_apple\n", workflow)
        self.assertEqual(workflow.count("if: inputs.build_apple"), 2)

    def test_all_five_packages_embed_allocated_name_and_number(self):
        workflow = (Path(__file__).parents[1] / "workflows/release.yml").read_text()
        for platform in ("apk", "appbundle", "ios", "macos", "windows"):
            command = next(
                line.strip() for line in workflow.splitlines()
                if f"flutter build {platform} " in line
            )
            prefix = "$env:" if platform == "windows" else "$"
            self.assertIn(f'--build-name "{prefix}BUILD_NAME"', command)
            self.assertIn(f'--build-number "{prefix}BUILD_NUMBER"', command)
            name = "${" + prefix[1:] + "BUILD_NAME}"
            number = "${" + prefix[1:] + "BUILD_NUMBER}"
            self.assertIn(f'--dart-define="BPLAYER_DIAGNOSTIC_BUILD={name}+{number}"', command)
        self.assertEqual(
            workflow.count("BUILD_NAME: ${{ needs.prepare.outputs.build_name }}"), 4,
        )
        self.assertEqual(
            workflow.count("BUILD_NUMBER: ${{ needs.prepare.outputs.build_number }}"), 4,
        )
        self.assertIn("build_name: ${{ steps.release.outputs.build_name }}", workflow)
        self.assertIn("build_number: ${{ steps.release.outputs.build_number }}", workflow)

    def test_workflow_checks_all_packages_and_never_publishes(self):
        workflow = (Path(__file__).parents[1] / "workflows/release.yml").read_text()
        self.assertIn("name: BPlayer Release Build\n", workflow)
        self.assertEqual(workflow.count("release_artifacts.py check"), 4)
        self.assertEqual(workflow.count("uses: actions/upload-artifact@"), 4)
        for forbidden in ("  publish:", "gh release", "permission-contents: write", "contents: write"):
            self.assertNotIn(forbidden, workflow)
        self.assertIn("python3 -m unittest discover -s .github/scripts", workflow)


if __name__ == "__main__":
    unittest.main()
