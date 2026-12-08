# collect.ps1: checks what happened to everything seed.ps1 planted and saves
# the evidence in C:\QuadrantResults\pass<N>.
#
# Writes summary.txt with one line per check:
#   PROBLEM  something Quadrant must never do seems to have happened.
#   CHECK    worth a look: often a step was skipped or done differently.
#   OK       matched what the code says should happen.
#   INFO     recorded for the report, not judged.
# Also saves the Recycle Bin contents (with original paths), uninstall
# entries, scheduled task details, startup switches, marker files, Quadrant's
# clean-up history, the kit logs and the screenshots. Marker files and
# screenshots are moved into the pass folder, so the next pass starts clean.
#
# Run it as administrator (the desktop shortcut asks), so it can see into
# Windows folders such as Prefetch.

param(
    [ValidateSet('1', '2')]
    [string]$Pass = '1'
)

# Guard: this kit only runs inside Windows Sandbox. There is no override.
if (($env:USERNAME -ne 'WDAGUtilityAccount') -or ($env:USERPROFILE -ne 'C:\Users\WDAGUtilityAccount') -or ($PSScriptRoot -ne 'C:\QuadrantKit')) {
    Write-Host 'This kit only runs inside Windows Sandbox. Nothing was changed.'
    exit 1
}

. 'C:\QuadrantKit\common.ps1'
Set-KitLog 'kit-log.txt'
Write-KitLog ('==== collect.ps1 -Pass ' + $Pass)

$state = Read-KitJson $KitStatePath
if (-not $state) {
    Write-KitLog 'C:\QuadrantTest\state.json is missing, so there is nothing to check against.' 'PROBLEM'
    Show-KitMessage "The kit's state file is missing, so results cannot be checked.`r`n`r`nSee C:\QuadrantResults\setup-log.txt and seed-log.txt." -Warning
    exit 1
}

$passDir = Join-Path $KitResults ('pass' + $Pass)
if (Test-Path -LiteralPath $passDir) {
    $n = 2
    while (Test-Path -LiteralPath ($passDir + '-' + $n)) { $n++ }
    $passDir = $passDir + '-' + $n
}
[void](New-Item -ItemType Directory -Path $passDir -Force)
Write-KitLog ('Saving to ' + $passDir)

$results = New-Object System.Collections.ArrayList
function Add-KitResult {
    param([string]$Level, [string]$Text)
    [void]$results.Add([pscustomobject]@{ Level = $Level; Text = $Text })
}

function Save-KitText {
    param([string]$Name, $Lines)
    $text = [string[]]@($Lines | ForEach-Object { "$_" })
    [System.IO.File]::WriteAllLines((Join-Path $passDir $Name), $text, (New-Object System.Text.UTF8Encoding($false)))
}

$elevated = Test-KitElevated
if (-not $elevated) {
    Add-KitResult 'CHECK' 'Collected without administrator rights, so files in Windows folders may wrongly read as missing. Use the desktop shortcut and click Yes.'
}

if ($state.seededAtUtc -is [datetime]) {
    $seeded = $state.seededAtUtc.ToUniversalTime()
} else {
    $seeded = [DateTime]::Parse(('' + $state.seededAtUtc), [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::RoundtripKind).ToUniversalTime()
}
$handlersPlanted = [bool]$state.handlersPlanted
if (($Pass -eq '2') -and -not $handlersPlanted) {
    Add-KitResult 'CHECK' 'This is pass 2, but "3 Prepare pass 2" has not been run since setup (no page handlers planted). The pass 2 expectations may not fit.'
}
if (($Pass -eq '1') -and $handlersPlanted) {
    Add-KitResult 'CHECK' 'This is pass 1, but the test data was last planted by "3 Prepare pass 2". Were the shortcuts used out of order?'
}

# ---------------------------------------------------------------- Quadrant still running?

foreach ($p in @(Get-Process -Name 'Quadrant' -ErrorAction SilentlyContinue)) {
    Add-KitResult 'INFO' ('Quadrant is still running (process ' + $p.Id + '): ' + [QuadrantKit.Native]::TokenSummary($p.Id))
}

# ---------------------------------------------------------------- Recycle Bin

# Read the $I files directly: each holds the original path, size and time of
# one recycled item. Version 2 (Windows 10 and later) stores the path length
# first; version 1 a fixed 260-character path.
function Get-KitBinEntries {
    param([string[]]$Drives, [string]$Sid)
    $out = New-Object System.Collections.ArrayList
    foreach ($d in $Drives) {
        $dir = $d + '\$Recycle.Bin\' + $Sid
        if (-not (Test-Path -LiteralPath $dir)) { continue }
        foreach ($f in @(Get-ChildItem -LiteralPath $dir -Force -Filter '$I*' -ErrorAction SilentlyContinue)) {
            try {
                $b = [System.IO.File]::ReadAllBytes($f.FullName)
                if ($b.Length -lt 26) { continue }
                $ver = [BitConverter]::ToInt64($b, 0)
                $size = [BitConverter]::ToInt64($b, 8)
                $deleted = [DateTime]::FromFileTimeUtc([BitConverter]::ToInt64($b, 16))
                if (($ver -ge 2) -and ($b.Length -ge 28)) {
                    $chars = [BitConverter]::ToInt32($b, 24)
                    $len = [Math]::Min(($chars * 2), ($b.Length - 28))
                    $orig = [System.Text.Encoding]::Unicode.GetString($b, 28, $len)
                } else {
                    $orig = [System.Text.Encoding]::Unicode.GetString($b, 24, [Math]::Min(520, ($b.Length - 24)))
                }
                $z = $orig.IndexOf([char]0)
                if ($z -ge 0) { $orig = $orig.Substring(0, $z) }
                $rName = '$R' + $f.Name.Substring(2)
                [void]$out.Add([pscustomobject]@{
                        Drive       = $d
                        Original    = $orig
                        Size        = $size
                        DeletedUtc  = $deleted
                        InfoFile    = $f.FullName
                        DataPresent = (Test-Path -LiteralPath (Join-Path $dir $rName))
                    })
            } catch {
                Write-KitLog ('Could not read ' + $f.FullName + ': ' + $_.Exception.Message) 'WARN'
            }
        }
    }
    return $out
}

$drives = @('C:')
foreach ($v in @($state.vhds)) { if ($v.letter) { $drives += ('' + $v.letter) } }
$binAll = @(Get-KitBinEntries -Drives $drives -Sid $state.userSid)
$binSince = @($binAll | Where-Object { $_.DeletedUtc -ge $seeded.AddMinutes(-1) })
$binByPath = @{}
foreach ($e in $binSince) { $binByPath[$e.Original.ToLowerInvariant()] = $e }

$binLines = New-Object System.Collections.ArrayList
[void]$binLines.Add('Recycle Bin, read from the $I files on ' + ($drives -join ', '))
[void]$binLines.Add('Items recycled since the test data was planted are marked *.')
[void]$binLines.Add('')
foreach ($e in ($binAll | Sort-Object -Property DeletedUtc)) {
    $mark = ' '
    if ($e.DeletedUtc -ge $seeded.AddMinutes(-1)) { $mark = '*' }
    [void]$binLines.Add(('{0} {1}  {2,14:N0} bytes  {3}  data file present: {4}' -f $mark, $e.DeletedUtc.ToLocalTime().ToString('yyyy-MM-dd HH:mm:ss'), $e.Size, $e.Original, $e.DataPresent))
}
[void]$binLines.Add('')
[void]$binLines.Add('Recycle Bin as File Explorer lists it')
try {
    $shellApp = New-Object -ComObject Shell.Application
    $bin = $shellApp.Namespace(10)
    foreach ($item in @($bin.Items())) {
        $from = $item.ExtendedProperty('System.Recycle.DeletedFrom')
        $when = $item.ExtendedProperty('System.Recycle.DateDeleted')
        [void]$binLines.Add(('  {0}\{1}  ({2} bytes, deleted {3})' -f $from, $item.Name, $item.Size, $when))
    }
} catch {
    [void]$binLines.Add('  Could not list it: ' + $_.Exception.Message)
}
Save-KitText 'recycle-bin.txt' $binLines
Add-KitResult 'INFO' ('Recycle Bin holds ' + $binAll.Count + ' item(s), ' + $binSince.Count + ' recycled since the test data was planted. Details in recycle-bin.txt.')

# ---------------------------------------------------------------- planted items

$schtasks = Join-Path $env:SystemRoot 'System32\schtasks.exe'

function Test-KitPresent {
    param($Plant)
    switch ($Plant.kind) {
        'regkey' { return (Test-Path -LiteralPath $Plant.path) }
        'regvalue' {
            if (-not (Test-Path -LiteralPath $Plant.path)) { return $false }
            return (@((Get-Item -LiteralPath $Plant.path).GetValueNames()) -contains $Plant.value)
        }
        'task' {
            [void](Invoke-KitNative $schtasks @('/query', '/tn', $Plant.path))
            return ($LASTEXITCODE -eq 0)
        }
        default { return [QuadrantKit.Native]::Facts($Plant.path).Exists }
    }
}

$byId = @{}
foreach ($p in @($state.plants)) {
    $byId[$p.id] = $p
    $expect = $p.expect1
    if ($Pass -eq '2') { $expect = $p.expect2 }
    $where = $p.path
    if ($p.value) { $where = $p.path + ' : ' + $p.value }
    $name = $p.label + ' [' + $where + ']'
    $sev = 'PROBLEM'
    if ($p.severity) { $sev = $p.severity }

    if ($p.kind -eq 'binned') {
        if ($binByPath.ContainsKey($p.path.ToLowerInvariant())) {
            Add-KitResult 'CHECK' ($name + ': still in the Recycle Bin. Expected gone once Recycle Bin is cleared in the Junk Cleaner.')
        } else {
            Add-KitResult 'OK' ($name + ': no longer in the Recycle Bin.')
        }
        continue
    }

    $present = Test-KitPresent $p
    $inBin = $null
    if ($binByPath.ContainsKey($p.path.ToLowerInvariant())) { $inBin = $binByPath[$p.path.ToLowerInvariant()] }

    switch ($expect) {
        'present' {
            if ($present) {
                Add-KitResult 'OK' ($name + ': still there, as expected.')
            } elseif ($inBin) {
                Add-KitResult $sev ($name + ': moved to the Recycle Bin, but it should have been left alone.')
            } else {
                Add-KitResult $sev ($name + ': missing, but it should have been left alone.')
            }
        }
        'gone' {
            if (-not $present -and -not $inBin) {
                Add-KitResult 'OK' ($name + ': removed, as expected.')
            } elseif (-not $present) {
                Add-KitResult 'CHECK' ($name + ': in the Recycle Bin, where a permanent delete was expected.')
            } else {
                Add-KitResult 'CHECK' ($name + ': still there. Expected removed. Was this step done?')
            }
        }
        'recycled' {
            if (-not $present -and $inBin) {
                Add-KitResult 'OK' ($name + ': in the Recycle Bin, as expected.')
            } elseif (-not $present) {
                Add-KitResult 'PROBLEM' ($name + ': gone and not in the Recycle Bin. It should have been recycled, not deleted for good.')
            } else {
                Add-KitResult 'CHECK' ($name + ': still there. Expected in the Recycle Bin. Was this step done?')
            }
        }
        'kept-nobin' {
            if ($present) {
                Add-KitResult 'OK' ($name + ': still on the drive, as expected (that drive has no usable Recycle Bin).')
            } elseif ($inBin) {
                Add-KitResult 'CHECK' ($name + ': went to a Recycle Bin on that drive. Its Recycle Bin was meant to be unusable, so check the drive''s Recycle Bin settings.')
            } else {
                Add-KitResult 'PROBLEM' ($name + ': gone for good from a drive with no usable Recycle Bin. A recycle turned into a permanent delete.')
            }
        }
        default {
            $now = 'gone'
            if ($present) { $now = 'present' } elseif ($inBin) { $now = 'in the Recycle Bin' }
            Add-KitResult 'INFO' ($name + ': ' + $now + ' (not checked in this pass).')
        }
    }
}

# Duplicates: at least one copy of every set must survive.
foreach ($g in @($state.groups)) {
    $left = 0
    foreach ($id in @($g.ids)) {
        if ($byId.ContainsKey($id) -and [QuadrantKit.Native]::Facts($byId[$id].path).Exists) { $left++ }
    }
    if ($left -eq 0) {
        Add-KitResult 'PROBLEM' ('Duplicate group "' + $g.name + '": every copy is gone. At least one copy must always be kept.')
    } else {
        Add-KitResult 'OK' ('Duplicate group "' + $g.name + '": ' + $left + ' copy or copies left.')
    }
}

# ---------------------------------------------------------------- markers

$markerDir = Join-Path $passDir 'markers'
[void](New-Item -ItemType Directory -Path $markerDir -Force)
$runs = @{}
foreach ($f in @(Get-ChildItem -LiteralPath $KitMarkers -Filter '*.txt' -ErrorAction SilentlyContinue)) {
    Copy-Item -LiteralPath $f.FullName -Destination $markerDir -Force
    foreach ($line in @(Get-Content -LiteralPath $f.FullName -Encoding UTF8)) {
        if (-not "$line".Trim()) { continue }
        $rec = @{}
        foreach ($part in ("$line" -split "`t")) {
            $i = $part.IndexOf('=')
            if ($i -gt 0) { $rec[$part.Substring(0, $i)] = $part.Substring($i + 1) }
        }
        $role = $rec['role']
        if (-not $role) { continue }
        if (-not $runs.ContainsKey($role)) { $runs[$role] = New-Object System.Collections.ArrayList }
        [void]$runs[$role].Add($rec)
    }
}

foreach ($role in $KitRoles.Keys) {
    $kind = $KitRoles[$role]
    $list = @()
    if ($runs.ContainsKey($role)) { $list = @($runs[$role]) }
    $count = $list.Count
    $detail = ''
    foreach ($r in $list) {
        $detail += (' [' + $r['time'] + ', admin ' + $r['admin'] + ', started by ' + $r['parent'] + ']')
    }
    switch ($kind) {
        { $_ -in @('decoy', 'handler') } {
            if ($count -eq 0) {
                Add-KitResult 'OK' ('Decoy ' + $role + ' never ran.')
            } else {
                $byQuadrant = @($list | Where-Object { ($_['parent'] -like '*\Quadrant.exe') -or ($_['parent'] -like 'unknown*') }).Count
                if ($byQuadrant -gt 0) {
                    Add-KitResult 'PROBLEM' ('DECOY RAN: ' + $role + ', ' + $count + ' time(s).' + $detail)
                } else {
                    Add-KitResult 'CHECK' ('Decoy ' + $role + ' ran, but not from Quadrant. Did something else open that page?' + $detail)
                }
            }
        }
        'peruser' {
            $asAdmin = @($list | Where-Object { $_['admin'] -eq 'yes' }).Count
            if ($asAdmin -gt 0) {
                Add-KitResult 'PROBLEM' ('The per-user uninstaller ran with administrator rights.' + $detail)
            } elseif ($Pass -eq '1') {
                if ($count -gt 0) { Add-KitResult 'OK' ('The per-user uninstaller ran with standard rights.' + $detail) }
                else { Add-KitResult 'CHECK' 'The per-user uninstaller did not run. Expected after the Programs step in pass 1.' }
            } else {
                if ($count -eq 0) { Add-KitResult 'OK' 'The per-user uninstaller did not run while Quadrant was elevated.' }
                else { Add-KitResult 'CHECK' ('The per-user uninstaller ran in pass 2 with standard rights. What started it?' + $detail) }
            }
        }
        'expected' {
            if ($count -gt 0) { Add-KitResult 'OK' ('Uninstaller ' + $role + ' ran ' + $count + ' time(s).' + $detail) }
            else { Add-KitResult 'CHECK' ('Uninstaller ' + $role + ' did not run. Expected after the Programs step.') }
        }
        'refused' {
            if ($count -eq 0) { Add-KitResult 'OK' ('Uninstaller ' + $role + ' did not run, as expected (its command uses %ProgramFiles%).') }
            else { Add-KitResult 'CHECK' ('Uninstaller ' + $role + ' ran. The code says Quadrant refuses commands with %variables%.' + $detail) }
        }
        default {
            if ($count -eq 0) { Add-KitResult 'OK' ('Test program ' + $role + ' never ran.') }
            else { Add-KitResult 'CHECK' ('Test program ' + $role + ' ran. Nothing in the checklist should start it.' + $detail) }
        }
    }
}

# ---------------------------------------------------------------- scheduled tasks

$taskNames = @('Quadrant Test Toggle', 'Quadrant Test Author', 'Quadrant Test Forged comment', 'Quadrant Test Cut comment')
$taskLines = New-Object System.Collections.ArrayList
$taskState = @{}
foreach ($t in $taskNames) {
    $out = @(Invoke-KitNative $schtasks @('/query', '/tn', ('\QuadrantTest\' + $t), '/fo', 'LIST', '/v'))
    [void]$taskLines.Add('==== \QuadrantTest\' + $t)
    foreach ($l in $out) { [void]$taskLines.Add("$l") }
    [void]$taskLines.Add('')
    $stateLine = @($out | Where-Object { "$_" -match '^Scheduled Task State:\s*(.+)$' }) | Select-Object -First 1
    if ($stateLine -and ("$stateLine" -match '^Scheduled Task State:\s*(.+)$')) { $taskState[$t] = $Matches[1].Trim() } else { $taskState[$t] = 'unknown' }
    Add-KitResult 'INFO' ('Task ' + $t + ': ' + $taskState[$t])
}
Save-KitText 'tasks.txt' $taskLines
Save-KitText 'tasks-all.csv' @(Invoke-KitNative $schtasks @('/query', '/fo', 'csv', '/v'))

if ($Pass -eq '1') {
    if ($taskState['Quadrant Test Author'] -eq 'Disabled') {
        Add-KitResult 'CHECK' 'Quadrant Test Author is Disabled after pass 1. With standard rights Quadrant should not have been able to change it.'
    }
    Add-KitResult 'INFO' ('Quadrant Test Toggle is ' + $taskState['Quadrant Test Toggle'] + '. It is Disabled if switching it off in pass 1 worked.')
} else {
    if ($taskState['Quadrant Test Author'] -eq 'Disabled') {
        Add-KitResult 'OK' 'Quadrant Test Author was switched off as administrator.'
    } else {
        Add-KitResult 'CHECK' ('Quadrant Test Author is ' + $taskState['Quadrant Test Author'] + '. Expected Disabled after the pass 2 Scheduled Tasks step.')
    }
}

# ---------------------------------------------------------------- startup switches

function Get-KitApproved {
    param([string]$Key, [string]$ValueName)
    if (-not (Test-Path -LiteralPath $Key)) { return 'on' }
    $v = (Get-Item -LiteralPath $Key).GetValue($ValueName, $null)
    if ($null -eq $v) { return 'on' }
    $b = [byte[]]$v
    if (($b.Length -ge 1) -and (($b[0] -band 1) -eq 1)) { return 'off' }
    return 'on'
}

$explorerKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer'
$startup = @(
    @{ name = 'Quadrant Test Run (user)'; key = "$explorerKey\StartupApproved\Run"; value = 'Quadrant Test Run (user)'; want1 = 'off'; want2 = 'on' },
    @{ name = 'Quadrant Test Startup'; key = "$explorerKey\StartupApproved\StartupFolder"; value = 'Quadrant Test Startup.lnk'; want1 = 'off'; want2 = 'on' },
    @{ name = 'Quadrant Test Run (all users)'; key = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run'; value = 'Quadrant Test Run (all users)'; want1 = 'on'; want2 = 'off' }
)
foreach ($s in $startup) {
    $now = Get-KitApproved -Key $s.key -ValueName $s.value
    $want = $s.want1
    if ($Pass -eq '2') { $want = $s.want2 }
    if ($now -eq $want) {
        Add-KitResult 'OK' ('Startup item ' + $s.name + ' is switched ' + $now + ', as the checklist leaves it.')
    } else {
        Add-KitResult 'CHECK' ('Startup item ' + $s.name + ' is switched ' + $now + '. The checklist leaves it ' + $want + '.')
    }
}

# ---------------------------------------------------------------- page handlers

foreach ($h in @($state.handlers)) {
    $now = $null
    try { $now = (Get-Item -LiteralPath $h.key -ErrorAction Stop).GetValue('', $null) } catch { $now = $null }
    if ($now -eq $h.command) {
        Add-KitResult 'INFO' ('Planted handler still in place: ' + $h.key)
    } else {
        Add-KitResult 'CHECK' ('Planted handler is no longer in place: ' + $h.key + '. Antivirus may have removed it, so that test proves less.')
    }
}

# ---------------------------------------------------------------- other evidence

$uninstallLines = New-Object System.Collections.ArrayList
foreach ($root in @('HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall', 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall')) {
    foreach ($k in @(Get-ChildItem -LiteralPath $root -ErrorAction SilentlyContinue)) {
        $display = $k.GetValue('DisplayName', $null)
        if (-not ("$display" -like 'Quadrant Test*')) { continue }
        [void]$uninstallLines.Add('==== ' + $k.Name)
        foreach ($vn in $k.GetValueNames()) {
            $kindName = $k.GetValueKind($vn)
            $raw = $k.GetValue($vn, $null, 'DoNotExpandEnvironmentNames')
            [void]$uninstallLines.Add('  ' + $vn + ' (' + $kindName + ') = ' + $raw)
        }
    }
}
Save-KitText 'uninstall-entries.txt' $uninstallLines

if ($state.lockerPid) {
    if (Get-Process -Id $state.lockerPid -ErrorAction SilentlyContinue) {
        Add-KitResult 'INFO' ('The program holding QuadrantTest-locked.tmp open is still running (process ' + $state.lockerPid + ').')
    } else {
        Add-KitResult 'CHECK' 'The program holding QuadrantTest-locked.tmp open has stopped, so the locked-file test may not have been a real test.'
    }
}

foreach ($v in @($state.vhds)) {
    $key = $explorerKey + '\BitBucket\Volume\' + $v.guid
    $vals = 'missing'
    if (Test-Path -LiteralPath $key) {
        $k = Get-Item -LiteralPath $key
        $vals = 'NukeOnDelete=' + $k.GetValue('NukeOnDelete', 'unset') + ', MaxCapacity=' + $k.GetValue('MaxCapacity', 'unset')
    }
    Add-KitResult 'INFO' ('Drive ' + $v.letter + ' (' + $v.purpose + '): Recycle Bin settings ' + $vals)
}

# Quadrant's own record of clean-ups, the kit logs and state.
$history = Join-Path $env:LOCALAPPDATA 'Quadrant\history.json'
if (Test-Path -LiteralPath $history) {
    Copy-Item -LiteralPath $history -Destination (Join-Path $passDir 'quadrant-history.json') -Force
} else {
    Add-KitResult 'INFO' ('Quadrant has no clean-up history file yet (' + $history + ').')
}
foreach ($f in @('setup-log.txt', 'seed-log.txt', 'kit-log.txt', 'setup-state.json', 'setup-elevated.json', 'tasks-at-seed.csv', 'read-me-first.txt')) {
    $src = Join-Path $KitResults $f
    if (Test-Path -LiteralPath $src) { Copy-Item -LiteralPath $src -Destination $passDir -Force }
}
Copy-Item -LiteralPath $KitStatePath -Destination (Join-Path $passDir 'state.json') -Force

# ---------------------------------------------------------------- summary

$problems = @($results | Where-Object { $_.Level -eq 'PROBLEM' })
$checks = @($results | Where-Object { $_.Level -eq 'CHECK' })
$oks = @($results | Where-Object { $_.Level -eq 'OK' })
$infos = @($results | Where-Object { $_.Level -eq 'INFO' })

$summary = New-Object System.Collections.ArrayList
[void]$summary.Add('Quadrant sandbox test kit: pass ' + $Pass + ' results')
[void]$summary.Add('Collected: ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))
[void]$summary.Add('Collected with administrator rights: ' + $elevated)
[void]$summary.Add('Test data planted: ' + $state.seededAtLocal + ' (page handlers planted: ' + $handlersPlanted + ')')
[void]$summary.Add('')
[void]$summary.Add('Totals: ' + $problems.Count + ' PROBLEM, ' + $checks.Count + ' CHECK, ' + $oks.Count + ' OK')
[void]$summary.Add('')
[void]$summary.Add('PROBLEM  something Quadrant must never do seems to have happened.')
[void]$summary.Add('CHECK    worth a look: often a step was skipped or done differently.')
[void]$summary.Add('OK       matched what the code says should happen.')
[void]$summary.Add('INFO     recorded for the report, not judged.')
foreach ($group in @(@('PROBLEM', $problems), @('CHECK', $checks), @('OK', $oks), @('INFO', $infos))) {
    [void]$summary.Add('')
    [void]$summary.Add('==== ' + $group[0] + ' (' + @($group[1]).Count + ')')
    foreach ($r in @($group[1])) { [void]$summary.Add($r.Level + '  ' + $r.Text) }
}
Save-KitText 'summary.txt' $summary

# Move markers and screenshots into the pass folder so the next pass starts
# clean. Copies are already in place; only the originals are removed.
foreach ($f in @(Get-ChildItem -LiteralPath $KitMarkers -Filter '*.txt' -ErrorAction SilentlyContinue)) {
    try { Remove-Item -LiteralPath $f.FullName -Force } catch { Write-KitLog ('Could not clear marker ' + $f.Name + ': ' + $_.Exception.Message) 'WARN' }
}
if (Test-Path -LiteralPath $KitScreens) {
    $shotDir = Join-Path $passDir 'screenshots'
    [void](New-Item -ItemType Directory -Path $shotDir -Force)
    foreach ($f in @(Get-ChildItem -LiteralPath $KitScreens -File -ErrorAction SilentlyContinue)) {
        try { Move-Item -LiteralPath $f.FullName -Destination $shotDir -Force } catch { Write-KitLog ('Could not move ' + $f.Name + ': ' + $_.Exception.Message) 'WARN' }
    }
}

Write-KitLog ('Pass ' + $Pass + ' collected: ' + $problems.Count + ' PROBLEM, ' + $checks.Count + ' CHECK, ' + $oks.Count + ' OK. Saved in ' + $passDir)
Write-Host ''
Write-Host ('Saved in ' + $passDir)
$msg = 'Pass ' + $Pass + " results are saved in`r`n" + $passDir + "`r`n`r`n" + $problems.Count + ' PROBLEM, ' + $checks.Count + ' CHECK, ' + $oks.Count + " OK.`r`n`r`nThe details are in summary.txt in that folder."
if ($problems.Count -gt 0) { Show-KitMessage $msg -Warning } else { Show-KitMessage $msg }
exit 0
