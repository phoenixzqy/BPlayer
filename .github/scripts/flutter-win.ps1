param(
    [ValidateSet("doctor", "bootstrap", "format", "analyze", "test", "build", "verify")]
    [string]$Action = "verify"
)

$ErrorActionPreference = "Stop"

function Invoke-Checked {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Executable,
        [Parameter(ValueFromRemainingArguments = $true)]
        [string[]]$Arguments
    )

    & $Executable @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "$Executable exited with code $LASTEXITCODE"
    }
}
if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) {
    throw "Flutter is not available on the Windows PATH. Follow https://docs.flutter.dev/platform-integration/windows/setup"
}

if ($Action -eq "doctor") {
    Invoke-Checked flutter doctor -v
    exit 0
}

if (-not (Test-Path "pubspec.yaml")) {
    throw "Run this command from the BPlayer repository root after the Flutter application has been generated."
}

function Invoke-Bootstrap {
    Invoke-Checked flutter pub get
}

function Invoke-Format {
    Invoke-Checked dart format --output=none --set-exit-if-changed .
}

function Invoke-Analyze {
    Invoke-Checked flutter analyze
}

function Invoke-Tests {
    Invoke-Checked flutter test

    if ((Test-Path "integration_test") -and
        (Get-ChildItem "integration_test" -Filter "*_test.dart" -File -ErrorAction SilentlyContinue)) {
        Invoke-Checked flutter test integration_test -d windows
    }
}

function Invoke-Build {
    Invoke-Checked flutter build windows
}

switch ($Action) {
    "bootstrap" { Invoke-Bootstrap }
    "format" { Invoke-Format }
    "analyze" { Invoke-Bootstrap; Invoke-Analyze }
    "test" { Invoke-Bootstrap; Invoke-Tests }
    "build" { Invoke-Bootstrap; Invoke-Build }
    "verify" {
        Invoke-Bootstrap
        Invoke-Format
        Invoke-Analyze
        Invoke-Tests
        Invoke-Build
    }
}
