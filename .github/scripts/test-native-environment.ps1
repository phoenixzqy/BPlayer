$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest
. "$PSScriptRoot\native-test-environment.ps1"
$workspace = (New-Item -ItemType Directory -Path (
    Join-Path ([IO.Path]::GetTempPath()) ("bplayer-env-test-" + [guid]::NewGuid().ToString("N"))
)).FullName
$previousTemp = $env:TEMP
$previousTmp = $env:TMP
$seen = [Collections.Generic.List[string]]::new()
try {
    foreach ($iteration in 1..2) {
        Invoke-IsolatedNative $workspace {
            if ($env:TEMP -ne $env:TMP) { throw "TEMP/TMP must share one owned directory." }
            if (Test-Path (Join-Path $env:TEMP "same-pid")) { throw "A prior invocation leaked its pointer file." }
            $seen.Add($env:TEMP)
            Set-Content -LiteralPath (Join-Path $env:TEMP "same-pid") -Value "stale pointer fixture"
        }
        if (Test-Path -LiteralPath $seen[$seen.Count - 1]) { throw "Temporary files were not removed." }
    }
    if ($seen[0] -eq $seen[1]) { throw "Native invocations reused a temporary directory." }
    $failed = $false
    try {
        Invoke-IsolatedNative $workspace {
            $seen.Add($env:TEMP)
            throw "expected native failure"
        }
    } catch {
        if ($_.Exception.Message -ne "expected native failure") { throw }
        $failed = $true
    }
    if (-not $failed) { throw "Native failures must propagate." }
    if (Test-Path -LiteralPath $seen[$seen.Count - 1]) { throw "Failed invocation leaked files." }
    if ($env:TEMP -ne $previousTemp -or $env:TMP -ne $previousTmp) { throw "Parent environment changed." }
    Write-Output "Native environment isolation, cleanup and failure propagation passed."
} finally {
    Remove-Item -LiteralPath $workspace -Recurse -Force
}
