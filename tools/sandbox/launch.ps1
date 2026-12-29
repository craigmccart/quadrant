# launch.ps1: starts C:\QuadrantTest\App\Quadrant.exe with the rights a pass
# needs, and logs what it actually got.
#
#   -Mode Standard  If this script is already elevated (UAC off, or the
#                   desktop runs as administrator), Quadrant is started with
#                   runas /trustlevel:0x20000, which drops the admin rights.
#                   Otherwise it is started normally.
#   -Mode Admin     Started normally if this script is already elevated,
#                   otherwise with "Run as administrator".
#
# The working folder is C:\QuadrantTest\App, the folder with the decoys, so a
# program Quadrant looked for by bare name would be found there.

param(
    [ValidateSet('Standard', 'Admin')]
    [string]$Mode = 'Standard'
)

# Guard: this kit only runs inside Windows Sandbox. There is no override.
if (($env:USERNAME -ne 'WDAGUtilityAccount') -or ($env:USERPROFILE -ne 'C:\Users\WDAGUtilityAccount') -or ($PSScriptRoot -ne 'C:\QuadrantKit')) {
    Write-Host 'This kit only runs inside Windows Sandbox. Nothing was changed.'
    exit 1
}

. 'C:\QuadrantKit\common.ps1'
Set-KitLog 'kit-log.txt'
Write-KitLog ('launch.ps1 -Mode ' + $Mode)

if (-not (Test-Path -LiteralPath $KitExe)) {
    Write-KitLog 'C:\QuadrantTest\App\Quadrant.exe is missing.' 'PROBLEM'
    Show-KitMessage "Quadrant.exe is not in C:\QuadrantTest\App.`r`n`r`nSee ""Read me first"" on the desktop." -Warning
    exit 1
}
try {
    $hash = Get-KitVerifiedHash
    Write-KitLog ('Verified mapped build SHA-256 ' + $hash)
} catch {
    Write-KitLog $_.Exception.Message 'PROBLEM'
    Show-KitMessage 'The kit could not verify the build. Check the launch log and start a fresh sandbox.' -Warning
    exit 1
}

$running = Get-KitQuadrantProcess
if ($null -ne $running) {
    Write-KitLog ('Quadrant is already running (process ' + $running.Id + '). Not starting another.') 'WARN'
    Show-KitMessage "Quadrant is already open.`r`n`r`nClose it first (the X at the top right), then use this shortcut again."
    exit 1
}

$before = @(Get-Process -Name 'Quadrant' -ErrorAction SilentlyContinue | ForEach-Object { $_.Id })
$selfElevated = Test-KitElevated
Write-KitLog ('This script is elevated: ' + $selfElevated)

$how = ''
try {
    if ($Mode -eq 'Standard') {
        if ($selfElevated) {
            $how = 'runas /trustlevel:0x20000'
            $runas = Join-Path $env:SystemRoot 'System32\runas.exe'
            Start-Process -FilePath $runas -ArgumentList ('/trustlevel:0x20000 "' + $KitExe + '"') -WorkingDirectory $KitApp -WindowStyle Hidden
        } else {
            $how = 'normal start (this script is not elevated)'
            Start-Process -FilePath $KitExe -WorkingDirectory $KitApp
        }
    } else {
        if ($selfElevated) {
            $how = 'normal start (this script is already elevated)'
            Start-Process -FilePath $KitExe -WorkingDirectory $KitApp
        } else {
            $how = 'Run as administrator'
            Start-Process -FilePath $KitExe -WorkingDirectory $KitApp -Verb RunAs
        }
    }
} catch {
    Write-KitLog ('Could not start Quadrant (' + $how + '): ' + $_.Exception.Message) 'PROBLEM'
    Show-KitMessage ("Quadrant did not start.`r`n`r`n" + $_.Exception.Message + "`r`n`r`nIf you clicked No on a Windows prompt, use the shortcut again and click Yes.") -Warning
    exit 1
}
Write-KitLog ('Started with: ' + $how)

# Find the new process and log what rights it really has.
$proc = $null
for ($i = 0; $i -lt 30; $i++) {
    Start-Sleep -Milliseconds 500
    $proc = @(Get-Process -Name 'Quadrant' -ErrorAction SilentlyContinue | Where-Object { $before -notcontains $_.Id }) | Select-Object -First 1
    if ($proc) { break }
}
if ($proc) {
    $token = [QuadrantKit.Native]::TokenSummary($proc.Id)
    Write-KitLog ('Quadrant process ' + $proc.Id + ': ' + $token)
    $want = 'no'
    if ($Mode -eq 'Admin') { $want = 'yes' }
    if ($token -like 'unknown*') {
        Write-KitLog 'Could not read the rights Quadrant got. Use the badge in Quadrant''s sidebar instead.' 'WARN'
    } elseif ($token -notlike ('elevated=' + $want + '*')) {
        Write-KitLog ('Quadrant was meant to start ' + $Mode + ' but its token says: ' + $token) 'PROBLEM'
        Show-KitMessage ("Quadrant started, but not with the rights this pass needs.`r`n`r`nWanted: " + $Mode + "`r`nGot: " + $token + "`r`n`r`nCarry on, and note this in your report.") -Warning
    }
} else {
    Write-KitLog 'No new Quadrant process appeared within 15 seconds.' 'PROBLEM'
    Show-KitMessage "Quadrant did not appear within 15 seconds.`r`n`r`nIf a window opened and closed straight away, check ""Read me first"" for the WebView2 line, then take a screenshot and note the step number." -Warning
}
exit 0
