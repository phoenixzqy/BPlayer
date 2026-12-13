# CI and local validation

The [GitHub Actions CI workflow](../.github/workflows/ci.yml) runs on pull
requests into `main`, pushes to `main`, and merge queue checks. It can also be
run manually from the Actions tab. The release workflow remains separate and
manual.

CI runs source-size checks, Python tooling tests, and the Windows application
and visual gates. The Windows gates cover locked dependencies, formatting,
analysis, unit/contract/widget tests, user journeys, the production asset
boundary, native test-environment isolation, and visual regressions. Visual
differences from failed runs are available as workflow artifacts when produced.

Use the [Windows development cycle](../.github/skills/flutter-dev-cycle/SKILL.md)
to select change-scoped local checks before pushing. The local `verify` command
also covers native integration and a Windows build; CI does not run those gates.

## Remove the old local CI configuration

No Git hook is required. If you previously installed the repository's pre-push
hook, check the clone-local override:

```sh
git config --local --get core.hooksPath
```

If it prints `.github/hooks`, remove that override with
`git config --local --unset core.hooksPath`. If you replaced an earlier custom
path, restore that path instead. Leave unrelated hook settings intact. Linked
worktrees normally share this clone-local setting.

## Capture bookmark deletion failures locally

For focused native bookmark-error evidence, build `tool/bookmarks_fixture.dart`
with the explicit `demo` flavor and
`--dart-define=BPLAYER_BOOKMARK_DELETE_FAILURE=true`. Add
`--dart-define=BPLAYER_BOOKMARK_SCROLLED=true` to populate a long list, scroll
past the opening rows, and fail deletion of a visible lower row. The fixture
checks scrolling-viewport bounds to exclude cached rows clipped under the
pinned header; no visible enabled delete action is an explicit fixture error.
Use the [`flutter-screenshot`](../.github/skills/flutter-screenshot/SKILL.md) capture
procedure; this fixture and its capture mode are not production entry points.
