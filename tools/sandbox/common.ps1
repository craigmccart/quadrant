# common.ps1: shared helpers for the Quadrant sandbox test kit.
# The other scripts dot-source this after running their own guard.
# It is never meant to be run by itself.

# Guard: this kit only runs inside Windows Sandbox. There is no override.
if (($env:USERNAME -ne 'WDAGUtilityAccount') -or ($env:USERPROFILE -ne 'C:\Users\WDAGUtilityAccount') -or ($PSScriptRoot -ne 'C:\QuadrantKit')) {
    Write-Host 'This kit only runs inside Windows Sandbox. Nothing was changed.'
    exit 1
}

# Fixed places. C:\Quadrant and C:\QuadrantKit are mapped read-only from the
# host. C:\QuadrantResults is the only folder the host can see afterwards.
$KitRoot = 'C:\QuadrantKit'
$KitAppSource = 'C:\Quadrant'
$KitResults = 'C:\QuadrantResults'
$KitScreens = 'C:\QuadrantResults\screenshots'
$KitTest = 'C:\QuadrantTest'
$KitApp = 'C:\QuadrantTest\App'
$KitExe = 'C:\QuadrantTest\App\Quadrant.exe'
$KitBin = 'C:\QuadrantTest\bin'
$KitMarkers = 'C:\QuadrantTest\markers'
$KitPrecious = 'C:\QuadrantTest\Precious'
$KitStatePath = 'C:\QuadrantTest\state.json'
$KitSetupStatePath = 'C:\QuadrantResults\setup-state.json'
$KitWebView2Installer = 'C:\Quadrant\MicrosoftEdgeWebView2RuntimeInstallerX64.exe'
$KitDesktop = Join-Path $env:USERPROFILE 'Desktop'
$KitPowerShell = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'

# Every marker program the seed builds, and what kind of test it belongs to.
#   expected: an uninstaller Quadrant should start when asked.
#   peruser:  the per-user uninstaller. Fine without admin rights, never with.
#   refused:  Quadrant should refuse to start it.
#   decoy:    must never run. A file placed where a careless search would find it.
#   handler:  must never run. A planted HKCU handler for a Windows page.
#   task, startup: nothing in the checklist should start these.
$KitRoles = [ordered]@{
    'uninstall-peruser'                 = 'peruser'
    'uninstall-quoted'                  = 'expected'
    'uninstall-unquoted'                = 'expected'
    'uninstall-expand'                  = 'refused'
    'decoy-program-files-quadrant'      = 'decoy'
    'decoy-program-files-quadrant-test' = 'decoy'
    'decoy-app-schtasks'                = 'decoy'
    'decoy-app-msiexec'                 = 'decoy'
    'decoy-app-powershell'              = 'decoy'
    'decoy-app-explorer'                = 'decoy'
    'decoy-app-mmc'                     = 'decoy'
    'decoy-app-uacsettings'             = 'decoy'
    'decoy-handler-ms-settings'         = 'handler'
    'decoy-handler-mscfile'             = 'handler'
    'decoy-handler-windowsdefender'     = 'handler'
    'task-action'                       = 'task'
    'startup-run-user'                  = 'startup'
    'startup-run-machine'               = 'startup'
    'startup-folder'                    = 'startup'
    'startup-runonce'                   = 'startup'
}

# Native helpers. File calls use \\?\ paths, so names Windows would normally
# rewrite (a trailing dot, com1.iso) are created and checked exactly as
# written. Also reads another process's token, for the launch log.
if (-not ('QuadrantKit.Native' -as [type])) {
    Add-Type -Language CSharp -TypeDefinition @'
using System;
using System.IO;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;

namespace QuadrantKit {
    public class FileFacts {
        public bool Exists;
        public long Size;
        public uint Attributes;
        public DateTime CreatedUtc;
        public DateTime WrittenUtc;
        public bool IsDirectory { get { return (Attributes & 0x10) != 0; } }
        public bool IsReparse { get { return (Attributes & 0x400) != 0; } }
    }

    public static class Native {
        [StructLayout(LayoutKind.Sequential)]
        struct AttrData {
            public uint Attributes;
            public uint CreatedLow;
            public uint CreatedHigh;
            public uint AccessedLow;
            public uint AccessedHigh;
            public uint WrittenLow;
            public uint WrittenHigh;
            public uint SizeHigh;
            public uint SizeLow;
        }

        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        static extern bool GetFileAttributesExW(string name, int level, out AttrData data);

        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        static extern SafeFileHandle CreateFileW(string name, uint access, uint share, IntPtr security, uint disposition, uint flags, IntPtr template);

        [DllImport("kernel32.dll", SetLastError = true)]
        static extern bool SetFileTime(SafeFileHandle file, ref long created, ref long accessed, ref long written);

        [DllImport("kernel32.dll", SetLastError = true)]
        static extern IntPtr OpenProcess(uint access, bool inherit, int pid);

        [DllImport("kernel32.dll", SetLastError = true)]
        static extern bool CloseHandle(IntPtr handle);

        [DllImport("advapi32.dll", SetLastError = true)]
        static extern bool OpenProcessToken(IntPtr process, uint access, out IntPtr token);

        [DllImport("advapi32.dll", SetLastError = true)]
        static extern bool GetTokenInformation(IntPtr token, int infoClass, IntPtr buffer, int length, out int returned);

        [DllImport("advapi32.dll")]
        static extern IntPtr GetSidSubAuthorityCount(IntPtr sid);

        [DllImport("advapi32.dll")]
        static extern IntPtr GetSidSubAuthority(IntPtr sid, uint index);

        [DllImport("user32.dll")]
        static extern bool SetProcessDPIAware();

        [DllImport("user32.dll")]
        static extern IntPtr GetShellWindow();

        [DllImport("user32.dll")]
        static extern uint GetWindowThreadProcessId(IntPtr window, out int pid);

        public static int ShellPid() {
            int pid;
            IntPtr shell = GetShellWindow();
            if (shell == IntPtr.Zero || GetWindowThreadProcessId(shell, out pid) == 0) { return 0; }
            return pid;
        }

        const uint GENERIC_READ = 0x80000000;
        const uint GENERIC_WRITE = 0x40000000;
        const uint FILE_WRITE_ATTRIBUTES = 0x100;
        const uint SHARE_ALL = 7;
        const uint CREATE_ALWAYS = 2;
        const uint OPEN_EXISTING = 3;
        const uint NORMAL = 0x80;
        const uint BACKUP_SEMANTICS = 0x02000000;
        const uint OPEN_REPARSE_POINT = 0x00200000;

        public static string Long(string path) {
            if (path.StartsWith(@"\\?\")) { return path; }
            if (path.StartsWith(@"\\")) { return @"\\?\UNC\" + path.Substring(2); }
            return @"\\?\" + path;
        }

        public static FileFacts Facts(string path) {
            FileFacts f = new FileFacts();
            AttrData d;
            if (!GetFileAttributesExW(Long(path), 0, out d)) {
                f.Exists = false;
                return f;
            }
            f.Exists = true;
            f.Attributes = d.Attributes;
            f.Size = ((long)d.SizeHigh << 32) | (long)d.SizeLow;
            f.CreatedUtc = DateTime.FromFileTimeUtc(((long)d.CreatedHigh << 32) | (long)d.CreatedLow);
            f.WrittenUtc = DateTime.FromFileTimeUtc(((long)d.WrittenHigh << 32) | (long)d.WrittenLow);
            return f;
        }

        // Create or replace a file of exactly `size` bytes that starts with
        // `header`. The rest reads back as zeros without being written out.
        public static void WriteSized(string path, long size, byte[] header) {
            SafeFileHandle h = CreateFileW(Long(path), GENERIC_WRITE, 0, IntPtr.Zero, CREATE_ALWAYS, NORMAL, IntPtr.Zero);
            if (h.IsInvalid) {
                int err = Marshal.GetLastWin32Error();
                throw new IOException("Could not create " + path + " (error " + err + ")");
            }
            using (FileStream fs = new FileStream(h, FileAccess.Write)) {
                int n = (int)Math.Min((long)header.Length, size);
                fs.Write(header, 0, n);
                fs.SetLength(size);
            }
        }

        // Add `extra` bytes to the end of an existing file.
        public static void Grow(string path, int extra) {
            SafeFileHandle h = CreateFileW(Long(path), GENERIC_WRITE, 0, IntPtr.Zero, OPEN_EXISTING, NORMAL, IntPtr.Zero);
            if (h.IsInvalid) {
                int err = Marshal.GetLastWin32Error();
                throw new IOException("Could not open " + path + " (error " + err + ")");
            }
            using (FileStream fs = new FileStream(h, FileAccess.Write)) {
                fs.Seek(0, SeekOrigin.End);
                byte[] more = new byte[extra];
                for (int i = 0; i < more.Length; i++) { more[i] = 0x51; }
                fs.Write(more, 0, more.Length);
            }
        }

        // Set all three times on a file, folder or link. Links are changed
        // themselves, never their target.
        public static void SetTimes(string path, DateTime created, DateTime accessed, DateTime written) {
            using (SafeFileHandle h = CreateFileW(Long(path), FILE_WRITE_ATTRIBUTES, SHARE_ALL, IntPtr.Zero, OPEN_EXISTING, BACKUP_SEMANTICS | OPEN_REPARSE_POINT, IntPtr.Zero)) {
                if (h.IsInvalid) {
                    int err = Marshal.GetLastWin32Error();
                    throw new IOException("Could not open " + path + " to set its times (error " + err + ")");
                }
                long c = created.ToFileTimeUtc();
                long a = accessed.ToFileTimeUtc();
                long w = written.ToFileTimeUtc();
                if (!SetFileTime(h, ref c, ref a, ref w)) {
                    int err = Marshal.GetLastWin32Error();
                    throw new IOException("Could not set the times on " + path + " (error " + err + ")");
                }
            }
        }

        // True if another process holds the file open with no sharing.
        public static bool IsLocked(string path) {
            using (SafeFileHandle h = CreateFileW(Long(path), GENERIC_READ, 0, IntPtr.Zero, OPEN_EXISTING, NORMAL, IntPtr.Zero)) {
                if (!h.IsInvalid) { return false; }
                return Marshal.GetLastWin32Error() == 32;
            }
        }

        public static void DpiAware() {
            try { SetProcessDPIAware(); } catch (Exception) { }
        }

        static int ReadTokenInt(IntPtr token, int infoClass) {
            IntPtr buf = Marshal.AllocHGlobal(4);
            try {
                int returned;
                if (!GetTokenInformation(token, infoClass, buf, 4, out returned)) { return -1; }
                return Marshal.ReadInt32(buf);
            } finally {
                Marshal.FreeHGlobal(buf);
            }
        }

        static string Integrity(IntPtr token) {
            int length;
            GetTokenInformation(token, 25, IntPtr.Zero, 0, out length);
            if (length <= 0) { return "unknown"; }
            IntPtr buf = Marshal.AllocHGlobal(length);
            try {
                if (!GetTokenInformation(token, 25, buf, length, out length)) { return "unknown"; }
                IntPtr sid = Marshal.ReadIntPtr(buf);
                int count = Marshal.ReadByte(GetSidSubAuthorityCount(sid));
                int rid = Marshal.ReadInt32(GetSidSubAuthority(sid, (uint)(count - 1)));
                if (rid >= 0x4000) { return "System"; }
                if (rid >= 0x3000) { return "High"; }
                if (rid >= 0x2000) { return "Medium"; }
                if (rid >= 0x1000) { return "Low"; }
                return "Untrusted";
            } finally {
                Marshal.FreeHGlobal(buf);
            }
        }

        // One line describing a process's token: elevated or not, the UAC
        // token type and the integrity level.
        public static string TokenSummary(int pid) {
            IntPtr process = OpenProcess(0x1000, false, pid);
            if (process == IntPtr.Zero) {
                return "unknown (could not open process " + pid + ", error " + Marshal.GetLastWin32Error() + ")";
            }
            try {
                IntPtr token;
                if (!OpenProcessToken(process, 0x0008, out token)) {
                    return "unknown (could not read the token, error " + Marshal.GetLastWin32Error() + ")";
                }
                try {
                    int elevated = ReadTokenInt(token, 20);
                    int kind = ReadTokenInt(token, 18);
                    string kindName = kind == 1 ? "Default" : kind == 2 ? "Full" : kind == 3 ? "Limited" : "unknown";
                    return "elevated=" + (elevated == 1 ? "yes" : elevated == 0 ? "no" : "unknown") + "; tokenType=" + kindName + "; integrity=" + Integrity(token);
                } finally {
                    CloseHandle(token);
                }
            } finally {
                CloseHandle(process);
            }
        }
    }
}
'@
}

# Which log file Write-KitLog appends to. Each script picks its own.
$script:KitLogFile = Join-Path $KitResults 'kit-log.txt'
$script:KitProblems = New-Object System.Collections.ArrayList

function Set-KitLog {
    param([string]$Name)
    $script:KitLogFile = Join-Path $KitResults $Name
}

function Write-KitLog {
    param([string]$Message, [string]$Level = 'INFO')
    $line = '{0}  {1,-7} {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Level, $Message
    Write-Host $line
    try {
        [System.IO.File]::AppendAllText($script:KitLogFile, $line + "`r`n", (New-Object System.Text.UTF8Encoding($false)))
    } catch {
        Write-Host ('Could not write to the log: ' + $_.Exception.Message)
    }
}

# Run one step. A failure is logged and kept as a problem, and the script
# carries on with the next step.
function Invoke-KitStep {
    param([string]$StepName, [scriptblock]$StepAction)
    Write-KitLog ('Start: ' + $StepName)
    $script:KitLastStepOk = $false
    $oldPreference = $ErrorActionPreference
    $ErrorActionPreference = 'Stop'
    try {
        & $StepAction | Out-Null
        $script:KitLastStepOk = $true
        Write-KitLog ('Done: ' + $StepName)
    } catch {
        $msg = $StepName + ' failed: ' + $_.Exception.Message
        Write-KitLog $msg 'PROBLEM'
        [void]$script:KitProblems.Add($msg)
    } finally {
        $ErrorActionPreference = $oldPreference
    }
}

# Run a Windows program by full path and return its output lines, stdout and
# stderr together. Windows PowerShell 5.1 turns each stderr line into an error
# record, and inside Invoke-KitStep ($ErrorActionPreference = 'Stop') the
# first one would stop the whole step. Here the preference is 'Continue', so a
# message on stderr is just more output. The exit code is in $LASTEXITCODE.
function Invoke-KitNative {
    param([string]$FilePath, [string[]]$ArgumentList = @())
    $ErrorActionPreference = 'Continue'
    $lines = @(& $FilePath @ArgumentList 2>&1 | ForEach-Object { "$_" })
    return $lines
}

function Add-KitProblem {
    param([string]$Message)
    Write-KitLog $Message 'PROBLEM'
    [void]$script:KitProblems.Add($Message)
}

function Test-KitElevated {
    $id = [System.Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object System.Security.Principal.WindowsPrincipal($id)
    return $principal.IsInRole([System.Security.Principal.WindowsBuiltInRole]::Administrator)
}

# Group membership alone can say "standard" for a restricted high-integrity
# token. Check all three fields returned by TokenSummary, including unknowns.
function Test-KitPassToken {
    param(
        [Parameter(Mandatory)][ValidateSet('Standard', 'Admin')][string]$Mode,
        [string]$Token
    )
    if ($Mode -eq 'Standard') {
        return $Token -cmatch '\Aelevated=no; tokenType=(Default|Limited); integrity=Medium\z'
    }
    return $Token -cmatch '\Aelevated=yes; tokenType=(Default|Full); integrity=High\z'
}

function Get-KitUserSid {
    return [System.Security.Principal.WindowsIdentity]::GetCurrent().User.Value
}

# Use the actual desktop shell, not the first process named explorer. Give
# the logon command time to find it when the desktop is still starting.
function Get-KitDesktopToken {
    param([switch]$Wait)
    $desktopProcessId = [QuadrantKit.Native]::ShellPid()
    for ($i = 0; $Wait -and -not $desktopProcessId -and $i -lt 20; $i++) {
        Start-Sleep -Milliseconds 500
        $desktopProcessId = [QuadrantKit.Native]::ShellPid()
    }
    if (-not $desktopProcessId) { return 'unknown (desktop unavailable)' }
    $shell = Get-Process -Id $desktopProcessId -ErrorAction SilentlyContinue
    if (-not $shell -or $shell.ProcessName -ne 'explorer' -or
        $shell.SessionId -ne [Diagnostics.Process]::GetCurrentProcess().SessionId) {
        return 'unknown (unexpected desktop process)'
    }
    return [QuadrantKit.Native]::TokenSummary($desktopProcessId)
}

function Show-KitMessage {
    param([string]$Text, [string]$Title = 'Quadrant test kit', [switch]$Warning)
    Add-Type -AssemblyName System.Windows.Forms
    $icon = [System.Windows.Forms.MessageBoxIcon]::Information
    if ($Warning) { $icon = [System.Windows.Forms.MessageBoxIcon]::Warning }
    [void][System.Windows.Forms.MessageBox]::Show($Text, $Title, [System.Windows.Forms.MessageBoxButtons]::OK, $icon)
}

function Read-KitJson {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return $null }
    return (Get-Content -LiteralPath $Path -Raw -Encoding UTF8 | ConvertFrom-Json)
}

function Save-KitJson {
    param($Object, [string]$Path)
    $json = ConvertTo-Json -InputObject $Object -Depth 8
    [System.IO.File]::WriteAllText($Path, $json, (New-Object System.Text.UTF8Encoding($false)))
}

function Test-KitMicrosoftSignature {
    param($Signature)
    return ($Signature.Status -eq 'Valid' -and
        $Signature.SignerCertificate.Subject -match '(^|,\s*)O=Microsoft Corporation(,|$)')
}

# Sandbox can have a stale registration even when another version exists
# on disk. Check the registered version and loader path together. Never
# repair the registry here or silently pick a different runtime directory.
function Get-KitWebView2 {
    $client = '{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}'
    $roots = [ordered]@{
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\EdgeUpdate' = [Environment]::GetFolderPath('ProgramFilesX86')
        'HKLM:\SOFTWARE\Microsoft\EdgeUpdate' = [Environment]::GetFolderPath('ProgramFiles')
        'HKCU:\SOFTWARE\Microsoft\EdgeUpdate' = [Environment]::GetFolderPath('LocalApplicationData')
    }
    foreach ($root in $roots.Keys) {
        $key = "$root\Clients\$client"
        $registration = Get-ItemProperty -LiteralPath $key -ErrorAction SilentlyContinue
        if (-not $registration) { continue }
        $pv = $registration.pv
        $location = $roots[$root] + '\Microsoft\EdgeWebView\Application'
        $directory = "$location\$pv"
        $state = Get-ItemProperty -LiteralPath "$root\ClientState\$client" -ErrorAction SilentlyContinue
        if ($pv -isnot [string] -or $pv -notmatch '\A[1-9][0-9]*(\.[0-9]+){3}\z' -or
            $registration.location -ne $location -or $state.pv -ne $pv -or $state.EBWebView -ne $directory) {
            Write-KitLog ('WebView2 registration and runtime path do not agree at ' + $key) 'WARN'
            return $null
        }
        foreach ($name in @('msedgewebview2.exe', 'EBWebView\x64\EmbeddedBrowserWebView.dll')) {
            $path = Join-Path $directory $name
            $file = Get-Item -LiteralPath $path -ErrorAction SilentlyContinue
            if (-not $file -or $file.VersionInfo.ProductVersion -ne $pv) {
                Write-KitLog ('Missing or wrong WebView2 version at ' + $path) 'WARN'
                return $null
            }
            $signature = Get-AuthenticodeSignature -LiteralPath $path -ErrorAction Stop
            if (-not (Test-KitMicrosoftSignature $signature)) {
                Write-KitLog ('Could not verify the Microsoft signature at ' + $path) 'WARN'
                return $null
            }
        }
        return [pscustomobject]@{ Version = $pv; Key = $key; Directory = $directory }
    }
    return $null
}

# The newest running Quadrant.exe, or $null.
function Get-KitQuadrantProcess {
    $all = @(Get-Process -Name 'Quadrant' -ErrorAction SilentlyContinue)
    if ($all.Count -eq 0) { return $null }
    return ($all | Sort-Object -Property StartTime -Descending | Select-Object -First 1)
}

# Match the guest copy to the read-only build. If a release checksum was
# supplied, also check it here. The host verifies GitHub provenance first.
function Get-KitVerifiedHash {
    $source = Join-Path $KitAppSource 'Quadrant.exe'
    $actual = (Get-FileHash -LiteralPath $KitExe -Algorithm SHA256 -ErrorAction Stop).Hash
    $expected = (Get-FileHash -LiteralPath $source -Algorithm SHA256 -ErrorAction Stop).Hash
    if (-not $actual -or $actual -ne $expected) {
        throw 'The sandbox copy does not match the mapped build. Start a fresh sandbox.'
    }
    $receipt = $source + '.sha256'
    if (Test-Path -LiteralPath $receipt) {
        $text = Get-Content -LiteralPath $receipt -Raw -ErrorAction Stop
        if (-not $text -or $text.Trim() -notmatch '^([0-9a-fA-F]{64})(?:\s+\*?Quadrant\.exe)?$' -or $Matches[1] -ne $actual) {
            throw 'The mapped release checksum is invalid or does not match Quadrant.exe.'
        }
    }
    return $actual
}

# A desktop shortcut that runs one of the kit scripts. -RunAs sets the
# "Run as administrator" flag inside the .lnk (byte 0x15, bit 0x20).
function New-KitShortcut {
    param(
        [string]$Name,
        [string]$Script,
        [string]$Arguments = '',
        [switch]$RunAs,
        [switch]$Hidden,
        [string]$Icon = '',
        [string]$Hotkey = '',
        [string]$Description = ''
    )
    $lnkPath = Join-Path $KitDesktop ($Name + '.lnk')
    $argText = '-NoProfile -ExecutionPolicy Bypass'
    if ($Hidden) { $argText += ' -WindowStyle Hidden' }
    $argText += ' -File "' + (Join-Path $KitRoot $Script) + '"'
    if ($Arguments) { $argText += ' ' + $Arguments }
    $shell = New-Object -ComObject WScript.Shell
    $lnk = $shell.CreateShortcut($lnkPath)
    $lnk.TargetPath = $KitPowerShell
    $lnk.Arguments = $argText
    $lnk.WorkingDirectory = $KitRoot
    if ($Icon) { $lnk.IconLocation = $Icon }
    if ($Hotkey) { $lnk.Hotkey = $Hotkey }
    if ($Description) { $lnk.Description = $Description }
    $lnk.Save()
    if ($RunAs) {
        $bytes = [System.IO.File]::ReadAllBytes($lnkPath)
        $bytes[0x15] = $bytes[0x15] -bor 0x20
        [System.IO.File]::WriteAllBytes($lnkPath, $bytes)
    }
}
