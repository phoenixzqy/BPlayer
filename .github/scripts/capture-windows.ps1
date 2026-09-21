param(
    [Parameter(Mandatory = $true)][int]$ProcessId,
    [Parameter(Mandatory = $true)][string]$OutputPath,
    [int]$Width = 390,
    [int]$Height = 844,
    [switch]$PreserveGeometry
)

$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest
if ($Width -lt 320 -or $Height -lt 320) { throw "Viewport is too small." }
if (-not [IO.Path]::IsPathRooted($OutputPath)) { throw "OutputPath must be absolute." }
if (Test-Path -LiteralPath $OutputPath) { throw "Evidence already exists: $OutputPath" }

Add-Type -AssemblyName System.Drawing
Add-Type @'
using System;
using System.Runtime.InteropServices;
public static class BPlayerWindowCapture {
    [StructLayout(LayoutKind.Sequential)]
    public struct Rect { public int Left, Top, Right, Bottom; }
    [StructLayout(LayoutKind.Sequential)]
    public struct Point { public int X, Y; }
    [DllImport("user32.dll")] public static extern bool SetProcessDpiAwarenessContext(IntPtr context);
    [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr window, out Rect rect);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr window, out Rect rect);
    [DllImport("user32.dll")] public static extern uint GetDpiForWindow(IntPtr window);
    [DllImport("user32.dll")] public static extern bool ClientToScreen(IntPtr window, ref Point point);
    [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr window, IntPtr after, int x, int y, int width, int height, uint flags);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr window, int command);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr window);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr window, IntPtr deviceContext, uint flags);
}
'@

[void][BPlayerWindowCapture]::SetProcessDpiAwarenessContext([IntPtr](-4))
$process = Get-Process -Id $ProcessId
$window = $process.MainWindowHandle
if ($window -eq [IntPtr]::Zero) { throw "Process $ProcessId has no visible top-level window." }
if (-not $PreserveGeometry) {
    [void][BPlayerWindowCapture]::ShowWindow($window, 9)
}
$client = New-Object BPlayerWindowCapture+Rect
$frame = New-Object BPlayerWindowCapture+Rect
if (-not [BPlayerWindowCapture]::GetClientRect($window, [ref]$client) -or
    -not [BPlayerWindowCapture]::GetWindowRect($window, [ref]$frame)) {
    throw "Cannot read window geometry."
}
$dpi = [BPlayerWindowCapture]::GetDpiForWindow($window)
if ($dpi -eq 0) { throw "Cannot read window DPI." }
if ($PreserveGeometry) {
    $pixelWidth = $client.Right - $client.Left
    $pixelHeight = $client.Bottom - $client.Top
    if ($pixelWidth -le 0 -or $pixelHeight -le 0) {
        throw "The existing client viewport is empty."
    }
    $logicalWidth = $pixelWidth * 96.0 / $dpi
    $logicalHeight = $pixelHeight * 96.0 / $dpi
} else {
    $pixelWidth = [int][Math]::Round($Width * $dpi / 96)
    $pixelHeight = [int][Math]::Round($Height * $dpi / 96)
    $logicalWidth = $Width
    $logicalHeight = $Height
    $borderWidth = ($frame.Right - $frame.Left) - ($client.Right - $client.Left)
    $borderHeight = ($frame.Bottom - $frame.Top) - ($client.Bottom - $client.Top)
    if (-not [BPlayerWindowCapture]::SetWindowPos($window, [IntPtr]::Zero, 30, 30,
        $pixelWidth + $borderWidth, $pixelHeight + $borderHeight, 0x0040)) {
        throw "Cannot resize window."
    }
}
[void][BPlayerWindowCapture]::SetForegroundWindow($window)
Start-Sleep -Seconds 2
if (-not [BPlayerWindowCapture]::GetClientRect($window, [ref]$client) -or
    ($client.Right - $client.Left) -ne $pixelWidth -or
    ($client.Bottom - $client.Top) -ne $pixelHeight) {
    throw "Actual client viewport does not match requested dimensions."
}
$origin = New-Object BPlayerWindowCapture+Point
if (-not [BPlayerWindowCapture]::ClientToScreen($window, [ref]$origin)) {
    throw "Cannot locate client area."
}
Add-Type -AssemblyName System.Windows.Forms
$screen = [Windows.Forms.SystemInformation]::VirtualScreen
if ($origin.X -lt $screen.Left -or $origin.Y -lt $screen.Top -or
    $origin.X + $pixelWidth -gt $screen.Right -or
    $origin.Y + $pixelHeight -gt $screen.Bottom) {
    throw "Client is partly offscreen. Use a larger desktop; do not rescale evidence."
}
New-Item -ItemType Directory -Force -Path (Split-Path $OutputPath -Parent) | Out-Null
$bitmap = New-Object Drawing.Bitmap($pixelWidth, $pixelHeight)
$graphics = [Drawing.Graphics]::FromImage($bitmap)
try {
    if ([BPlayerWindowCapture]::GetForegroundWindow() -eq $window) {
        $method = "foreground-client-copy"
        $graphics.CopyFromScreen($origin.X, $origin.Y, 0, 0, $bitmap.Size)
    } else {
        $method = "PrintWindow-client-renderfullcontent"
        $context = $graphics.GetHdc()
        try {
            if (-not [BPlayerWindowCapture]::PrintWindow($window, $context, 3)) {
                throw "Window rendering capture failed."
            }
        } finally {
            $graphics.ReleaseHdc($context)
        }
        Write-Warning "Window was not foreground; PrintWindow used. Inspect for blank GPU content before accepting evidence."
    }
    $bitmap.Save($OutputPath, [Drawing.Imaging.ImageFormat]::Png)
} finally {
    $graphics.Dispose()
    $bitmap.Dispose()
}
@{
    processId = $ProcessId
    processStartedUtc = $process.StartTime.ToUniversalTime().ToString("o")
    capturedUtc = [DateTime]::UtcNow.ToString("o")
    logicalWidth = $logicalWidth
    logicalHeight = $logicalHeight
    pixelWidth = $pixelWidth
    pixelHeight = $pixelHeight
    dpi = $dpi
    captureMethod = $method
    geometryPreserved = [bool]$PreserveGeometry
} | ConvertTo-Json | Set-Content -LiteralPath "$OutputPath.json"
Write-Output $OutputPath
