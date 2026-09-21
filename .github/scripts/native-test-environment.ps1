function Invoke-IsolatedNative {
    param(
        [Parameter(Mandatory = $true)][string]$Workspace,
        [Parameter(Mandatory = $true)][scriptblock]$Action
    )
    $root = (Get-Item -LiteralPath $Workspace).FullName
    $directory = (New-Item -ItemType Directory -Path (
        Join-Path $root ("native-" + [guid]::NewGuid().ToString("N"))
    )).FullName
    $previousTemp = $env:TEMP
    $previousTmp = $env:TMP
    try {
        # media_kit's debug pointer file is PID-keyed; Windows reuses process IDs.
        $env:TEMP = $directory
        $env:TMP = $directory
        & $Action
    } finally {
        if ($null -eq $previousTemp) {
            Remove-Item Env:TEMP
        } else {
            $env:TEMP = $previousTemp
        }
        if ($null -eq $previousTmp) {
            Remove-Item Env:TMP
        } else {
            $env:TMP = $previousTmp
        }
        Remove-Item -LiteralPath $directory -Recurse -Force
    }
}
