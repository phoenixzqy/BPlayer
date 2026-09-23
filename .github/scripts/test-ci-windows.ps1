$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest

# Test command wiring and failure propagation without running Flutter/UI flows.
$global:bplayerCiTestCalls = [Collections.Generic.List[string]]::new()
$global:bplayerCiTestFailAt = ""
$global:bplayerCiTestVersion = (
    Select-String -Path "$PSScriptRoot/../workflows/ci.yml" -Pattern '^\s+FLUTTER_VERSION: (\S+)$'
).Matches[0].Groups[1].Value
$expectedVersion = $global:bplayerCiTestVersion

function flutter {
    $command = "flutter " + ($args -join " ")
    $global:bplayerCiTestCalls.Add($command)
    $global:LASTEXITCODE = 0
    if ($command -eq $global:bplayerCiTestFailAt) {
        $global:LASTEXITCODE = 23
    } elseif ($args[0] -eq "--version") {
        '{"flutterVersion":"' + $global:bplayerCiTestVersion + '"}'
    }
}

function dart {
    $command = "dart " + ($args -join " ")
    $global:bplayerCiTestCalls.Add($command)
    $global:LASTEXITCODE = 0
    if ($command -eq $global:bplayerCiTestFailAt) { $global:LASTEXITCODE = 23 }
}

$common = @(
    "flutter --version --machine",
    "flutter pub get --enforce-lockfile"
)
$application = @(
    "dart format --output=none --set-exit-if-changed lib test integration_test test_driver tool",
    "flutter analyze --no-pub",
    "flutter test --no-pub --fail-fast --flavor demo --exclude-tags visual || journey",
    "flutter test --no-pub --fail-fast --flavor demo --tags journey test/journeys --reporter expanded",
    "flutter test --no-pub --fail-fast test/production_boundary_test.dart"
)
$visual = @("flutter test --no-pub --fail-fast --flavor demo --tags visual test/visual")
foreach ($group in @("application", "visual", "all")) {
    $global:bplayerCiTestCalls.Clear()
    & "$PSScriptRoot/ci-windows.ps1" -Group $group
    $expected = @($common)
    if ($group -ne "visual") { $expected += $application }
    if ($group -ne "application") { $expected += $visual }
    if (($global:bplayerCiTestCalls -join "`n") -ne ($expected -join "`n")) {
        throw "Incorrect $group CI gate sequence: $($global:bplayerCiTestCalls -join '; ')"
    }
}

foreach ($failure in ($common + $application + $visual)) {
    $global:bplayerCiTestCalls.Clear()
    $global:bplayerCiTestFailAt = $failure
    $failed = $false
    try {
        & "$PSScriptRoot/ci-windows.ps1"
    } catch {
        if ($_.Exception.Message -notmatch "exited with code 23|Could not read the Flutter version") { throw }
        $failed = $true
    }
    if (-not $failed -or $global:bplayerCiTestCalls[$global:bplayerCiTestCalls.Count - 1] -ne $failure) {
        throw "CI did not stop at failing command: $failure"
    }
}

$global:bplayerCiTestFailAt = ""
$global:bplayerCiTestVersion = "incorrect-version"
$global:bplayerCiTestCalls.Clear()
$failed = $false
try {
    & "$PSScriptRoot/ci-windows.ps1"
} catch {
    if ($_.Exception.Message -notlike "CI requires Flutter $expectedVersion;*") { throw }
    $failed = $true
}
if (-not $failed -or $global:bplayerCiTestCalls.Count -ne 1) {
    throw "The wrong Flutter SDK was not rejected before running gates."
}
Write-Output "Shared CI gate selection, SDK pin and fail-fast behavior passed."
