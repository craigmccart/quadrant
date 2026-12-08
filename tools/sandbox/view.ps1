# view.ps1: shows a text file in a simple window with large, resizable text.
# Read-only. Used for "Read me first" and the checklist, because Notepad may
# not be installed in the sandbox.

param(
    [string]$Path = 'C:\QuadrantKit\CHECKLIST.md'
)

# Guard: this kit only runs inside Windows Sandbox. There is no override.
if (($env:USERNAME -ne 'WDAGUtilityAccount') -or ($env:USERPROFILE -ne 'C:\Users\WDAGUtilityAccount') -or ($PSScriptRoot -ne 'C:\QuadrantKit')) {
    Write-Host 'This kit only runs inside Windows Sandbox. Nothing was changed.'
    exit 1
}

. 'C:\QuadrantKit\common.ps1'

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[QuadrantKit.Native]::DpiAware()

$content = 'Could not find ' + $Path
if (Test-Path -LiteralPath $Path) {
    $content = (Get-Content -LiteralPath $Path -Raw -Encoding UTF8) -replace "(?<!`r)`n", "`r`n"
}

$script:FontSize = 14
$form = New-Object System.Windows.Forms.Form
$form.Text = [System.IO.Path]::GetFileName($Path) + ' (Quadrant test kit)'
$form.Width = 1100
$form.Height = 800
$form.StartPosition = 'CenterScreen'

$box = New-Object System.Windows.Forms.TextBox
$box.Multiline = $true
$box.ReadOnly = $true
$box.WordWrap = $true
$box.ScrollBars = 'Vertical'
$box.Dock = 'Fill'
$box.BackColor = [System.Drawing.Color]::White
$box.Font = New-Object System.Drawing.Font('Segoe UI', $script:FontSize)
$box.Text = $content

$bar = New-Object System.Windows.Forms.FlowLayoutPanel
$bar.Dock = 'Top'
$bar.Height = 52
$bar.Padding = New-Object System.Windows.Forms.Padding(6)

function New-KitButton {
    param([string]$Text, [scriptblock]$OnClick)
    $b = New-Object System.Windows.Forms.Button
    $b.Text = $Text
    $b.AutoSize = $true
    $b.Font = New-Object System.Drawing.Font('Segoe UI', 12)
    $b.Add_Click($OnClick)
    return $b
}

$bigger = New-KitButton 'Bigger text' {
    if ($script:FontSize -lt 40) { $script:FontSize += 2 }
    $box.Font = New-Object System.Drawing.Font('Segoe UI', $script:FontSize)
}
$smaller = New-KitButton 'Smaller text' {
    if ($script:FontSize -gt 8) { $script:FontSize -= 2 }
    $box.Font = New-Object System.Drawing.Font('Segoe UI', $script:FontSize)
}
$close = New-KitButton 'Close' { $form.Close() }
$bar.Controls.AddRange(@($bigger, $smaller, $close))

$form.Controls.Add($box)
$form.Controls.Add($bar)
$form.Add_Shown({ $box.SelectionStart = 0; $box.SelectionLength = 0 })
[void]$form.ShowDialog()
exit 0
