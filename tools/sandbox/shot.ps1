# shot.ps1: waits 3 seconds, then saves the whole screen as a PNG in
# C:\QuadrantResults\screenshots, named by date and time. The wait gives you
# time to bring the right window to the front.

# Guard: this kit only runs inside Windows Sandbox. There is no override.
if (($env:USERNAME -ne 'WDAGUtilityAccount') -or ($env:USERPROFILE -ne 'C:\Users\WDAGUtilityAccount') -or ($PSScriptRoot -ne 'C:\QuadrantKit')) {
    Write-Host 'This kit only runs inside Windows Sandbox. Nothing was changed.'
    exit 1
}

. 'C:\QuadrantKit\common.ps1'
Set-KitLog 'kit-log.txt'

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[QuadrantKit.Native]::DpiAware()

Start-Sleep -Seconds 3

try {
    if (-not (Test-Path -LiteralPath $KitScreens)) { [void](New-Item -ItemType Directory -Path $KitScreens -Force) }
    $bounds = [System.Windows.Forms.SystemInformation]::VirtualScreen
    $bitmap = New-Object System.Drawing.Bitmap($bounds.Width, $bounds.Height)
    $graphics = [System.Drawing.Graphics]::FromImage($bitmap)
    $graphics.CopyFromScreen($bounds.Left, $bounds.Top, 0, 0, $bitmap.Size)
    $file = Join-Path $KitScreens ('shot-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '.png')
    $bitmap.Save($file, [System.Drawing.Imaging.ImageFormat]::Png)
    $graphics.Dispose()
    $bitmap.Dispose()
    Write-KitLog ('Screenshot saved: ' + $file)
} catch {
    Write-KitLog ('Screenshot failed: ' + $_.Exception.Message) 'PROBLEM'
    Show-KitMessage ('The screenshot did not save: ' + $_.Exception.Message) -Warning
    exit 1
}

# A small note that closes itself, so it is not in the next screenshot.
$form = New-Object System.Windows.Forms.Form
$form.Text = 'Quadrant test kit'
$form.FormBorderStyle = 'FixedToolWindow'
$form.StartPosition = 'CenterScreen'
$form.TopMost = $true
$form.Width = 520
$form.Height = 140
$text = New-Object System.Windows.Forms.Label
$text.Dock = 'Fill'
$text.TextAlign = 'MiddleCenter'
$text.Font = New-Object System.Drawing.Font('Segoe UI', 14)
$text.Text = 'Screenshot saved: ' + [System.IO.Path]::GetFileName($file)
$form.Controls.Add($text)
$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 2000
$timer.Add_Tick({ $form.Close() })
$timer.Start()
[void]$form.ShowDialog()
$timer.Dispose()
exit 0
