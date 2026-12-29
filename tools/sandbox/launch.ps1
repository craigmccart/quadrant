# launch.ps1: the standard shortcut inherits desktop rights. The administrator
# shortcut elevates this launcher first. Neither pass may proceed on an
# unverified token or on a different user's seeded profile.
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

$proc = $null
try {
    $ErrorActionPreference = 'Stop'
    $launcher = [QuadrantKit.Native]::TokenSummary($PID)
    Write-KitLog ('Launcher process ' + $PID + ': ' + $launcher)
    if (-not (Test-KitPassToken -Mode $Mode -Token $launcher) -or
        (Test-KitElevated) -ne ($Mode -eq 'Admin')) {
        throw ("The launcher does not have verified $Mode rights. " + $launcher)
    }
    if (-not (Test-KitPassToken -Mode Standard -Token (Get-KitDesktopToken))) {
        throw 'This desktop cannot run the two-pass checklist.'
    }
    $setup = Read-KitJson $KitSetupStatePath
    $state = Read-KitJson $KitStatePath
    if ($setup.ready -isnot [bool] -or -not $setup.ready -or -not $state -or
        @($state.problems).Count -ne 0 -or @($state.vhds).Count -ne 2 -or
        $state.handlersPlanted -isnot [bool]) {
        throw 'Setup is incomplete. Check setup-log.txt and seed-log.txt.'
    }
    if ($state.userSid -ne (Get-KitUserSid) -or $state.userSid -ne $setup.elevatedResult.userSid) {
        throw 'This account does not match the seeded test profile.'
    }
    # Step 66 deliberately starts standard after pass 2 preparation.
    if ($Mode -eq 'Admin' -and (-not $state.handlersPlanted -or @($state.handlers).Count -ne 3)) {
        throw 'The administrator pass needs all three test handlers. Check seed-log.txt.'
    }
    if (Get-KitQuadrantProcess) { throw 'Quadrant is already open.' }
    $runtime = Get-KitWebView2
    if (-not $runtime) { throw 'The registered WebView2 runtime could not be verified.' }
    Write-KitLog ('Verified WebView2 at ' + $runtime.Directory)
    $hash = Get-KitVerifiedHash
    Write-KitLog ('Verified mapped build SHA-256 ' + $hash)

    # Inspect only the process this invocation started. A search by name
    # could capture a different user's app or a previous launch.
    $proc = Start-Process -FilePath $KitExe -WorkingDirectory $KitApp -PassThru
    if (-not $proc -or $proc.HasExited -or $proc.Path -ne $KitExe) {
        throw 'Could not verify the new Quadrant process.'
    }
    $token = [QuadrantKit.Native]::TokenSummary($proc.Id)
    Write-KitLog ('Quadrant process ' + $proc.Id + ': ' + $token)
    if (-not (Test-KitPassToken -Mode $Mode -Token $token)) {
        throw ("Quadrant does not have verified $Mode rights. " + $token)
    }

    # A WebView2 startup error can leave a process with an Error dialog.
    for ($i = 0; $i -lt 30; $i++) {
        $proc.Refresh()
        if ($proc.HasExited) { throw 'Quadrant exited before its main window opened.' }
        if ($proc.MainWindowHandle -ne [IntPtr]::Zero -and $proc.MainWindowTitle -eq 'Quadrant') {
            Write-KitLog ('Verified ' + $Mode + ' launch and main window for process ' + $proc.Id)
            exit 0
        }
        Start-Sleep -Milliseconds 500
    }
    throw 'The Quadrant main window did not appear within 15 seconds.'
} catch {
    $problem = $_.Exception.Message
    Write-KitLog ('STOP: ' + $problem) 'PROBLEM'
    if ($proc -and -not $proc.HasExited) {
        try {
            $proc.Kill()
            if (-not $proc.WaitForExit(5000)) { throw 'Timed out waiting for the process to exit.' }
        } catch {
            Write-KitLog ('Could not close the failed launch: ' + $_.Exception.Message) 'PROBLEM'
        }
    }
    Show-KitMessage ("STOP. " + $problem + "`r`n`r`nDo not run either pass. Keep the logs and close this Sandbox.") -Warning
    exit 1
}
