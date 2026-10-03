# Temporary local CI

Hosted CI is temporarily paused to stay within GitHub Free's Actions allowance.
The CI workflow and all its gates are retained, with only a manual trigger.
The repository's CI workflow is also disabled in GitHub until explicitly
re-enabled. Release remains enabled and manual; its hosted builds still consume
Actions minutes and cannot run once the account's allowance is exhausted.
This arrangement avoids additional hosted CI usage, not release usage.

## Install the pre-push hook

Run from the checkout in WSL or Git for Windows:

```sh
git config --show-origin --get core.hooksPath
git config --local core.hooksPath .github/hooks
```

The first command may return no value. If a hooks path or an existing
`.git/hooks/pre-push` is already in use, integrate it rather than overwrite its
configuration. The setting is local, not installed automatically by cloning;
every developer/agent checkout must install it. Linked worktrees normally share
this local Git setting. The hook requires Python 3.10+ and Windows Flutter at the
version pinned in `.github/workflows/ci.yml`. Use the
[Windows development setup](../.github/skills/flutter-dev-cycle/SKILL.md)
for prerequisites and the isolated Windows workspace.

The full suite runs once per push, not once per commit:

- Python tooling tests, including the file-length policy, and source-size limits.
- Lockfile-enforced dependencies, Dart formatting, and Flutter analysis.
- Unit, contract, and widget tests.
- Compact and desktop user journeys.
- Production asset boundary and native test-environment isolation.
- Windows visual regression against committed baselines.

Application and visual commands are shared with the preserved hosted workflow
in `.github/scripts/ci-windows.ps1`. This is the CI suite, not the broader
`flutter-win.sh verify` cycle: it does not add native integration or release
builds that CI did not run.

Push from a clean checkout of the commit being pushed. Staged, unstaged, and
non-ignored untracked changes block the push so the hook cannot validate a
different working tree. Push other branch tips separately after checking them
out. Annotated/lightweight tags pointing at HEAD are supported; empty and
deletion-only pushes need no tests. Avoid editing the checkout or running
another Windows validation command during validation.

Any failed gate blocks the push. Flutter test commands stop after the first
failure instead of continuing into cascading failures. Fix it and retry; there
is no cached pass.

The local runner limits tooling tests to 5 minutes, source-size checks to
1 minute, and the complete Windows CI stage (including staging/setup) to
45 minutes. Timeout exits with status 124; Ctrl+C or termination exits with
status 130 and a cancellation message, not a Python traceback.
The hook clears Git's repository-local environment before invoking the runner,
so nested test repositories cannot inherit the checkout's Git metadata.
PowerShell supervisors and workers run without terminal windows, including
the process-cancellation fixtures. The runner owns its subprocesses: POSIX stages run in separate process groups,
and Windows CI runs in a kill-on-close Windows Job Object. A private control
pipe stops the Windows job when the parent cancels or disappears, including
across WSL interop. Native tools receive closed stdin rather than the control
pipe. Cleanup never targets other processes by executable name.

Visual difference files stay in the isolated Windows workspace under
`test/visual/**/failures/`; locate it with `.github/scripts/flutter-win.sh path`.
No artifacts are uploaded by the local hook.

For focused native bookmark-error evidence, build `tool/bookmarks_fixture.dart`
with the explicit `demo` flavor and
`--dart-define=BPLAYER_BOOKMARK_DELETE_FAILURE=true`. Add
`--dart-define=BPLAYER_BOOKMARK_SCROLLED=true` to populate a long list, scroll
past the opening rows, and fail deletion of a visible lower row. The fixture
checks scrolling-viewport bounds to exclude cached rows clipped under the
pinned header; no visible enabled delete action is an explicit fixture error.
Use the [`flutter-screenshot`](../.github/skills/flutter-screenshot/SKILL.md) capture
procedure; this fixture and its capture mode are not production entry points.

For explicit validation while developing (including uncommitted changes):

```sh
python3 .github/scripts/local_ci.py
```

Use `python` on Windows if that is the installed command. Continue to use
change-scoped checks in the inner loop; the complete suite is the push gate.
Local hooks are a convenience, not server enforcement: Git's `--no-verify`,
unconfigured clones, web edits, and server-side merges can bypass them. A local
pass also does not validate a later server-generated merge commit.

## Restore hosted CI

When hosted usage is acceptable again:

1. Re-enable the preserved workflow:
   `gh workflow enable ci.yml --repo phoenixzqy/BPlayer`.
   Its manual trigger can then be used, consuming the usual Actions allowance.
2. For automatic checks, restore these triggers alongside `workflow_dispatch`
   in `.github/workflows/ci.yml`:

   ```yaml
   pull_request:
     branches: [main]
   push:
     branches: [main]
   merge_group:
     types: [checks_requested]
   ```

3. Restore any required hosted status checks if they were separately changed.
   This temporary setup does not change repository rules or branch protection.
4. Keep the local hook, or remove this checkout's override with
   `git config --local --unset core.hooksPath` if it was installed as above.
   Restore a previous hooks-path value instead when applicable.

Longer term, a dedicated self-hosted runner can keep automated PR checks without
GitHub-hosted compute charges, at the cost of machine maintenance and securely
isolating workflow code. An always-on privileged developer machine is not an
appropriate runner for untrusted contributions.
