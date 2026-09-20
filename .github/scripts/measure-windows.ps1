param(
    [Parameter(Mandatory = $true)][int]$ProcessId,
    [Parameter(Mandatory = $true)][string]$OutputPath,
    [Parameter(Mandatory = $true)][string]$Scenario,
    [Parameter(Mandatory = $true)][string]$Build,
    [int]$Seconds = 60
)

$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest
if ($Seconds -lt 5 -or $Seconds -gt 600) { throw "Seconds must be 5-600." }
if (-not [IO.Path]::IsPathRooted($OutputPath)) { throw "OutputPath must be absolute." }
if (Test-Path -LiteralPath $OutputPath) { throw "Evidence already exists: $OutputPath" }
$process = Get-Process -Id $ProcessId
$started = $process.StartTime
$stopwatch = [Diagnostics.Stopwatch]::StartNew()
$previousTime = $stopwatch.Elapsed.TotalSeconds
$previousCpu = $process.TotalProcessorTime.TotalSeconds
$samples = [Collections.Generic.List[object]]::new()
for ($i = 0; $i -lt $Seconds; $i++) {
    Start-Sleep -Seconds 1
    $process = Get-Process -Id $ProcessId
    if ($process.StartTime -ne $started) { throw "Target process identity changed." }
    $time = $stopwatch.Elapsed.TotalSeconds
    $cpu = $process.TotalProcessorTime.TotalSeconds
    $samples.Add([pscustomobject]@{
        elapsedSeconds = $time
        intervalSeconds = $time - $previousTime
        cpuPercentOneCore = 100 * ($cpu - $previousCpu) / ($time - $previousTime)
        workingSetBytes = $process.WorkingSet64
        privateBytes = $process.PrivateMemorySize64
        handles = $process.HandleCount
    })
    $previousTime = $time
    $previousCpu = $cpu
}
New-Item -ItemType Directory -Force -Path (Split-Path $OutputPath -Parent) | Out-Null
@{
    schema = 1
    scope = "Windows app root only; no child-process or GPU attribution"
    processId = $ProcessId
    processStartedUtc = $started.ToUniversalTime().ToString("o")
    scenario = $Scenario
    build = $Build
    os = [Environment]::OSVersion.VersionString
    logicalProcessors = [Environment]::ProcessorCount
    units = "100% CPU = one logical core; working set is resident memory, not Dart heap"
    samples = @($samples.ToArray())
} | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $OutputPath
Write-Output $OutputPath
