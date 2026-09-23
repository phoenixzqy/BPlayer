param(
    [ValidateSet("application", "visual", "all")]
    [string]$Group = "all"
)

$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest

function Invoke-CiCommand {
    param([string]$Executable, [string[]]$Arguments)
    Write-Host "==> $Executable $($Arguments -join ' ')"
    & $Executable @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "$Executable exited with code $LASTEXITCODE"
    }
}

$root = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
Push-Location -LiteralPath $root
try {
    $pin = Select-String -Path ".github/workflows/ci.yml" -Pattern '^\s+FLUTTER_VERSION: (\S+)$'
    if (@($pin).Count -ne 1) { throw "Expected one Flutter version pin in ci.yml." }
    $expectedVersion = $pin.Matches[0].Groups[1].Value
    $versionJson = & flutter --version --machine
    if ($LASTEXITCODE -ne 0) { throw "Could not read the Flutter version." }
    $actualVersion = ($versionJson | ConvertFrom-Json).flutterVersion
    if ($actualVersion -ne $expectedVersion) {
        throw "CI requires Flutter $expectedVersion; found $actualVersion. Select the pinned SDK before retrying."
    }

    Invoke-CiCommand flutter @("pub", "get", "--enforce-lockfile")
    if ($Group -in @("application", "all")) {
        Invoke-CiCommand dart @("format", "--output=none", "--set-exit-if-changed", "lib", "test", "integration_test", "test_driver", "tool")
        Invoke-CiCommand flutter @("analyze", "--no-pub")
        Invoke-CiCommand flutter @("test", "--no-pub", "--fail-fast", "--flavor", "demo", "--exclude-tags", "visual || journey")
        Invoke-CiCommand flutter @("test", "--no-pub", "--fail-fast", "--flavor", "demo", "--tags", "journey", "test/journeys", "--reporter", "expanded")
        Invoke-CiCommand flutter @("test", "--no-pub", "--fail-fast", "test/production_boundary_test.dart")
        & "$PSScriptRoot/test-native-environment.ps1"
    }
    if ($Group -in @("visual", "all")) {
        Invoke-CiCommand flutter @("test", "--no-pub", "--fail-fast", "--flavor", "demo", "--tags", "visual", "test/visual")
    }
} finally {
    Pop-Location
}
