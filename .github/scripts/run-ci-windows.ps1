param(
    [Parameter(Mandatory = $true)]
    [string]$SourceRoot,
    [string]$EntryScript,
    [ValidateSet("ci")]
    [string]$Action = "ci"
)

$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest
if (-not $EntryScript) {
    $EntryScript = Join-Path $PSScriptRoot "flutter-win.ps1"
}
if (-not (Test-Path -LiteralPath $EntryScript -PathType Leaf)) {
    throw "CI entry script does not exist: $EntryScript"
}

# A Job Object owns Windows descendants; closing the parent's stdin cancels it
# even when the parent is Python in WSL rather than a Windows console process.
Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
using System.Threading;

public static class BPlayerCiProcess {
    [StructLayout(LayoutKind.Sequential)]
    struct BasicLimits {
        public long ProcessTime, JobTime;
        public uint Flags;
        public UIntPtr MinWorkingSet, MaxWorkingSet;
        public uint ActiveProcesses;
        public UIntPtr Affinity;
        public uint Priority, Scheduling;
    }
    [StructLayout(LayoutKind.Sequential)]
    struct IoCounters {
        public ulong ReadOps, WriteOps, OtherOps, ReadBytes, WriteBytes, OtherBytes;
    }
    [StructLayout(LayoutKind.Sequential)]
    struct ExtendedLimits {
        public BasicLimits Basic;
        public IoCounters Io;
        public UIntPtr ProcessMemory, JobMemory, PeakProcessMemory, PeakJobMemory;
    }
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern IntPtr CreateJobObject(IntPtr attributes, string name);
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool SetInformationJobObject(
        IntPtr job, int informationClass, ref ExtendedLimits limits, int length);
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool AssignProcessToJobObject(IntPtr job, IntPtr process);
    [DllImport("kernel32.dll")]
    static extern IntPtr GetCurrentProcess();
    [DllImport("kernel32.dll")]
    static extern bool CloseHandle(IntPtr handle);

    static IntPtr job;
    public static void Start() {
        job = CreateJobObject(IntPtr.Zero, null);
        if (job == IntPtr.Zero) throw new Win32Exception();
        var limits = new ExtendedLimits();
        limits.Basic.Flags = 0x2000; // JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE
        if (!SetInformationJobObject(job, 9, ref limits,
                Marshal.SizeOf(typeof(ExtendedLimits))) ||
            !AssignProcessToJobObject(job, GetCurrentProcess())) {
            int error = Marshal.GetLastWin32Error();
            CloseHandle(job);
            throw new Win32Exception(error);
        }
        var cancellation = new Thread(() => {
            try {
                Console.OpenStandardInput().ReadByte();
            } catch (System.IO.IOException error) {
                Console.Error.WriteLine("CI control pipe failed: " + error.Message);
            }
            Console.Error.WriteLine("CI parent disconnected; stopping owned Windows processes.");
            Environment.Exit(130);
        });
        cancellation.IsBackground = true;
        cancellation.Start();
    }
}
'@

[BPlayerCiProcess]::Start()
if ($SourceRoot.Contains('"') -or $EntryScript.Contains('"')) {
    throw "Windows CI paths cannot contain double quotes."
}
$start = [Diagnostics.ProcessStartInfo]::new()
$start.FileName = (Get-Process -Id $PID).Path
$start.Arguments = "-NoProfile -NonInteractive -ExecutionPolicy Bypass -File `"$EntryScript`" -SourceRoot `"$($SourceRoot.TrimEnd('\'))`" -Action $Action"
$start.UseShellExecute = $false
$start.CreateNoWindow = $true
$start.RedirectStandardInput = $true
$worker = [Diagnostics.Process]::Start($start)
try {
    # Keep the control pipe private to the supervisor, not PowerShell/native tools.
    $worker.StandardInput.Close()
    $worker.WaitForExit()
    $code = $worker.ExitCode
    # WSL retains only the low byte; preserve failure for Windows codes like 256.
    if ($code -lt 0 -or $code -gt 255) {
        [Console]::Error.WriteLine("CI worker exited with Windows code $code.")
        $code = 1
    }
    exit $code
} finally {
    $worker.Dispose()
}
