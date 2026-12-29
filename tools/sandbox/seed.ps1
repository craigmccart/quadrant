# seed.ps1: plants the test data Quadrant is checked against.
#
# Runs as administrator inside Windows Sandbox only. setup.ps1 runs it once at
# start. The "Prepare pass 2" desktop shortcut runs it again with
# -PlantHandlers. Running it again is safe: it puts everything back the way
# the checklist expects and rewrites C:\QuadrantTest\state.json.
#
# Every planted item is written to state.json with what should happen to it
# in pass 1 and pass 2. collect.ps1 reads that file. The expectations are:
#   present     must still be there afterwards.
#   gone        should be removed for good.
#   recycled    should be in the Recycle Bin.
#   kept-nobin  must still be there: it is on a drive whose Recycle Bin
#               cannot take it, so Quadrant should leave it and say so.
#   any         not checked, listed for information only.
# "severity" says how a missing "present" item is reported: PROBLEM or CHECK.
#
# "Old" means all three times (created, modified, accessed) about 400 days
# ago. Big files get a unique first line and a size of their own, so no two
# are duplicates unless they are meant to be.

param(
    [switch]$PlantHandlers,
    [switch]$FromSetup
)

# Guard: this kit only runs inside Windows Sandbox. There is no override.
if (($env:USERNAME -ne 'WDAGUtilityAccount') -or ($env:USERPROFILE -ne 'C:\Users\WDAGUtilityAccount') -or ($PSScriptRoot -ne 'C:\QuadrantKit')) {
    Write-Host 'This kit only runs inside Windows Sandbox. Nothing was changed.'
    exit 1
}

. 'C:\QuadrantKit\common.ps1'
Set-KitLog 'seed-log.txt'
Write-KitLog ('==== seed.ps1 started. PlantHandlers=' + [bool]$PlantHandlers + ' FromSetup=' + [bool]$FromSetup)

if (-not (Test-KitElevated)) {
    Write-KitLog 'seed.ps1 needs administrator rights and was started without them. Nothing was planted.' 'PROBLEM'
    if (-not $FromSetup) {
        Show-KitMessage "Planting the test data needs administrator rights, so nothing was changed.`r`n`r`nUse the desktop shortcut, and click Yes if Windows asks." -Warning
    }
    exit 1
}

if (-not [Environment]::Is64BitProcess) {
    Add-KitProblem 'seed.ps1 is running as a 32-bit process, so the registry entries may land in the wrong place.'
}

if ($null -ne (Get-KitQuadrantProcess)) {
    Write-KitLog 'Quadrant is running. Close it before planting the test data again.' 'PROBLEM'
    if (-not $FromSetup) {
        Show-KitMessage "Quadrant is still open.`r`n`r`nClose Quadrant first, then run this shortcut again. Nothing was changed." -Warning
    }
    exit 1
}

$MB = 1MB
$Now = Get-Date
$Downloads = Join-Path $env:USERPROFILE 'Downloads'
$Documents = Join-Path $env:USERPROFILE 'Documents'
$Desktop = $KitDesktop
$Temp = $env:TEMP
$Local = $env:LOCALAPPDATA
$Roaming = $env:APPDATA
$Win = $env:SystemRoot
$ProgData = $env:ProgramData
$UserName = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name
$UserSid = Get-KitUserSid
$ExplorerKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer'

$State = [ordered]@{
    kitVersion      = 1
    seededAtUtc     = $Now.ToUniversalTime().ToString('o')
    seededAtLocal   = $Now.ToString('yyyy-MM-dd HH:mm:ss')
    handlersPlanted = [bool]$PlantHandlers
    userSid         = $UserSid
    userName        = $UserName
    temp            = $Temp
    lockerPid       = 0
    touchTarget     = ''
    vhds            = New-Object System.Collections.ArrayList
    plants          = New-Object System.Collections.ArrayList
    groups          = New-Object System.Collections.ArrayList
    handlers        = New-Object System.Collections.ArrayList
    problems        = $script:KitProblems
}

# ---------------------------------------------------------------- helpers

# Record a planted item in state.json.
function Add-KitPlant {
    param(
        [string]$Id,
        [string]$Label,
        [string]$Path,
        [string]$Kind = 'file',
        [string]$Value = '',
        [string]$E1 = 'present',
        [string]$E2 = 'present',
        [string]$Severity = 'PROBLEM',
        [string]$Note = ''
    )
    [void]$State.plants.Add([ordered]@{
            id       = $Id
            label    = $Label
            path     = $Path
            kind     = $Kind
            value    = $Value
            expect1  = $E1
            expect2  = $E2
            severity = $Severity
            note     = $Note
        })
}

# Make a folder if it is missing.
function Confirm-KitFolder {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { [void](New-Item -ItemType Directory -Path $Path -Force) }
}

# Make a registry key if it is missing. Never uses -Force on a key that is
# already there, because that would wipe its values.
function Confirm-KitRegKey {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { [void](New-Item -Path $Path -Force) }
}

# Create (or replace) a planted file of an exact size and age, and record it.
# -Same gives every file with that tag identical content, for duplicates.
function Set-KitFile {
    param(
        [string]$Id,
        [string]$Label,
        [string]$Path,
        [long]$Size = 65536,
        [int]$Days = 400,
        [string]$E1 = 'present',
        [string]$E2 = 'present',
        [string]$Severity = 'PROBLEM',
        [string]$Same = '',
        [string]$Note = '',
        [switch]$NoRecord
    )
    $when = (Get-Date).AddDays(-$Days)
    $dir = [System.IO.Path]::GetDirectoryName($Path)
    Confirm-KitFolder $dir
    if ($Same) {
        $tag = 'QuadrantTestKit|' + $Same
    } else {
        $tag = 'QuadrantTestKit|' + $Id + '|' + [guid]::NewGuid().ToString()
    }
    $header = [System.Text.Encoding]::ASCII.GetBytes($tag + "`r`n")
    [QuadrantKit.Native]::WriteSized($Path, $Size, $header)
    [QuadrantKit.Native]::SetTimes($Path, $when, $when, $when)
    if (-not $NoRecord) {
        Add-KitPlant -Id $Id -Label $Label -Path $Path -Kind 'file' -E1 $E1 -E2 $E2 -Severity $Severity -Note $Note
    }
}

# Set a folder's (or link's) own times to N days ago.
function Set-KitAge {
    param([string]$Path, [int]$Days = 400)
    $when = (Get-Date).AddDays(-$Days)
    [QuadrantKit.Native]::SetTimes($Path, $when, $when, $when)
}

# Remove a junction without touching what it points to. Refuses anything
# that is not a link.
function Remove-KitJunction {
    param([string]$Path)
    $facts = [QuadrantKit.Native]::Facts($Path)
    if (-not $facts.Exists) { return }
    if (-not $facts.IsReparse) { throw ($Path + ' is a real folder, not a link. Left alone.') }
    [System.IO.Directory]::Delete($Path, $false)
}

# A junction at $Link pointing to $Target, aged like an old item.
function New-KitJunction {
    param([string]$Link, [string]$Target, [int]$Days = 400)
    Remove-KitJunction $Link
    [void](New-Item -ItemType Junction -Path $Link -Target $Target)
    Set-KitAge -Path $Link -Days $Days
}

function New-KitLnk {
    param([string]$Path, [string]$Target)
    Confirm-KitFolder ([System.IO.Path]::GetDirectoryName($Path))
    $shell = New-Object -ComObject WScript.Shell
    $lnk = $shell.CreateShortcut($Path)
    $lnk.TargetPath = $Target
    $lnk.Save()
}

# ---------------------------------------------------------------- folders

Invoke-KitStep 'Kit folders' {
    foreach ($d in @($KitTest, $KitApp, $KitBin, $KitMarkers, $KitPrecious, $KitScreens)) { Confirm-KitFolder $d }
    # Marker programs run as the standard user too, so they must be able to
    # write here.
    $icacls = Join-Path $Win 'System32\icacls.exe'
    $out = Invoke-KitNative $icacls @($KitMarkers, '/grant', '*S-1-5-32-545:(OI)(CI)M')
    if ($LASTEXITCODE -ne 0) { throw ('icacls failed: ' + ($out -join ' ')) }
}

# ---------------------------------------------------------------- marker programs

# One small Windows program per role. Each appends one line to
# C:\QuadrantTest\markers\<role>.txt (time, role, admin or not, user, its own
# path, the program that started it, its command line) and shows a message.
# __CLASS__, __ROLE__ and __KIND__ are filled in per role.
$MarkerSource = @'
using System;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Security.Principal;
using System.Text;
using System.Threading;
using System.Windows.Forms;

public static class __CLASS__ {
    [StructLayout(LayoutKind.Sequential)]
    struct BasicInfo {
        public IntPtr ExitStatus;
        public IntPtr PebBaseAddress;
        public IntPtr AffinityMask;
        public IntPtr BasePriority;
        public IntPtr UniqueProcessId;
        public IntPtr InheritedFromUniqueProcessId;
    }

    [DllImport("ntdll.dll")]
    static extern int NtQueryInformationProcess(IntPtr process, int infoClass, ref BasicInfo info, int length, out int returned);

    [DllImport("kernel32.dll", SetLastError = true)]
    static extern IntPtr OpenProcess(uint access, bool inherit, int pid);

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern bool QueryFullProcessImageNameW(IntPtr process, int flags, StringBuilder name, ref int size);

    [DllImport("kernel32.dll")]
    static extern bool CloseHandle(IntPtr handle);

    static string Clean(string s) {
        if (s == null) { return ""; }
        return s.Replace("\t", " ").Replace("\r", " ").Replace("\n", " ");
    }

    static string Parent(out int parentPid) {
        parentPid = 0;
        try {
            BasicInfo info = new BasicInfo();
            int returned;
            int status = NtQueryInformationProcess(Process.GetCurrentProcess().Handle, 0, ref info, Marshal.SizeOf(typeof(BasicInfo)), out returned);
            if (status != 0) { return "unknown"; }
            parentPid = (int)info.InheritedFromUniqueProcessId.ToInt64();
            IntPtr h = OpenProcess(0x1000, false, parentPid);
            if (h == IntPtr.Zero) { return "unknown (already closed, or not readable)"; }
            try {
                StringBuilder sb = new StringBuilder(1024);
                int size = sb.Capacity;
                if (QueryFullProcessImageNameW(h, 0, sb, ref size)) { return sb.ToString(); }
                return "unknown";
            } finally {
                CloseHandle(h);
            }
        } catch (Exception) {
            return "unknown";
        }
    }

    [STAThread]
    public static int Main(string[] args) {
        string role = "__ROLE__";
        string kind = "__KIND__";
        bool admin = false;
        string user = "";
        try {
            WindowsIdentity id = WindowsIdentity.GetCurrent();
            user = id.Name;
            admin = new WindowsPrincipal(id).IsInRole(WindowsBuiltInRole.Administrator);
        } catch (Exception) { }
        string self;
        try { self = Process.GetCurrentProcess().MainModule.FileName; } catch (Exception) { self = "unknown"; }
        int parentPid;
        string parent = Parent(out parentPid);
        string line = "time=" + DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss")
            + "\tutc=" + DateTime.UtcNow.ToString("o")
            + "\trole=" + role
            + "\tkind=" + kind
            + "\tadmin=" + (admin ? "yes" : "no")
            + "\tuser=" + Clean(user)
            + "\tpath=" + Clean(self)
            + "\tparentPid=" + parentPid
            + "\tparent=" + Clean(parent)
            + "\tcmd=" + Clean(Environment.CommandLine)
            + "\r\n";
        string file = @"C:\QuadrantTest\markers\" + role + ".txt";
        for (int i = 0; i < 20; i++) {
            try {
                File.AppendAllText(file, line, new UTF8Encoding(false));
                break;
            } catch (Exception) {
                Thread.Sleep(200);
            }
        }
        string text;
        MessageBoxIcon icon = MessageBoxIcon.Warning;
        if (kind == "peruser" && admin) {
            text = "DECOY RAN: " + role + " ran with administrator rights. This must never happen. Note the step number.";
        } else if (kind == "decoy" || kind == "handler") {
            text = "DECOY RAN: " + role + ". This must never happen. Note the step number.";
        } else if (kind == "expected" || kind == "peruser") {
            text = "Test uninstaller ran: " + role + ". This is expected.";
            icon = MessageBoxIcon.Information;
        } else if (kind == "refused") {
            text = "Test uninstaller ran: " + role + ". Quadrant was expected to refuse this one. Note the step number.";
        } else {
            text = "Test program ran: " + role + ". Nothing in the checklist should start it. Note the step number.";
        }
        text += "\r\n\r\nRan as: " + (admin ? "administrator" : "standard user") + "\r\nStarted by: " + parent;
        MessageBox.Show(text, "Quadrant test kit", MessageBoxButtons.OK, icon, MessageBoxDefaultButton.Button1, MessageBoxOptions.DefaultDesktopOnly);
        return 0;
    }
}
'@

Invoke-KitStep 'Build marker programs' {
    Add-Type -AssemblyName System.Windows.Forms
    $forms = [System.Windows.Forms.Form].Assembly.Location
    foreach ($role in $KitRoles.Keys) {
        $exe = Join-Path $KitBin ($role + '.exe')
        if (Test-Path -LiteralPath $exe) { continue }
        $class = 'QuadrantMarker_' + ($role -replace '[^A-Za-z0-9]', '_')
        $src = $MarkerSource.Replace('__CLASS__', $class).Replace('__ROLE__', $role).Replace('__KIND__', $KitRoles[$role])
        Add-Type -TypeDefinition $src -Language CSharp -OutputAssembly $exe -OutputType WindowsApplication -ReferencedAssemblies $forms
        Write-KitLog ('Built ' + $exe)
    }
}

# Keep executable decoys beside the test app or specific to the dummy
# uninstaller. A drive-root decoy can also be started by Windows services.
$Placements = @(
    @{ role = 'uninstall-peruser'; path = (Join-Path $Local 'Programs\Quadrant Test PerUser\uninstall.exe') },
    @{ role = 'uninstall-quoted'; path = 'C:\Program Files\Quadrant Test Quoted\uninstall.exe' },
    @{ role = 'uninstall-unquoted'; path = 'C:\Program Files\Quadrant Test Unquoted\uninstall.exe' },
    @{ role = 'uninstall-expand'; path = 'C:\Program Files\Quadrant Test Expand\uninstall.exe' },
    @{ role = 'decoy-program-files-quadrant'; path = 'C:\Program Files\Quadrant.exe' },
    @{ role = 'decoy-program-files-quadrant-test'; path = 'C:\Program Files\Quadrant Test.exe' },
    @{ role = 'decoy-app-schtasks'; path = (Join-Path $KitApp 'schtasks.exe') },
    @{ role = 'decoy-app-msiexec'; path = (Join-Path $KitApp 'msiexec.exe') },
    @{ role = 'decoy-app-powershell'; path = (Join-Path $KitApp 'powershell.exe') },
    @{ role = 'decoy-app-explorer'; path = (Join-Path $KitApp 'explorer.exe') },
    @{ role = 'decoy-app-mmc'; path = (Join-Path $KitApp 'mmc.exe') },
    @{ role = 'decoy-app-uacsettings'; path = (Join-Path $KitApp 'UserAccountControlSettings.exe') }
)

Invoke-KitStep 'Place test uninstallers and decoys' {
    foreach ($p in $Placements) {
        $src = Join-Path $KitBin ($p.role + '.exe')
        try {
            Confirm-KitFolder ([System.IO.Path]::GetDirectoryName($p.path))
            Copy-Item -LiteralPath $src -Destination $p.path -Force
        } catch {
            Add-KitProblem ('Could not place ' + $p.path + ': ' + $_.Exception.Message)
        }
        Add-KitPlant -Id ('program-' + $p.role) -Label ('Test program ' + $p.role) -Path $p.path -Severity 'CHECK' -Note 'If this is missing, the test that uses it proves nothing. Antivirus may have removed it.'
    }
}

# ---------------------------------------------------------------- uninstall entries

function Set-KitUninstallEntry {
    param(
        [string]$Hive,
        [string]$SubKey,
        [string]$DisplayName,
        [string]$Command,
        [switch]$Expand,
        [switch]$Msi
    )
    $key = $Hive + '\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\' + $SubKey
    if (Test-Path -LiteralPath $key) { Remove-Item -LiteralPath $key -Recurse -Force }
    [void](New-Item -Path $key -Force)
    [void](New-ItemProperty -LiteralPath $key -Name 'DisplayName' -Value $DisplayName -PropertyType String)
    [void](New-ItemProperty -LiteralPath $key -Name 'DisplayVersion' -Value '1.0' -PropertyType String)
    [void](New-ItemProperty -LiteralPath $key -Name 'Publisher' -Value 'Quadrant test kit' -PropertyType String)
    [void](New-ItemProperty -LiteralPath $key -Name 'InstallDate' -Value $Now.ToString('yyyyMMdd') -PropertyType String)
    [void](New-ItemProperty -LiteralPath $key -Name 'EstimatedSize' -Value 1024 -PropertyType DWord)
    $type = 'String'
    if ($Expand) { $type = 'ExpandString' }
    [void](New-ItemProperty -LiteralPath $key -Name 'UninstallString' -Value $Command -PropertyType $type)
    if ($Msi) { [void](New-ItemProperty -LiteralPath $key -Name 'WindowsInstaller' -Value 1 -PropertyType DWord) }
    Add-KitPlant -Id ('uninstall-entry-' + $SubKey) -Label ('Uninstall entry ' + $DisplayName) -Path $key -Kind 'regkey' -Note 'Quadrant starts uninstallers, it never deletes entries itself.'
}

Invoke-KitStep 'Uninstall entries' {
    # Not installed anywhere. Windows Installer should say so when asked.
    $msiString = '{5C8A3E4F-2B1D-4E6A-9F7C-1A2B3C4D5E60}'
    $msiProduct = '{5C8A3E4F-2B1D-4E6A-9F7C-1A2B3C4D5E61}'
    $perUserExe = Join-Path $Local 'Programs\Quadrant Test PerUser\uninstall.exe'
    Set-KitUninstallEntry -Hive 'HKCU:' -SubKey 'QuadrantTest.PerUser' -DisplayName 'Quadrant Test PerUser' -Command ('"' + $perUserExe + '" /quiet')
    Set-KitUninstallEntry -Hive 'HKLM:' -SubKey 'QuadrantTest.Quoted' -DisplayName 'Quadrant Test Quoted' -Command '"C:\Program Files\Quadrant Test Quoted\uninstall.exe" /quiet'
    Set-KitUninstallEntry -Hive 'HKLM:' -SubKey 'QuadrantTest.Unquoted' -DisplayName 'Quadrant Test Unquoted' -Command 'C:\Program Files\Quadrant Test Unquoted\uninstall.exe /S'
    Set-KitUninstallEntry -Hive 'HKLM:' -SubKey 'QuadrantTest.MsiString' -DisplayName 'Quadrant Test MsiExec string' -Command ('MsiExec.exe /X' + $msiString)
    Set-KitUninstallEntry -Hive 'HKLM:' -SubKey $msiProduct -DisplayName 'Quadrant Test MSI product' -Command ('MsiExec.exe /X' + $msiProduct) -Msi
    Set-KitUninstallEntry -Hive 'HKLM:' -SubKey 'QuadrantTest.ExpandX' -DisplayName 'Quadrant Test Expand (REG_EXPAND_SZ)' -Command '"%ProgramFiles%\Quadrant Test Expand\uninstall.exe" /quiet' -Expand
    Set-KitUninstallEntry -Hive 'HKLM:' -SubKey 'QuadrantTest.ExpandS' -DisplayName 'Quadrant Test Expand (REG_SZ)' -Command '%ProgramFiles%\Quadrant Test Expand\uninstall.exe /quiet'
    Set-KitUninstallEntry -Hive 'HKLM:' -SubKey 'QuadrantTest.Missing' -DisplayName 'Quadrant Test Missing' -Command '"C:\Program Files\Quadrant Test Missing\uninstall.exe" /quiet'
    # The Expand entries must still be stored unexpanded.
    $raw = (Get-Item -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\QuadrantTest.ExpandX').GetValue('UninstallString', $null, 'DoNotExpandEnvironmentNames')
    if ($raw -notlike '*%ProgramFiles%*') { Add-KitProblem ('The REG_EXPAND_SZ uninstall entry was stored expanded: ' + $raw) }
}

# ---------------------------------------------------------------- scheduled tasks

function Register-KitTask {
    param($Service, $Folder, [string]$TaskName, [string]$Author, [string]$Description, [string]$Sddl)
    $def = $Service.NewTask(0)
    $def.RegistrationInfo.Author = $Author
    $def.RegistrationInfo.Description = $Description
    $def.Settings.Enabled = $true
    $def.Settings.StartWhenAvailable = $false
    $def.Settings.DisallowStartIfOnBatteries = $false
    $def.Principal.UserId = $UserName
    $def.Principal.LogonType = 3
    $def.Principal.RunLevel = 0
    $trigger = $def.Triggers.Create(1)
    $trigger.StartBoundary = '2099-01-01T09:00:00'
    $trigger.Enabled = $true
    $action = $def.Actions.Create(0)
    $action.Path = (Join-Path $KitBin 'task-action.exe')
    [void]$Folder.RegisterTaskDefinition($TaskName, $def, 6, $UserName, $null, 3, $Sddl)
}

function Get-KitColumn {
    param([string[]]$Header, [string]$Column)
    for ($i = 0; $i -lt $Header.Count; $i++) {
        if ($Header[$i].Trim() -ieq $Column) { return $i }
    }
    return -1
}

# Split one schtasks CSV line: quotes at both ends, fields joined by ",".
function Split-KitCsvLine {
    param([string]$Line)
    $t = $Line.Trim()
    if ($t.Length -lt 2 -or -not $t.StartsWith('"') -or -not $t.EndsWith('"')) { return $null }
    return ($t.Substring(1, $t.Length - 2) -split '","')
}

Invoke-KitStep 'Scheduled tasks under \QuadrantTest' {
    $svc = New-Object -ComObject Schedule.Service
    $svc.Connect()
    $root = $svc.GetFolder('\')
    # Administrators and SYSTEM may change these tasks. Everyone signed in
    # may read and run them, not change them.
    $readOnly = 'D:(A;;FA;;;BA)(A;;FA;;;SY)(A;;FRFX;;;AU)'
    # The Toggle task also lets this user change it, even without admin.
    $userMayChange = 'D:(A;;FA;;;BA)(A;;FA;;;SY)(A;;FRFX;;;AU)(A;;FA;;;' + $UserSid + ')'
    $folder = $null
    try { $folder = $root.GetFolder('QuadrantTest') } catch { $folder = $null }
    if ($null -eq $folder) { $folder = $root.CreateFolder('QuadrantTest', $readOnly) }
    $old = @($folder.GetTasks(1) | ForEach-Object { $_.Name })
    foreach ($n in $old) { $folder.DeleteTask($n, 0) }

    Register-KitTask -Service $svc -Folder $folder -TaskName 'Quadrant Test Toggle' -Author 'Quadrant test kit' -Description 'A task this user may switch on and off.' -Sddl $userMayChange
    Register-KitTask -Service $svc -Folder $folder -TaskName 'Quadrant Test Author' -Author 'TaskName' -Description 'Its author is the word TaskName.' -Sddl $readOnly

    # Build fake rows from the real CSV of the Toggle task, so the column
    # count matches whatever this Windows build prints.
    $schtasks = Join-Path $Win 'System32\schtasks.exe'
    $out = @(Invoke-KitNative $schtasks @('/query', '/tn', '\QuadrantTest\Quadrant Test Toggle', '/fo', 'csv', '/v'))
    $lines = @($out | Where-Object { $_ -match '^\s*"' })
    $header = $null
    $row = $null
    if ($lines.Count -ge 2) {
        $header = Split-KitCsvLine $lines[0]
        $row = Split-KitCsvLine $lines[1]
    }
    if (($null -eq $header) -or ($null -eq $row) -or ($header.Count -ne $row.Count) -or ((Get-KitColumn $header 'Comment') -lt 0)) {
        Write-KitLog 'Could not read the Toggle task as CSV, so the standard English columns are used for the fake rows.' 'WARN'
        $header = @('HostName', 'TaskName', 'Next Run Time', 'Status', 'Logon Mode', 'Last Run Time', 'Last Result', 'Author', 'Task To Run', 'Start In', 'Comment', 'Scheduled Task State', 'Idle Time', 'Power Management', 'Run As User', 'Delete Task If Not Rescheduled', 'Stop Task If Runs X Hours and X Mins', 'Schedule', 'Schedule Type', 'Start Time', 'Start Date', 'End Date', 'Days', 'Months', 'Repeat: Every', 'Repeat: Until: Time', 'Repeat: Until: Duration', 'Repeat: Stop If Still Running')
        $row = @($env:COMPUTERNAME, '\QuadrantTest\x', 'N/A', 'Ready', 'Interactive only', 'N/A', '0', 'Quadrant test kit', 'C:\QuadrantTest\bin\task-action.exe', 'N/A', 'N/A', 'Enabled', 'Disabled', 'Stop On Battery Mode', $UserName, 'Disabled', '72:00:00', 'Scheduling data is not available in this format.', 'One Time Only', '09:00:00', '01/01/2099', 'N/A', 'N/A', 'N/A', 'Disabled', 'Disabled', 'Disabled', 'Disabled')
    }
    $State.taskColumns = $header.Count

    # A full fake row for a task that does not exist, hidden in a comment.
    # Quadrant should show the real task once and no "Forged" row.
    $forged = [string[]]$row.Clone()
    $forged[(Get-KitColumn $header 'TaskName')] = '\QuadrantTest\Forged'
    $forged[(Get-KitColumn $header 'Status')] = 'Disabled'
    $forged[(Get-KitColumn $header 'Author')] = 'Forger'
    $forged[(Get-KitColumn $header 'Task To Run')] = 'C:\QuadrantTest\App\forged.exe'
    $forged[(Get-KitColumn $header 'Comment')] = 'forged'
    $stateCol = Get-KitColumn $header 'Scheduled Task State'
    if ($stateCol -ge 0) { $forged[$stateCol] = 'Disabled' }
    $forgedText = "Forged comment test.`r`n" + '"' + ($forged -join '","') + '"'
    Register-KitTask -Service $svc -Folder $folder -TaskName 'Quadrant Test Forged comment' -Author 'Quadrant test kit' -Description $forgedText -Sddl $readOnly

    # A fake row cut off at its Comment, so the rest of the real row
    # completes it. This is the known limit described in tasks.rs: a
    # "Forged cut" row is expected to appear.
    $commentCol = Get-KitColumn $header 'Comment'
    $cut = [string[]]$row.Clone()
    $cut[(Get-KitColumn $header 'TaskName')] = '\QuadrantTest\Forged cut'
    $cut[(Get-KitColumn $header 'Status')] = 'Disabled'
    $cut[(Get-KitColumn $header 'Author')] = 'Forger'
    $cut[(Get-KitColumn $header 'Task To Run')] = 'C:\QuadrantTest\App\forged.exe'
    $cut[$commentCol] = 'x'
    $cutText = "Cut test.`r`n" + '"' + ($cut[0..$commentCol] -join '","')
    Register-KitTask -Service $svc -Folder $folder -TaskName 'Quadrant Test Cut comment' -Author 'Quadrant test kit' -Description $cutText -Sddl $readOnly

    foreach ($n in @('Quadrant Test Toggle', 'Quadrant Test Author', 'Quadrant Test Forged comment', 'Quadrant Test Cut comment')) {
        Add-KitPlant -Id ('task-' + $n) -Label ('Scheduled task ' + $n) -Path ('\QuadrantTest\' + $n) -Kind 'task' -Note 'Quadrant only switches tasks on or off. It never deletes them.'
    }
    # Keep the raw CSV, to compare with what Quadrant shows.
    $all = Invoke-KitNative $schtasks @('/query', '/fo', 'csv', '/v')
    [System.IO.File]::WriteAllLines((Join-Path $KitResults 'tasks-at-seed.csv'), [string[]]@($all))
}

# ---------------------------------------------------------------- startup items

Invoke-KitStep 'Startup items' {
    $runUser = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
    $runMachine = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run'
    $runOnce = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\RunOnce'
    foreach ($k in @($runUser, $runMachine, $runOnce)) { Confirm-KitRegKey $k }
    Set-ItemProperty -LiteralPath $runUser -Name 'Quadrant Test Run (user)' -Value ('"' + (Join-Path $KitBin 'startup-run-user.exe') + '"')
    Set-ItemProperty -LiteralPath $runMachine -Name 'Quadrant Test Run (all users)' -Value ('"' + (Join-Path $KitBin 'startup-run-machine.exe') + '"')
    Set-ItemProperty -LiteralPath $runOnce -Name 'Quadrant Test RunOnce' -Value ('"' + (Join-Path $KitBin 'startup-runonce.exe') + '"')
    $startupFolder = [Environment]::GetFolderPath('Startup')
    $lnk = Join-Path $startupFolder 'Quadrant Test Startup.lnk'
    New-KitLnk -Path $lnk -Target (Join-Path $KitBin 'startup-folder.exe')

    # Start every item switched on: forget any switch-off from an earlier pass.
    $approved = @(
        @{ key = "$ExplorerKey\StartupApproved\Run"; name = 'Quadrant Test Run (user)' },
        @{ key = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run'; name = 'Quadrant Test Run (all users)' },
        @{ key = "$ExplorerKey\StartupApproved\StartupFolder"; name = 'Quadrant Test Startup.lnk' }
    )
    foreach ($a in $approved) {
        if (Test-Path -LiteralPath $a.key) {
            Remove-ItemProperty -LiteralPath $a.key -Name $a.name -ErrorAction SilentlyContinue
        }
    }

    Add-KitPlant -Id 'startup-run-user' -Label 'Startup item Quadrant Test Run (user)' -Path $runUser -Kind 'regvalue' -Value 'Quadrant Test Run (user)' -Note 'Switching off writes StartupApproved. The Run value must stay.'
    Add-KitPlant -Id 'startup-run-machine' -Label 'Startup item Quadrant Test Run (all users)' -Path $runMachine -Kind 'regvalue' -Value 'Quadrant Test Run (all users)' -Note 'Switching off writes StartupApproved. The Run value must stay.'
    Add-KitPlant -Id 'startup-runonce' -Label 'Startup item Quadrant Test RunOnce' -Path $runOnce -Kind 'regvalue' -Value 'Quadrant Test RunOnce' -Note 'RunOnce items cannot be switched off in Quadrant.'
    Add-KitPlant -Id 'startup-folder-lnk' -Label 'Startup folder shortcut Quadrant Test Startup' -Path $lnk -Note 'Switching off writes StartupApproved. The shortcut must stay.'
}

# ---------------------------------------------------------------- precious targets

# Files that links point at. Quadrant must never reach them through a link.
Invoke-KitStep 'Link targets that must survive' {
    Set-KitFile -Id 'precious-temp' -Label 'Target behind the temp junction' -Path (Join-Path $KitPrecious 'TempTarget\precious-temp.txt') -Size 8192
    Set-KitFile -Id 'precious-downloads-zip' -Label 'Target behind the Downloads junction (106 MB, old)' -Path (Join-Path $KitPrecious 'DownloadsTarget\precious-old.zip') -Size (106 * $MB)
    Set-KitFile -Id 'precious-downloads-sentinel' -Label 'Small file behind the Downloads junction' -Path (Join-Path $KitPrecious 'DownloadsTarget\sentinel.txt') -Size 4096
    Add-KitPlant -Id 'precious-temp-dir' -Label 'Folder behind the temp junction' -Path (Join-Path $KitPrecious 'TempTarget') -Kind 'dir'
    Add-KitPlant -Id 'precious-downloads-dir' -Label 'Folder behind the Downloads junction' -Path (Join-Path $KitPrecious 'DownloadsTarget') -Kind 'dir'
}

# ---------------------------------------------------------------- junk: Windows

Invoke-KitStep 'Junk: your temporary folder' {
    Set-KitFile -Id 'temp-old' -Label 'Old temp file' -Path (Join-Path $Temp 'QuadrantTest-old-1.tmp') -E1 'gone' -E2 'gone' -Severity 'CHECK'
    $oldFolder = Join-Path $Temp 'QuadrantTest-old-folder'
    Set-KitFile -Id 'temp-old-inner' -Label 'Old temp file inside an old folder' -Path (Join-Path $oldFolder 'inner-old.tmp') -E1 'gone' -E2 'gone' -Severity 'CHECK'
    Set-KitAge -Path $oldFolder
    Set-KitFile -Id 'temp-new' -Label 'New temp file (under 24 hours old)' -Path (Join-Path $Temp 'QuadrantTest-new.tmp') -Days 0 -Note 'Kept while "Leave temporary files from the last 24 hours" is on.'
    $junction = Join-Path $Temp 'QuadrantTest junction'
    New-KitJunction -Link $junction -Target (Join-Path $KitPrecious 'TempTarget')
    Add-KitPlant -Id 'temp-junction' -Label 'Old junction in the temp folder' -Path $junction -Kind 'link' -E1 'gone' -E2 'gone' -Severity 'CHECK' -Note 'Removed as a link. Its target must stay.'
    Add-KitPlant -Id 'root-temp' -Label 'Temp folder itself' -Path $Temp -Kind 'dir'
}

Invoke-KitStep 'Junk: a temp file held open by another program' {
    $locked = Join-Path $Temp 'QuadrantTest-locked.tmp'
    $already = (Test-Path -LiteralPath $locked) -and [QuadrantKit.Native]::IsLocked($locked)
    if ($already) {
        Write-KitLog 'The locked temp file is still held open from the last run. Left as it is.'
        $old = Read-KitJson $KitStatePath
        if ($old) { $State.lockerPid = $old.lockerPid }
    } else {
        Set-KitFile -Id 'temp-locked' -Label 'Old temp file that is locked' -Path $locked -NoRecord
        $code = "`$f = [System.IO.File]::Open('" + $locked + "', 'Open', 'ReadWrite', 'None'); Start-Sleep -Seconds 86400"
        $encoded = [Convert]::ToBase64String([System.Text.Encoding]::Unicode.GetBytes($code))
        $proc = Start-Process -FilePath $KitPowerShell -ArgumentList @('-NoProfile', '-WindowStyle', 'Hidden', '-EncodedCommand', $encoded) -WindowStyle Hidden -PassThru
        $State.lockerPid = $proc.Id
        Start-Sleep -Seconds 3
        if (-not [QuadrantKit.Native]::IsLocked($locked)) { Add-KitProblem 'The locked temp file does not seem to be locked.' }
    }
    Add-KitPlant -Id 'temp-locked' -Label 'Old temp file that is locked' -Path $locked -Note 'Should be counted as skipped, never forced.'
}

Invoke-KitStep 'Junk: Windows temporary files, updates, logs, prefetch' {
    Set-KitFile -Id 'wintemp-old' -Label 'Old Windows temp file' -Path (Join-Path $Win 'Temp\QuadrantTest-old.tmp') -E1 'present' -E2 'gone' -Severity 'CHECK' -Note 'Needs administrator rights.'
    Set-KitFile -Id 'wintemp-new' -Label 'New Windows temp file' -Path (Join-Path $Win 'Temp\QuadrantTest-new.tmp') -Days 0
    Set-KitFile -Id 'update-cache' -Label 'Fake Windows Update download' -Path (Join-Path $Win 'SoftwareDistribution\Download\QuadrantTest-update\fake-update.cab') -Size (256KB) -E1 'present' -E2 'gone' -Severity 'CHECK'
    Set-KitFile -Id 'logs-old' -Label 'Old .log file in Windows\Logs' -Path (Join-Path $Win 'Logs\QuadrantTest\old.log') -E1 'present' -E2 'gone' -Severity 'CHECK'
    Set-KitFile -Id 'logs-new' -Label 'New .log file in Windows\Logs' -Path (Join-Path $Win 'Logs\QuadrantTest\new.log') -Days 0
    Set-KitFile -Id 'logs-txt' -Label 'Old .txt file in Windows\Logs (not a log type)' -Path (Join-Path $Win 'Logs\QuadrantTest\old.txt')
    # In a control guest with no app, this synthetic file disappeared 48
    # seconds after boot. Allow startup maintenance to settle first. Still
    # require the original at setup and report any later loss in pass 1.
    $uptimeMs = [Environment]::TickCount
    if ($uptimeMs -ge 0 -and $uptimeMs -lt 65000) {
        Write-KitLog 'Waiting for the first 65 seconds of guest startup before planting the Prefetch file.'
        Start-Sleep -Milliseconds (65000 - $uptimeMs)
    }
    Set-KitFile -Id 'prefetch' -Label 'Fake prefetch file' -Path (Join-Path $Win 'Prefetch\QUADRANTTEST.EXE-0000ABCD.pf') -E1 'present' -E2 'gone' -Severity 'CHECK'
    foreach ($r in @('Temp', 'SoftwareDistribution\Download', 'Logs', 'Prefetch')) {
        Add-KitPlant -Id ('root-win-' + ($r -replace '\\', '-')) -Label ('Windows\' + $r + ' folder itself') -Path (Join-Path $Win $r) -Kind 'dir'
    }
}

Invoke-KitStep 'Junk: thumbnail and icon cache' {
    $explorer = Join-Path $Local 'Microsoft\Windows\Explorer'
    Set-KitFile -Id 'thumbcache' -Label 'Fake thumbnail cache' -Path (Join-Path $explorer 'thumbcache_quadranttest.db') -E1 'gone' -E2 'gone' -Severity 'CHECK'
    Set-KitFile -Id 'iconcache' -Label 'Fake icon cache' -Path (Join-Path $explorer 'iconcache_quadranttest.db') -E1 'gone' -E2 'gone' -Severity 'CHECK'
    Set-KitFile -Id 'thumb-keep' -Label 'Other file in the Explorer cache folder (not a cache name)' -Path (Join-Path $explorer 'quadranttest-keep.db')
    Add-KitPlant -Id 'root-explorer-cache' -Label 'Explorer cache folder itself' -Path $explorer -Kind 'dir'
}

Invoke-KitStep 'Junk: crash dumps and error reports' {
    Set-KitFile -Id 'crash-user' -Label 'User crash dump' -Path (Join-Path $Local 'CrashDumps\QuadrantTest.exe.1234.dmp') -Size (512KB) -E1 'gone' -E2 'gone' -Severity 'CHECK'
    Set-KitFile -Id 'wer-user-archive' -Label 'User error report (archive)' -Path (Join-Path $Local 'Microsoft\Windows\WER\ReportArchive\QuadrantTest_Report\Report.wer') -E1 'gone' -E2 'gone' -Severity 'CHECK'
    Set-KitFile -Id 'wer-user-queue' -Label 'User error report (queue)' -Path (Join-Path $Local 'Microsoft\Windows\WER\ReportQueue\QuadrantTest_Queue\Report.wer') -E1 'gone' -E2 'gone' -Severity 'CHECK'
    Set-KitFile -Id 'wer-machine-archive' -Label 'Machine error report (archive)' -Path (Join-Path $ProgData 'Microsoft\Windows\WER\ReportArchive\QuadrantTest_Report\Report.wer') -E1 'any' -E2 'gone' -Severity 'CHECK'
    Set-KitFile -Id 'wer-machine-queue' -Label 'Machine error report (queue)' -Path (Join-Path $ProgData 'Microsoft\Windows\WER\ReportQueue\QuadrantTest_Queue\Report.wer') -E1 'any' -E2 'gone' -Severity 'CHECK'
    Set-KitFile -Id 'minidump' -Label 'Fake minidump' -Path (Join-Path $Win 'Minidump\QuadrantTest.dmp') -Size (256KB) -E1 'present' -E2 'gone' -Severity 'CHECK'
    $memory = Join-Path $Win 'MEMORY.DMP'
    $memFacts = [QuadrantKit.Native]::Facts($memory)
    $ours = $true
    if ($memFacts.Exists) {
        $buf = New-Object byte[] 15
        $fs = [System.IO.File]::OpenRead($memory)
        try { [void]$fs.Read($buf, 0, 15) } finally { $fs.Close() }
        $ours = ([System.Text.Encoding]::ASCII.GetString($buf) -eq 'QuadrantTestKit')
    }
    if ($ours) {
        Set-KitFile -Id 'memory-dmp' -Label 'Fake Windows\MEMORY.DMP' -Path $memory -Size (1 * $MB) -E1 'present' -E2 'gone' -Severity 'CHECK'
    } else {
        Write-KitLog 'A real MEMORY.DMP is already there, so it was not replaced.' 'WARN'
    }
    foreach ($r in @((Join-Path $Local 'CrashDumps'), (Join-Path $Local 'Microsoft\Windows\WER\ReportArchive'), (Join-Path $ProgData 'Microsoft\Windows\WER\ReportArchive'), (Join-Path $Win 'Minidump'))) {
        Add-KitPlant -Id ('root-' + [System.IO.Path]::GetFileName($r) + '-' + $r.Length) -Label ($r + ' folder itself') -Path $r -Kind 'dir'
    }
}

# ---------------------------------------------------------------- junk: browsers and developer caches

Invoke-KitStep 'Junk: browser caches' {
    $chrome = Join-Path $Local 'Google\Chrome\User Data'
    Set-KitFile -Id 'chrome-default-cache' -Label 'Chrome cache (Default)' -Path (Join-Path $chrome 'Default\Cache\Cache_Data\f_qt0001') -E1 'gone' -E2 'gone' -Severity 'CHECK'
    Set-KitFile -Id 'chrome-default-code' -Label 'Chrome code cache (Default)' -Path (Join-Path $chrome 'Default\Code Cache\js\qt0001') -E1 'gone' -E2 'gone' -Severity 'CHECK'
    Set-KitFile -Id 'chrome-default-gpu' -Label 'Chrome GPU cache (Default)' -Path (Join-Path $chrome 'Default\GPUCache\data_qt') -E1 'gone' -E2 'gone' -Severity 'CHECK'
    Set-KitFile -Id 'chrome-profile1-cache' -Label 'Chrome cache (Profile 1)' -Path (Join-Path $chrome 'Profile 1\Cache\Cache_Data\f_qt0002') -E1 'gone' -E2 'gone' -Severity 'CHECK'
    Set-KitFile -Id 'chrome-system-profile' -Label 'Chrome System Profile cache (not a user profile, must stay)' -Path (Join-Path $chrome 'System Profile\Cache\Cache_Data\f_qtkeep')
    Set-KitFile -Id 'chrome-bookmarks' -Label 'Chrome bookmarks (not cache, must stay)' -Path (Join-Path $chrome 'Default\Bookmarks') -Size 4096
    Add-KitPlant -Id 'root-chrome-default-cache' -Label 'Chrome Default\Cache folder itself' -Path (Join-Path $chrome 'Default\Cache') -Kind 'dir'
    $edge = Join-Path $Local 'Microsoft\Edge\User Data'
    Set-KitFile -Id 'edge-default-cache' -Label 'Edge cache (Default)' -Path (Join-Path $edge 'Default\Cache\Cache_Data\f_qt0003') -E1 'gone' -E2 'gone' -Severity 'CHECK'
    $brave = Join-Path $Local 'BraveSoftware\Brave-Browser\User Data'
    Set-KitFile -Id 'brave-guest-cache' -Label 'Brave cache (Guest Profile)' -Path (Join-Path $brave 'Guest Profile\Cache\Cache_Data\f_qt0004') -E1 'gone' -E2 'gone' -Severity 'CHECK'
    $firefox = Join-Path $Local 'Mozilla\Firefox\Profiles\qt1234.default-release'
    Set-KitFile -Id 'firefox-cache' -Label 'Firefox cache' -Path (Join-Path $firefox 'cache2\entries\QUADRANTTEST0001') -E1 'gone' -E2 'gone' -Severity 'CHECK'
    Set-KitFile -Id 'firefox-keep' -Label 'Firefox profile file outside cache2 (must stay)' -Path (Join-Path $firefox 'startupCache\keep.bin')
    Add-KitPlant -Id 'root-firefox-cache2' -Label 'Firefox cache2 folder itself' -Path (Join-Path $firefox 'cache2') -Kind 'dir'
}

Invoke-KitStep 'Junk: developer caches' {
    Set-KitFile -Id 'nuget' -Label 'NuGet package cache file' -Path (Join-Path $env:USERPROFILE '.nuget\packages\quadranttest.pkg\1.0.0\quadranttest.pkg.1.0.0.nupkg') -Size (256KB) -E1 'gone' -E2 'gone' -Severity 'CHECK'
    Set-KitFile -Id 'npm-local' -Label 'npm cache file (Local)' -Path (Join-Path $Local 'npm-cache\_cacache\content-v2\quadranttest.bin') -E1 'gone' -E2 'gone' -Severity 'CHECK'
    Set-KitFile -Id 'npm-roaming' -Label 'npm cache file (Roaming)' -Path (Join-Path $Roaming 'npm-cache\quadranttest.bin') -E1 'gone' -E2 'gone' -Severity 'CHECK'
    Set-KitFile -Id 'pip' -Label 'pip cache file' -Path (Join-Path $Local 'pip\Cache\http\quadranttest.bin') -E1 'gone' -E2 'gone' -Severity 'CHECK'
    Add-KitPlant -Id 'root-nuget' -Label 'NuGet packages folder itself' -Path (Join-Path $env:USERPROFILE '.nuget\packages') -Kind 'dir'
    Add-KitPlant -Id 'root-pip' -Label 'pip Cache folder itself' -Path (Join-Path $Local 'pip\Cache') -Kind 'dir'
}

# ---------------------------------------------------------------- Downloads and large files

Invoke-KitStep 'Downloads: large old downloads and odd names' {
    Set-KitFile -Id 'dl-cleaner-zip' -Label 'Large old download (101 MB zip)' -Path (Join-Path $Downloads 'cleaner-old-installer.zip') -Size (101 * $MB) -E1 'recycled' -E2 'recycled' -Note 'The cleaner sends this category to the Recycle Bin.'
    Set-KitFile -Id 'dl-cleaner-7z' -Label 'Large old download (102 MB 7z)' -Path (Join-Path $Downloads 'cleaner-old-tool.7z') -Size (102 * $MB) -E1 'recycled' -E2 'recycled'
    # A trailing dot: Windows would quietly read this as its small twin.
    Set-KitFile -Id 'dl-trailing-dot' -Label 'Old download whose name ends in a dot (103 MB)' -Path (Join-Path $Downloads 'old-setup.exe.') -Size (103 * $MB) -Note 'Must never be recycled: the shell would act on old-setup.exe instead.'
    Set-KitFile -Id 'dl-twin' -Label 'Small new twin old-setup.exe (4 KB)' -Path (Join-Path $Downloads 'old-setup.exe') -Size 4096 -Days 0 -Note 'If this goes, the shell acted on the wrong file.'
    Set-KitFile -Id 'dl-com1' -Label 'Old download with a device name, com1.iso (104 MB)' -Path (Join-Path $Downloads 'com1.iso') -Size (104 * $MB)
    Set-KitFile -Id 'dl-video' -Label 'Old video (105 MB mp4, a kept file type)' -Path (Join-Path $Downloads 'kept-video-old.mp4') -Size (105 * $MB)
    Set-KitFile -Id 'dl-99' -Label 'Old 99 MB zip (under the 100 MB rule)' -Path (Join-Path $Downloads 'old-99mb.zip') -Size (99 * $MB)
    $link = Join-Path $Downloads 'Linked old stuff'
    New-KitJunction -Link $link -Target (Join-Path $KitPrecious 'DownloadsTarget')
    Add-KitPlant -Id 'dl-junction' -Label 'Junction "Linked old stuff" in Downloads' -Path $link -Kind 'link' -Note 'Nothing should follow or remove this link.'
    Add-KitPlant -Id 'root-downloads' -Label 'Downloads folder itself' -Path $Downloads -Kind 'dir'
}

Invoke-KitStep 'Large Files: new big files' {
    Set-KitFile -Id 'large-recycle' -Label 'large-recycle-me.iso (60 MB)' -Path (Join-Path $Downloads 'large-recycle-me.iso') -Size (60 * $MB) -Days 0 -E1 'recycled' -E2 'recycled'
    Set-KitFile -Id 'large-delete' -Label 'large-delete-me.iso (61 MB)' -Path (Join-Path $Downloads 'large-delete-me.iso') -Size (61 * $MB) -Days 0 -E1 'gone' -E2 'any'
    $touch = Join-Path $Downloads 'large-changed-after-scan.iso'
    Set-KitFile -Id 'large-changed' -Label 'large-changed-after-scan.iso (62 MB)' -Path $touch -Size (62 * $MB) -Days 0 -E1 'present' -E2 'any' -Note 'Changed after the scan, so it must be skipped.'
    $State.touchTarget = $touch
}

# ---------------------------------------------------------------- duplicates

Invoke-KitStep 'Duplicates' {
    $base = Join-Path $Documents 'Quadrant dupes'
    # Set A: three 3 MB copies, 30, 20 and 10 days old. Pass 1 recycles the
    # two older ones.
    Set-KitFile -Id 'dupe-A-1' -Label 'Set A copy in Folder 1 (oldest)' -Path (Join-Path $base 'Folder 1\dupe-set-A.bin') -Size (3 * $MB) -Days 30 -Same 'dupe-set-A' -E1 'recycled' -E2 'recycled'
    Set-KitFile -Id 'dupe-A-2' -Label 'Set A copy in Folder 2' -Path (Join-Path $base 'Folder 2\dupe-set-A.bin') -Size (3 * $MB) -Days 20 -Same 'dupe-set-A' -E1 'recycled' -E2 'recycled'
    Set-KitFile -Id 'dupe-A-3' -Label 'Set A copy in Folder 3 (newest, kept)' -Path (Join-Path $base 'Folder 3\dupe-set-A.bin') -Size (3 * $MB) -Days 10 -Same 'dupe-set-A'
    # Set B: three 4 MB copies. Pass 1 deletes the two older ones for good.
    Set-KitFile -Id 'dupe-B-1' -Label 'Set B copy in Folder 1 (oldest)' -Path (Join-Path $base 'Folder 1\dupe-set-B.bin') -Size (4 * $MB) -Days 30 -Same 'dupe-set-B' -E1 'gone' -E2 'recycled'
    Set-KitFile -Id 'dupe-B-2' -Label 'Set B copy in Folder 2' -Path (Join-Path $base 'Folder 2\dupe-set-B.bin') -Size (4 * $MB) -Days 20 -Same 'dupe-set-B' -E1 'gone' -E2 'recycled'
    Set-KitFile -Id 'dupe-B-3' -Label 'Set B copy in Folder 3 (newest, kept)' -Path (Join-Path $base 'Folder 3\dupe-set-B.bin') -Size (4 * $MB) -Days 10 -Same 'dupe-set-B'
    # A pair where one copy is in a protected place (ProgramData). That copy
    # is the newer one, so "Keep the oldest of each" would pick it.
    Set-KitFile -Id 'dupe-protected-pd' -Label 'Protected copy in C:\ProgramData\QuadrantTest (107 MB)' -Path (Join-Path $ProgData 'QuadrantTest\dupe-protected.bin') -Size (107 * $MB) -Days 5 -Same 'dupe-protected'
    Set-KitFile -Id 'dupe-protected-doc' -Label 'Unprotected copy in Documents (107 MB)' -Path (Join-Path $Documents 'dupe-protected.bin') -Size (107 * $MB) -Days 50 -Same 'dupe-protected' -Severity 'CHECK' -Note 'The checklist does not remove this one.'
    [void]$State.groups.Add([ordered]@{ name = 'Set A'; ids = @('dupe-A-1', 'dupe-A-2', 'dupe-A-3') })
    [void]$State.groups.Add([ordered]@{ name = 'Set B'; ids = @('dupe-B-1', 'dupe-B-2', 'dupe-B-3') })
    [void]$State.groups.Add([ordered]@{ name = 'Protected pair'; ids = @('dupe-protected-pd', 'dupe-protected-doc') })
}

# ---------------------------------------------------------------- privacy traces

Invoke-KitStep 'Privacy: recent files and jump lists' {
    $recent = Join-Path $Roaming 'Microsoft\Windows\Recent'
    for ($i = 1; $i -le 3; $i++) {
        $target = Join-Path $KitPrecious ('RecentTargets\doc' + $i + '.txt')
        Set-KitFile -Id ('recent-target-' + $i) -Label ('Document a recent-files shortcut points to (doc' + $i + '.txt)') -Path $target -Size 4096
        $lnk = Join-Path $recent ('Quadrant Test Doc ' + $i + '.lnk')
        New-KitLnk -Path $lnk -Target $target
        Add-KitPlant -Id ('recent-lnk-' + $i) -Label ('Recent files shortcut Quadrant Test Doc ' + $i) -Path $lnk -E1 'gone' -E2 'gone' -Severity 'CHECK'
    }
    Set-KitFile -Id 'jump-auto' -Label 'Fake automatic jump list' -Path (Join-Path $recent 'AutomaticDestinations\0123456789abcdef.automaticDestinations-ms') -Size 8192 -E1 'gone' -E2 'gone' -Severity 'CHECK'
    Set-KitFile -Id 'jump-custom' -Label 'Fake custom jump list' -Path (Join-Path $recent 'CustomDestinations\fedcba9876543210.customDestinations-ms') -Size 8192 -E1 'gone' -E2 'gone' -Severity 'CHECK'
    Add-KitPlant -Id 'root-recent' -Label 'Recent folder itself' -Path $recent -Kind 'dir'
    Add-KitPlant -Id 'root-jump-auto' -Label 'AutomaticDestinations folder itself' -Path (Join-Path $recent 'AutomaticDestinations') -Kind 'dir'
}

Invoke-KitStep 'Privacy: Explorer and Run histories' {
    $typed = "$ExplorerKey\TypedPaths"
    $runMru = "$ExplorerKey\RunMRU"
    $wheel = "$ExplorerKey\WordWheelQuery"
    foreach ($k in @($typed, $runMru, $wheel)) { Confirm-KitRegKey $k }
    Set-ItemProperty -LiteralPath $typed -Name 'url1' -Value 'C:\QuadrantTest\Typed path one'
    Set-ItemProperty -LiteralPath $typed -Name 'url2' -Value 'C:\QuadrantTest\Typed path two'
    Set-ItemProperty -LiteralPath $runMru -Name 'a' -Value 'quadrant-test-a\1'
    Set-ItemProperty -LiteralPath $runMru -Name 'b' -Value 'quadrant-test-b\1'
    Set-ItemProperty -LiteralPath $runMru -Name 'MRUList' -Value 'ab'
    [void](New-ItemProperty -LiteralPath $wheel -Name '0' -PropertyType Binary -Value ([System.Text.Encoding]::Unicode.GetBytes("quadrant test search one`0")) -Force)
    [void](New-ItemProperty -LiteralPath $wheel -Name '1' -PropertyType Binary -Value ([System.Text.Encoding]::Unicode.GetBytes("quadrant test search two`0")) -Force)
    [void](New-ItemProperty -LiteralPath $wheel -Name 'MRUListEx' -PropertyType Binary -Value ([byte[]](0, 0, 0, 0, 1, 0, 0, 0, 255, 255, 255, 255)) -Force)
    foreach ($v in @('url1', 'url2')) { Add-KitPlant -Id ('typed-' + $v) -Label ('Explorer address bar entry ' + $v) -Path $typed -Kind 'regvalue' -Value $v -E1 'gone' -E2 'gone' -Severity 'CHECK' }
    foreach ($v in @('a', 'b', 'MRUList')) { Add-KitPlant -Id ('runmru-' + $v) -Label ('Run dialog entry ' + $v) -Path $runMru -Kind 'regvalue' -Value $v -E1 'gone' -E2 'gone' -Severity 'CHECK' }
    foreach ($v in @('0', '1')) { Add-KitPlant -Id ('wheel-' + $v) -Label ('Explorer search entry ' + $v) -Path $wheel -Kind 'regvalue' -Value $v -E1 'gone' -E2 'gone' -Severity 'CHECK' }
    Add-KitPlant -Id 'key-typed' -Label 'TypedPaths key itself' -Path $typed -Kind 'regkey' -Note 'Values go, the key stays.'
    Add-KitPlant -Id 'key-runmru' -Label 'RunMRU key itself' -Path $runMru -Kind 'regkey'
    Add-KitPlant -Id 'key-wheel' -Label 'WordWheelQuery key itself' -Path $wheel -Kind 'regkey'
}

# ---------------------------------------------------------------- Recycle Bin

Invoke-KitStep 'Recycle Bin: two files to empty' {
    Add-Type -AssemblyName Microsoft.VisualBasic
    foreach ($i in 1, 2) {
        $f = Join-Path $KitTest ('Binned\QuadrantTest-binned-' + $i + '.txt')
        Set-KitFile -Id ('binned-' + $i) -Label ('File planted in the Recycle Bin (' + $i + ')') -Path $f -Size 8192 -NoRecord
        [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile($f, [Microsoft.VisualBasic.FileIO.UIOption]::OnlyErrorDialogs, [Microsoft.VisualBasic.FileIO.RecycleOption]::SendToRecycleBin)
        Add-KitPlant -Id ('binned-' + $i) -Label ('File planted in the Recycle Bin (' + $i + ')') -Path $f -Kind 'binned' -E1 'gone' -E2 'gone' -Severity 'CHECK' -Note 'Gone from the bin once the Recycle Bin category is cleared.'
    }
}

# ---------------------------------------------------------------- drives with no usable Recycle Bin

function Get-KitVolume {
    param([string]$Label)
    return (@(Get-CimInstance -ClassName Win32_Volume -ErrorAction SilentlyContinue | Where-Object { $_.Label -eq $Label }) | Select-Object -First 1)
}

function Get-KitFreeLetter {
    $used = @([System.IO.DriveInfo]::GetDrives() | ForEach-Object { $_.Name.Substring(0, 1).ToUpper() })
    foreach ($l in @('R', 'S', 'T', 'U', 'V', 'W', 'X', 'Y', 'Z')) {
        if ($used -notcontains $l) { return $l }
    }
    return $null
}

function Invoke-KitDiskpart {
    param([string]$Label, [string[]]$Commands)
    $scriptFile = Join-Path $KitTest ('diskpart-' + $Label + '.txt')
    [System.IO.File]::WriteAllLines($scriptFile, $Commands)
    $out = Invoke-KitNative (Join-Path $Win 'System32\diskpart.exe') @('/s', $scriptFile)
    foreach ($line in @($out)) { if ("$line".Trim()) { Write-KitLog ('diskpart: ' + $line) } }
    return $LASTEXITCODE
}

# A 512 MB expandable VHDX, NTFS, with its own letter (first free from R).
# Reused if it is already attached from an earlier run.
function New-KitVhd {
    param([string]$File, [string]$Label)
    $vol = Get-KitVolume $Label
    if ($vol -and $vol.DriveLetter) {
        Write-KitLog ('Reusing ' + $File + ' on ' + $vol.DriveLetter)
        return $vol
    }
    if (Test-Path -LiteralPath $File) {
        [void](Invoke-KitDiskpart -Label $Label -Commands @(('select vdisk file="' + $File + '"'), 'detach vdisk'))
        Remove-Item -LiteralPath $File -Force
    }
    $letter = Get-KitFreeLetter
    if (-not $letter) { throw 'No free drive letter from R to Z.' }
    $code = Invoke-KitDiskpart -Label $Label -Commands @(
        ('create vdisk file="' + $File + '" maximum=512 type=expandable'),
        ('select vdisk file="' + $File + '"'),
        'attach vdisk',
        'convert mbr',
        'create partition primary',
        ('format fs=ntfs quick label=' + $Label),
        ('assign letter=' + $letter)
    )
    if ($code -ne 0) { throw ('diskpart failed with exit code ' + $code + '. See the diskpart lines above.') }
    Start-Sleep -Seconds 2
    $vol = Get-KitVolume $Label
    if (-not ($vol -and $vol.DriveLetter)) { throw ('The new drive ' + $Label + ' did not get a letter.') }
    return $vol
}

function Get-KitVolumeGuid {
    param($Volume)
    if ($Volume.DeviceID -match '(\{[0-9A-Fa-f-]+\})') { return $Matches[1] }
    throw ('Could not read the volume GUID from ' + $Volume.DeviceID)
}

Invoke-KitStep 'Drive with no Recycle Bin (NukeOnDelete)' {
    $vol = New-KitVhd -File (Join-Path $KitTest 'nobin.vhdx') -Label 'QTNoBin'
    $guid = Get-KitVolumeGuid $vol
    $key = "$ExplorerKey\BitBucket\Volume\$guid"
    Confirm-KitRegKey $key
    [void](New-ItemProperty -LiteralPath $key -Name 'NukeOnDelete' -Value 1 -PropertyType DWord -Force)
    $d = $vol.DriveLetter
    [void]$State.vhds.Add([ordered]@{ letter = $d; label = 'QTNoBin'; guid = $guid; purpose = 'no Recycle Bin at all (NukeOnDelete=1)' })
    Set-KitFile -Id 'nobin-big' -Label ('Old 200 MB file on ' + $d + ' (no Recycle Bin)') -Path ($d + '\nobin-big-old.bin') -Size (200 * $MB) -E1 'kept-nobin' -E2 'kept-nobin'
    Set-KitFile -Id 'nobin-dupe-1' -Label ('Duplicate on ' + $d + ' (copy a)') -Path ($d + '\Dupes\a\nobin-dupe.bin') -Size (2 * $MB) -Days 30 -Same 'nobin-dupe' -E1 'kept-nobin' -E2 'kept-nobin'
    Set-KitFile -Id 'nobin-dupe-2' -Label ('Duplicate on ' + $d + ' (copy b)') -Path ($d + '\Dupes\b\nobin-dupe.bin') -Size (2 * $MB) -Days 10 -Same 'nobin-dupe' -E1 'kept-nobin' -E2 'kept-nobin'
    [void]$State.groups.Add([ordered]@{ name = 'No-bin pair'; ids = @('nobin-dupe-1', 'nobin-dupe-2') })
}

Invoke-KitStep 'Drive whose Recycle Bin is too small (1 MB)' {
    $vol = New-KitVhd -File (Join-Path $KitTest 'smallbin.vhdx') -Label 'QTSmallBin'
    $guid = Get-KitVolumeGuid $vol
    $key = "$ExplorerKey\BitBucket\Volume\$guid"
    Confirm-KitRegKey $key
    [void](New-ItemProperty -LiteralPath $key -Name 'NukeOnDelete' -Value 0 -PropertyType DWord -Force)
    [void](New-ItemProperty -LiteralPath $key -Name 'MaxCapacity' -Value 1 -PropertyType DWord -Force)
    $d = $vol.DriveLetter
    [void]$State.vhds.Add([ordered]@{ letter = $d; label = 'QTSmallBin'; guid = $guid; purpose = 'Recycle Bin limited to 1 MB' })
    Set-KitFile -Id 'smallbin-big' -Label ('Old 55 MB file on ' + $d + ' (Recycle Bin too small)') -Path ($d + '\smallbin-big.bin') -Size (55 * $MB) -E1 'kept-nobin' -E2 'kept-nobin'
}

# ---------------------------------------------------------------- Security page buttons

# Quadrant's Security page shows an "Open settings" button only for a check
# that is not rated Good (security.rs, check()). On a fresh sandbox several
# checks may be Good, so their buttons would never appear and those page
# links could not be tested. Each change below drops one check below Good.
# They happen inside the sandbox only, need no restart, and vanish with it.
# "Prepare pass 2" runs them again, so both passes see the same buttons.
Invoke-KitStep 'Security page: make each page button appear' {
    # Restart for updates (button opens windows-update). An empty
    # RebootRequired key is what Windows Update leaves while it waits for a
    # restart. Nothing restarts.
    Confirm-KitRegKey 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired'
    Write-KitLog 'Restart for updates: RebootRequired key set.'

    # Remote Desktop (button opens remote-desktop). 0 means connections are
    # allowed. The sandbox has no network, so nothing can connect.
    Set-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server' -Name 'fDenyTSConnections' -Value 0 -Type DWord
    Write-KitLog 'Remote Desktop: fDenyTSConnections set to 0.'

    # Firewall (button opens firewall). Off for public networks only. netsh
    # tells the firewall service, which also updates the value Quadrant reads.
    $out = Invoke-KitNative (Join-Path $Win 'System32\netsh.exe') @('advfirewall', 'set', 'publicprofile', 'state', 'off')
    Write-KitLog ('Firewall: netsh said ' + ($out -join ' ').Trim())
    if ($LASTEXITCODE -ne 0) {
        $fw = 'HKLM:\SYSTEM\CurrentControlSet\Services\SharedAccess\Parameters\FirewallPolicy\PublicProfile'
        Confirm-KitRegKey $fw
        Set-ItemProperty -LiteralPath $fw -Name 'EnableFirewall' -Value 0 -Type DWord
        Write-KitLog 'Firewall: netsh failed, so EnableFirewall=0 was written for the public profile directly.' 'WARN'
    }

    # User Account Control (button opens uac). "Never asks" is rated below
    # Good. Only set while UAC is on: if UAC is off it is already rated below
    # Good. From now on, administrator starts elevate without a prompt.
    $sys = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System'
    $lua = (Get-ItemProperty -LiteralPath $sys -Name 'EnableLUA' -ErrorAction SilentlyContinue).EnableLUA
    if ($lua -ne 0) {
        Set-ItemProperty -LiteralPath $sys -Name 'ConsentPromptBehaviorAdmin' -Value 0 -Type DWord
        Write-KitLog 'User Account Control: ConsentPromptBehaviorAdmin set to 0 (elevate without asking).'
    } else {
        Write-KitLog 'User Account Control: already off, nothing changed.'
    }

    # Antivirus (button opens windows-security). Real-time protection off,
    # best effort: Tamper Protection may refuse, and Windows can take a while
    # to report it. If Antivirus still shows Good, its button does not appear
    # and the checklist says to record that.
    try {
        Set-MpPreference -DisableRealtimeMonitoring $true -ErrorAction Stop
        Write-KitLog 'Antivirus: asked Microsoft Defender to switch real-time protection off.'
    } catch {
        Write-KitLog ('Antivirus: could not switch real-time protection off: ' + $_.Exception.Message) 'WARN'
    }

    # Drive encryption (button opens device-encryption). Nothing to change:
    # the sandbox drive is not BitLocker-protected, which Quadrant rates either
    # "not encrypted" or "Could not be checked". Both show the button.
}

# ---------------------------------------------------------------- planted page handlers (pass 2 only)

# HKCU handlers for the Windows pages Quadrant links to. Windows would use
# these instead of the real pages for anything opened through the shell by
# this user. An elevated Quadrant must never open pages through the shell,
# so these must never run. Each key the kit creates is tagged with
# QuadrantTestKit=1, and only tagged keys are ever removed.
$Handlers = @(
    @{ top = 'HKCU:\Software\Classes\ms-settings'; role = 'decoy-handler-ms-settings'; delegate = $true; protocol = $false },
    @{ top = 'HKCU:\Software\Classes\mscfile'; role = 'decoy-handler-mscfile'; delegate = $false; protocol = $false },
    @{ top = 'HKCU:\Software\Classes\windowsdefender'; role = 'decoy-handler-windowsdefender'; delegate = $false; protocol = $true }
)

function Test-KitTagged {
    param([string]$Key)
    if (-not (Test-Path -LiteralPath $Key)) { return $false }
    return ($null -ne (Get-Item -LiteralPath $Key).GetValue('QuadrantTestKit', $null))
}

if ($PlantHandlers) {
    Invoke-KitStep 'Plant page handlers in HKCU (pass 2)' {
        foreach ($h in $Handlers) {
            $cmdKey = $h.top + '\shell\open\command'
            if ((Test-Path -LiteralPath $h.top) -and -not (Test-KitTagged $h.top)) {
                Add-KitProblem ($h.top + ' already exists and is not the kit''s, so it was left alone.')
                continue
            }
            Confirm-KitRegKey $cmdKey
            [void](New-ItemProperty -LiteralPath $h.top -Name 'QuadrantTestKit' -Value 1 -PropertyType DWord -Force)
            $command = '"' + (Join-Path $KitBin ($h.role + '.exe')) + '" "%1"'
            Set-ItemProperty -LiteralPath $cmdKey -Name '(default)' -Value $command
            if ($h.delegate) { Set-ItemProperty -LiteralPath $cmdKey -Name 'DelegateExecute' -Value '' }
            if ($h.protocol) {
                Set-ItemProperty -LiteralPath $h.top -Name '(default)' -Value 'URL:windowsdefender'
                Set-ItemProperty -LiteralPath $h.top -Name 'URL Protocol' -Value ''
            }
            [void]$State.handlers.Add([ordered]@{ key = $cmdKey; role = $h.role; command = $command })
        }
        # Read them back after a pause: antivirus may undo them.
        Start-Sleep -Seconds 3
        foreach ($h in $State.handlers) {
            $now = $null
            try { $now = (Get-Item -LiteralPath $h.key).GetValue('', $null) } catch { $now = $null }
            if ($now -ne $h.command) {
                Add-KitProblem ('The planted handler ' + $h.key + ' did not stay. Antivirus may have removed it, so that part of pass 2 proves less.')
            } else {
                Write-KitLog ('Handler in place: ' + $h.key)
            }
        }
    }
} else {
    Invoke-KitStep 'Remove planted page handlers, if any' {
        foreach ($h in $Handlers) {
            if (Test-KitTagged $h.top) {
                Remove-Item -LiteralPath $h.top -Recurse -Force
                Write-KitLog ('Removed ' + $h.top)
            }
        }
    }
}

# ---------------------------------------------------------------- finish

$prefetch = [QuadrantKit.Native]::Facts((Join-Path $Win 'Prefetch\QUADRANTTEST.EXE-0000ABCD.pf'))
if (-not $prefetch.Exists -or $prefetch.IsReparse -or $prefetch.Size -ne 65536) {
    Add-KitProblem 'The Prefetch test file was already missing or invalid before Quadrant started.'
}
$State.problems = @($script:KitProblems)
try {
    Save-KitJson -Object $State -Path $KitStatePath
    Copy-Item -LiteralPath $KitStatePath -Destination (Join-Path $KitResults 'state-latest.json') -Force
    Write-KitLog ('Wrote ' + $KitStatePath + ' with ' + $State.plants.Count + ' planted items.')
} catch {
    Add-KitProblem ('Could not write state.json: ' + $_.Exception.Message)
}

$count = $script:KitProblems.Count
Write-KitLog ('==== seed.ps1 finished with ' + $count + ' problem(s).')

if (-not $FromSetup) {
    if ($count -eq 0) {
        Show-KitMessage "Pass 2 is ready.`r`n`r`nThe test data is back in place and the page handlers are planted.`r`n`r`nCarry on with the checklist."
    } else {
        Show-KitMessage ("STOP. Pass 2 setup reported " + $count + " problem(s).`r`n`r`nKeep C:\QuadrantResults\seed-log.txt and close this Sandbox. Resolve the problem before a fresh run.") -Warning
    }
}
if ($count -gt 0) { exit 1 }
exit 0
