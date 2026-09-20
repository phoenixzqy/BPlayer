param(
    [ValidateSet("doctor", "bootstrap", "format", "analyze", "test", "integration", "decode", "frames", "build", "profile", "verify", "path")]
    [string]$Action = "verify",
    [string]$SourceRoot = (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent)
)

$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest

function Invoke-Checked {
    param(
        [string]$Executable,
        [string[]]$Arguments
    )
    & $Executable @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "$Executable exited with code $LASTEXITCODE"
    }
}

$SourceRoot = (Get-Item -LiteralPath $SourceRoot).FullName.TrimEnd("\")
$hasher = [System.Security.Cryptography.SHA256]::Create()
try {
    $identity = [BitConverter]::ToString(
        $hasher.ComputeHash([Text.Encoding]::UTF8.GetBytes($SourceRoot))
    ).Replace("-", "").Substring(0, 12).ToLowerInvariant()
} finally {
    $hasher.Dispose()
}
$workspace = Join-Path $env:LOCALAPPDATA "BPlayerBuilds\$identity"
$stage = Join-Path $workspace "source"
if ($Action -eq "path") {
    Write-Output $stage
    exit 0
}

$scopedFlutter = Join-Path $env:LOCALAPPDATA "BPlayerToolchain\flutter\bin\flutter.bat"
if ($env:BPLAYER_FLUTTER_ROOT) {
    $flutter = Join-Path $env:BPLAYER_FLUTTER_ROOT "bin\flutter.bat"
} elseif (Get-Command flutter -ErrorAction SilentlyContinue) {
    $flutter = (Get-Command flutter).Source
} elseif (Test-Path -LiteralPath $scopedFlutter) {
    $flutter = $scopedFlutter
} else {
    throw "Windows Flutter is missing. Set BPLAYER_FLUTTER_ROOT or follow https://docs.flutter.dev/platform-integration/windows/setup"
}
if (-not (Test-Path -LiteralPath $flutter)) {
    throw "Flutter executable not found: $flutter"
}
$flutterBin = Split-Path $flutter -Parent
$dart = Join-Path $flutterBin "dart.bat"
$env:PATH = "$flutterBin;$env:PATH"

New-Item -ItemType Directory -Force -Path $stage | Out-Null
Set-Location -LiteralPath $stage
if ($Action -eq "doctor") {
    Invoke-Checked $flutter @("doctor", "-v")
    exit 0
}
if (-not (Test-Path -LiteralPath (Join-Path $SourceRoot "pubspec.yaml"))) {
    throw "No pubspec.yaml exists in $SourceRoot. Scaffold the application first."
}

# Native CMake and Dart caches must never share the Linux checkout's caches.
$manifest = Join-Path $workspace "source-files.json"
$excluded = @(".git", ".dart_tool", ".tools", ".scratch", ".fvm", "build", ".idea", ".vscode", ".symlinks", "ephemeral", "Pods", ".plugin_symlinks")
$pending = [Collections.Generic.Queue[string]]::new()
$pending.Enqueue($SourceRoot)
$files = [Collections.Generic.List[string]]::new()
while ($pending.Count -gt 0) {
    $directory = $pending.Dequeue()
    foreach ($entry in Get-ChildItem -LiteralPath $directory -Force) {
        if (($entry.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
            continue
        }
        if ($entry.PSIsContainer) {
            if ($entry.Name -notin $excluded) { $pending.Enqueue($entry.FullName) }
            continue
        }
        if ($entry.Name -in @(".flutter-plugins", ".flutter-plugins-dependencies")) { continue }
        $relative = $entry.FullName.Substring($SourceRoot.Length + 1)
        $files.Add($relative)
        $target = Join-Path $stage $relative
        $copy = -not (Test-Path -LiteralPath $target)
        if (-not $copy) {
            $copy = (Get-FileHash -LiteralPath $entry.FullName).Hash -ne (Get-FileHash -LiteralPath $target).Hash
        }
        if ($copy) {
            New-Item -ItemType Directory -Force -Path (Split-Path $target -Parent) | Out-Null
            Copy-Item -LiteralPath $entry.FullName -Destination $target -Force
        }
    }
}
if (Test-Path -LiteralPath $manifest) {
    $previous = Get-Content -LiteralPath $manifest -Raw | ConvertFrom-Json
    foreach ($relative in $previous) {
        $target = [IO.Path]::GetFullPath((Join-Path $stage $relative))
        if (-not $target.StartsWith("$stage\", [StringComparison]::OrdinalIgnoreCase)) {
            throw "Invalid staging manifest path: $relative"
        }
        if ($relative -notin $files -and (Test-Path -LiteralPath $target -PathType Leaf)) {
            Remove-Item -LiteralPath $target
        }
    }
}
ConvertTo-Json -InputObject @($files.ToArray()) | Set-Content -LiteralPath $manifest
Write-Output "Windows build workspace: $stage"

function Invoke-Format {
    $directories = @("lib", "test", "test_driver", "integration_test", "tool") | Where-Object { Test-Path $_ }
    Invoke-Checked $dart (@("format", "--output=none", "--set-exit-if-changed") + $directories)
}
function Invoke-Integration {
    $tests = @(Get-ChildItem "integration_test" -Filter "*_test.dart" -File -Recurse -ErrorAction SilentlyContinue)
    if ($tests.Count -eq 0) { throw "No Windows integration tests exist." }
    Invoke-Checked $flutter @("test", "integration_test", "-d", "windows")
}

Invoke-Checked $flutter @("pub", "get", "--enforce-lockfile")
switch ($Action) {
    "bootstrap" { }
    "format" { Invoke-Format }
    "analyze" { Invoke-Checked $flutter @("analyze") }
    "test" { Invoke-Checked $flutter @("test") }
    "integration" { Invoke-Integration }
    "decode" { Invoke-Checked $flutter @("test", "integration_test/native_decode_test.dart", "-d", "windows") }
    "frames" { Invoke-Checked $flutter @("drive", "--profile", "-d", "windows", "--driver=test_driver/integration_driver.dart", "--target=integration_test/native_rendering_test.dart") }
    "build" { Invoke-Checked $flutter @("build", "windows", "--release") }
    "profile" { Invoke-Checked $flutter @("build", "windows", "--profile") }
    "verify" {
        Invoke-Format
        Invoke-Checked $flutter @("analyze")
        Invoke-Checked $flutter @("test")
        Invoke-Integration
        Invoke-Checked $flutter @("build", "windows", "--release")
    }
}
