param(
    [Parameter(Mandatory = $true)][string]$ReleaseDirectory,
    [Parameter(Mandatory = $true)][string]$OutputPath,
    [ValidateSet("production", "demo")][string]$BundleKind = "production"
)

$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest
$source = (Get-Item -LiteralPath $ReleaseDirectory).FullName
if (-not [IO.Path]::IsPathRooted($OutputPath) -or
    [IO.Path]::GetExtension($OutputPath) -ne ".zip") {
    throw "OutputPath must be an absolute .zip path outside the checkout."
}
$output = [IO.Path]::GetFullPath($OutputPath)
$repository = (Get-Item -LiteralPath (Join-Path $PSScriptRoot "..\..")).FullName
foreach ($root in @($source, $repository)) {
    if ($output.StartsWith("$root\", [StringComparison]::OrdinalIgnoreCase)) {
        throw "Do not put release artifacts inside the checkout or release directory."
    }
}
if ((Test-Path -LiteralPath $output) -or (Test-Path -LiteralPath "$output.sha256")) {
    throw "Refusing to overwrite an existing release."
}
$executables = @(Get-ChildItem -LiteralPath $source -Filter *.exe -File)
if ($executables.Count -ne 1) { throw "Expected exactly one application executable." }
foreach ($required in @("flutter_windows.dll", "data\icudtl.dat", "data\flutter_assets")) {
    if (-not (Test-Path -LiteralPath (Join-Path $source $required))) {
        throw "Incomplete Flutter release: $required is missing."
    }
    $assets = Join-Path $source "data\flutter_assets"
    if ($BundleKind -eq "production") {
        foreach ($forbidden in @("assets\audio", "assets\demo", "assets\video", "tool", "integration_test", "test")) {
            $path = Join-Path $assets $forbidden
            if ((Test-Path -LiteralPath $path) -and
                @(Get-ChildItem -LiteralPath $path -File -Recurse).Count -gt 0) {
                    throw "Refusing to package non-production assets: $forbidden"
            }
        }
    } elseif (-not (Test-Path -LiteralPath (Join-Path $assets "assets\demo"))) {
        throw "The demo bundle is missing its narrated assets."
    }
}
New-Item -ItemType Directory -Force -Path (Split-Path $output -Parent) | Out-Null
Add-Type -AssemblyName System.IO.Compression.FileSystem
[IO.Compression.ZipFile]::CreateFromDirectory(
    $source, $output, [IO.Compression.CompressionLevel]::Optimal, $true
)
$hash = (Get-FileHash -LiteralPath $output -Algorithm SHA256).Hash.ToLowerInvariant()
"$hash  $([IO.Path]::GetFileName($output))" | Set-Content -LiteralPath "$output.sha256" -Encoding Ascii
Write-Output "Archive: $output"
Write-Output "SHA256: $hash"
