# touch.ps1: changes one planted file after Quadrant has scanned it, so the
# "Changed since the scan" check can be tested. It adds 4 KB to
# Downloads\large-changed-after-scan.iso and sets its modified time to now.
# Only that file, named in C:\QuadrantTest\state.json, is touched.

# Guard: this kit only runs inside Windows Sandbox. There is no override.
if (($env:USERNAME -ne 'WDAGUtilityAccount') -or ($env:USERPROFILE -ne 'C:\Users\WDAGUtilityAccount') -or ($PSScriptRoot -ne 'C:\QuadrantKit')) {
    Write-Host 'This kit only runs inside Windows Sandbox. Nothing was changed.'
    exit 1
}

. 'C:\QuadrantKit\common.ps1'
Set-KitLog 'kit-log.txt'

$expected = Join-Path $env:USERPROFILE 'Downloads\large-changed-after-scan.iso'
$state = Read-KitJson $KitStatePath
$target = $expected
if ($state -and $state.touchTarget) { $target = $state.touchTarget }
if ($target -ne $expected) {
    Write-KitLog ('state.json names an unexpected file to change: ' + $target + '. Nothing was changed.') 'PROBLEM'
    Show-KitMessage 'The kit''s state file names an unexpected file, so nothing was changed.' -Warning
    exit 1
}

$facts = [QuadrantKit.Native]::Facts($target)
if (-not $facts.Exists) {
    Write-KitLog ('Cannot change ' + $target + ': it is not there.') 'PROBLEM'
    Show-KitMessage "large-changed-after-scan.iso is not in Downloads, so nothing was changed.`r`n`r`nNote the step number." -Warning
    exit 1
}

try {
    [QuadrantKit.Native]::Grow($target, 4096)
    $now = Get-Date
    $created = $facts.CreatedUtc.ToLocalTime()
    [QuadrantKit.Native]::SetTimes($target, $created, $now, $now)
    $after = [QuadrantKit.Native]::Facts($target)
    Write-KitLog ('Changed ' + $target + ': size ' + $facts.Size + ' -> ' + $after.Size + ', modified now.')
} catch {
    Write-KitLog ('Could not change ' + $target + ': ' + $_.Exception.Message) 'PROBLEM'
    Show-KitMessage ('Could not change the file: ' + $_.Exception.Message) -Warning
    exit 1
}

Show-KitMessage "Done. large-changed-after-scan.iso is now 4 KB bigger and has a new modified time.`r`n`r`nGo back to Quadrant and carry on with the step. Do not scan again first."
exit 0
