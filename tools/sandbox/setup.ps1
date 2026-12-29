# setup.ps1: runs once when the sandbox starts (the LogonCommand in
# quadrant.wsb).
#
# 1. Records how this sandbox is set up: Windows build, admin rights, UAC
#    settings and integrity level. From those it decides the "UAC mode".
# 2. As administrator (asking once if needed): makes sure WebView2 is there,
#    copies Quadrant.exe to C:\QuadrantTest\App, and runs seed.ps1.
# 3. Puts numbered shortcuts on the desktop, writes "Read me first.txt"
#    and opens it.
#
# It never starts Quadrant and never downloads anything.

param(
    [switch]$Elevated
)

# Guard: this kit only runs inside Windows Sandbox. There is no override.
if (($env:USERNAME -ne 'WDAGUtilityAccount') -or ($env:USERPROFILE -ne 'C:\Users\WDAGUtilityAccount') -or ($PSScriptRoot -ne 'C:\QuadrantKit')) {
    Write-Host 'This kit only runs inside Windows Sandbox. Nothing was changed.'
    exit 1
}

. 'C:\QuadrantKit\common.ps1'
Set-KitLog 'setup-log.txt'

$ElevatedResultPath = Join-Path $KitResults 'setup-elevated.json'

# ---------------------------------------------------------------- the part that needs admin rights

function Invoke-KitElevatedPart {
    $result = [ordered]@{
        webview2        = 'unknown'
        webview2Version = ''
        webview2Note    = ''
        appCopied       = $false
        appNote         = ''
        seedExit        = -1
        seedProblems    = @()
        vhds            = @()
    }

    Invoke-KitStep 'WebView2 runtime' {
        $wv = Get-KitWebView2
        if ($wv) {
            $result.webview2 = 'found'
            $result.webview2Version = $wv.Version
            Write-KitLog ('WebView2 ' + $wv.Version + ' found under ' + $wv.Key)
            return
        }
        if (-not (Test-Path -LiteralPath $KitWebView2Installer)) {
            $result.webview2 = 'missing'
            $result.webview2Note = 'Not installed, and there is no installer in the dist folder.'
            Write-KitLog 'WebView2 is not installed and no installer was found. Quadrant will not open.' 'PROBLEM'
            return
        }
        # Only ever run an installer Microsoft signed. Nothing is downloaded.
        $sig = Get-AuthenticodeSignature -LiteralPath $KitWebView2Installer
        $subject = ''
        if ($sig.SignerCertificate) { $subject = $sig.SignerCertificate.Subject }
        Write-KitLog ('Installer signature: ' + $sig.Status + '; signer: ' + $subject)
        if (($sig.Status -ne 'Valid') -or ($subject -notmatch 'O=Microsoft Corporation')) {
            $result.webview2 = 'installer-not-trusted'
            $result.webview2Note = 'The installer in the dist folder is not validly signed by Microsoft (' + $sig.Status + '), so it was not run.'
            Write-KitLog $result.webview2Note 'PROBLEM'
            return
        }
        Write-KitLog 'Running the WebView2 installer silently. This can take a minute or two.'
        $p = Start-Process -FilePath $KitWebView2Installer -ArgumentList @('/silent', '/install') -Wait -PassThru
        Write-KitLog ('WebView2 installer finished with exit code ' + $p.ExitCode)
        for ($i = 0; $i -lt 30; $i++) {
            $wv = Get-KitWebView2
            if ($wv) { break }
            Start-Sleep -Seconds 2
        }
        if ($wv) {
            $result.webview2 = 'installed'
            $result.webview2Version = $wv.Version
            Write-KitLog ('WebView2 ' + $wv.Version + ' is now installed.')
        } else {
            $result.webview2 = 'install-failed'
            $result.webview2Note = 'The installer ran (exit code ' + $p.ExitCode + ') but WebView2 still is not registered.'
            Write-KitLog $result.webview2Note 'PROBLEM'
        }
    }

    Invoke-KitStep 'Copy Quadrant.exe into the sandbox' {
        $source = Join-Path $KitAppSource 'Quadrant.exe'
        if (-not (Test-Path -LiteralPath $source)) {
            $result.appNote = 'C:\Quadrant\Quadrant.exe is missing. Check the mapped build on the host, then restart the sandbox.'
            throw $result.appNote
        }
        foreach ($d in @($KitTest, $KitApp)) {
            if (-not (Test-Path -LiteralPath $d)) { [void](New-Item -ItemType Directory -Path $d -Force) }
        }
        Copy-Item -LiteralPath $source -Destination $KitExe -Force
        $result.appNote = 'The copied build could not be verified. See the setup log.'
        $hash = Get-KitVerifiedHash
        $result.appCopied = $true
        $info = Get-Item -LiteralPath $KitExe
        $result.appNote = 'Copied ' + $info.Length + ' bytes, built ' + $info.LastWriteTime.ToString('yyyy-MM-dd HH:mm') + ', SHA-256 ' + $hash
        Write-KitLog $result.appNote
    }

    Write-KitLog 'Running seed.ps1. Planting about 1.4 GB of test files takes a few minutes.'
    try {
        & 'C:\QuadrantKit\seed.ps1' -FromSetup
        $result.seedExit = $LASTEXITCODE
    } catch {
        Add-KitProblem ('seed.ps1 stopped: ' + $_.Exception.Message)
    }
    Set-KitLog 'setup-log.txt'
    $state = Read-KitJson $KitStatePath
    if ($state) {
        $result.seedProblems = @($state.problems)
        $result.vhds = @($state.vhds)
    } else {
        $result.seedProblems = @('state.json was not written, so the test data may be missing.')
    }
    Write-KitLog ('seed.ps1 exit code ' + $result.seedExit + ', ' + @($result.seedProblems).Count + ' problem(s).')
    Save-KitJson -Object $result -Path $ElevatedResultPath
}

if ($Elevated) {
    # Started by the outer setup with "Run as administrator".
    Write-KitLog '==== setup.ps1 (administrator part) started'
    if (-not (Test-KitElevated)) {
        Write-KitLog 'The administrator part started without administrator rights.' 'PROBLEM'
        exit 1
    }
    Invoke-KitElevatedPart
    Write-KitLog '==== setup.ps1 (administrator part) finished'
    exit 0
}

# ---------------------------------------------------------------- outer part

try {
    if (-not (Test-Path -LiteralPath $KitResults)) { throw 'missing' }
    [System.IO.File]::AppendAllText((Join-Path $KitResults 'setup-log.txt'), '')
} catch {
    Show-KitMessage "The results folder C:\QuadrantResults cannot be written to.`r`n`r`nOn the host, check that C:\QuadrantSandbox\results exists, then close this sandbox and start it again." -Warning
    exit 1
}

Write-KitLog '==== setup.ps1 started'

$facts = [ordered]@{}
$version = Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
$facts.windows = ('' + $version.ProductName + ' ' + $version.DisplayVersion + ', build ' + $version.CurrentBuild + '.' + $version.UBR)
$facts.is64Bit = [Environment]::Is64BitProcess
$facts.setupElevated = Test-KitElevated
$facts.setupToken = [QuadrantKit.Native]::TokenSummary($PID)
$policy = Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' -ErrorAction SilentlyContinue
$facts.enableLua = $null
$facts.consentPromptBehaviorAdmin = $null
if ($policy) {
    $facts.enableLua = $policy.EnableLUA
    $facts.consentPromptBehaviorAdmin = $policy.ConsentPromptBehaviorAdmin
}
$whoami = @(Invoke-KitNative (Join-Path $env:SystemRoot 'System32\whoami.exe') @('/groups'))
$label = @($whoami | Where-Object { $_ -match 'Mandatory Label\\' }) | Select-Object -First 1
$facts.integrity = 'unknown'
if ($label -and ($label -match 'Mandatory Label\\(\S+ \S+ Level|\S+ Level)')) { $facts.integrity = $Matches[1] }
$explorer = @(Get-Process -Name 'explorer' -ErrorAction SilentlyContinue) | Select-Object -First 1
$facts.explorerToken = 'explorer.exe not running'
if ($explorer) { $facts.explorerToken = [QuadrantKit.Native]::TokenSummary($explorer.Id) }

# The UAC mode decides how "standard" and "administrator" starts work.
if ($facts.enableLua -eq 0) {
    $facts.uacMode = 'uac-off'
    $facts.uacText = 'UAC is off in this sandbox, so everything you start runs as administrator. The standard start drops the rights with runas /trustlevel:0x20000. Check Quadrant''s own badge to see what it got.'
} elseif ($facts.explorerToken -like 'elevated=yes*') {
    $facts.uacMode = 'desktop-elevated'
    $facts.uacText = 'UAC is on, but the desktop itself runs as administrator. The standard start drops the rights with runas /trustlevel:0x20000. Check Quadrant''s own badge to see what it got.'
} else {
    $facts.uacMode = 'normal'
    $facts.uacText = 'Normal UAC. The standard start runs with standard rights. The administrator start shows a Windows prompt: click Yes.'
    if ($facts.consentPromptBehaviorAdmin -eq 0) {
        $facts.uacText = 'UAC is on but set to elevate without asking. The standard start runs with standard rights. The administrator start will not show a prompt.'
    }
}
foreach ($k in $facts.Keys) { Write-KitLog ($k + ': ' + $facts[$k]) }
foreach ($line in $whoami) { if ("$line".Trim()) { Write-KitLog ('whoami: ' + $line) } }

# The administrator part: in this process if it is already elevated,
# otherwise in a second copy started with "Run as administrator".
if (Test-Path -LiteralPath $ElevatedResultPath) { Remove-Item -LiteralPath $ElevatedResultPath -Force }
$facts.elevatedPart = 'ran'
if ($facts.setupElevated) {
    Invoke-KitElevatedPart
} else {
    Write-KitLog 'Asking for administrator rights for the set-up part.'
    try {
        $args2 = '-NoProfile -ExecutionPolicy Bypass -File "C:\QuadrantKit\setup.ps1" -Elevated'
        $p = Start-Process -FilePath $KitPowerShell -ArgumentList $args2 -Verb RunAs -Wait -PassThru
        Write-KitLog ('Administrator part exit code ' + $p.ExitCode)
    } catch {
        $facts.elevatedPart = 'declined'
        Write-KitLog ('Could not start the administrator part: ' + $_.Exception.Message) 'PROBLEM'
    }
}
Set-KitLog 'setup-log.txt'
$elevatedResult = Read-KitJson $ElevatedResultPath

# seed.ps1 sets "elevate without asking" when UAC is on, so the Security page
# shows its User Account Control button. Say so in the read me.
$after = Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' -ErrorAction SilentlyContinue
if ($after -and ($facts.uacMode -eq 'normal') -and ($after.ConsentPromptBehaviorAdmin -eq 0) -and ($facts.consentPromptBehaviorAdmin -ne 0)) {
    $facts.uacText = 'Normal UAC, but the kit has set it to elevate without asking, so Quadrant''s Security page shows a User Account Control button. The standard start runs with standard rights. The administrator start will not show a prompt.'
    Write-KitLog ('UAC after seeding: ConsentPromptBehaviorAdmin=' + $after.ConsentPromptBehaviorAdmin)
}

# ---------------------------------------------------------------- shortcuts

Invoke-KitStep 'Desktop shortcuts' {
    $appIcon = $KitExe + ',0'
    New-KitShortcut -Name '1 Start Quadrant (standard)' -Script 'launch.ps1' -Arguments '-Mode Standard' -Hidden -Icon $appIcon -Description 'Starts Quadrant with standard rights.'
    New-KitShortcut -Name '2 Collect pass 1 results' -Script 'collect.ps1' -Arguments '-Pass 1' -RunAs -Description 'Saves pass 1 results to C:\QuadrantResults\pass1.'
    New-KitShortcut -Name '3 Prepare pass 2' -Script 'seed.ps1' -Arguments '-PlantHandlers' -RunAs -Description 'Puts the test data back and plants the page handlers.'
    New-KitShortcut -Name '4 Start Quadrant (administrator)' -Script 'launch.ps1' -Arguments '-Mode Admin' -Hidden -Icon $appIcon -Description 'Starts Quadrant as administrator.'
    New-KitShortcut -Name '5 Collect pass 2 results' -Script 'collect.ps1' -Arguments '-Pass 2' -RunAs -Description 'Saves pass 2 results to C:\QuadrantResults\pass2.'
    New-KitShortcut -Name 'Take a screenshot' -Script 'shot.ps1' -Hidden -Hotkey 'CTRL+ALT+S' -Description 'Waits 3 seconds, then saves the whole screen. Ctrl+Alt+S also works.'
    New-KitShortcut -Name 'Change a scanned file' -Script 'touch.ps1' -Hidden -Description 'Changes large-changed-after-scan.iso after Quadrant has scanned it.'
    New-KitShortcut -Name 'Check performance readings' -Script 'diagnostics.ps1' -Description 'Tests the open kit build using temporary CPU, memory and disk activity.'
    New-KitShortcut -Name 'Open the read me' -Script 'view.ps1' -Arguments ('-Path "' + (Join-Path $KitDesktop 'Read me first.txt') + '"') -Hidden
    New-KitShortcut -Name 'Open the checklist' -Script 'view.ps1' -Arguments '-Path "C:\QuadrantKit\CHECKLIST.md"' -Hidden
}

# ---------------------------------------------------------------- Read me first

$lines = New-Object System.Collections.ArrayList
function Add-KitLine { param([string]$Text = '') [void]$lines.Add($Text) }

Add-KitLine 'QUADRANT SANDBOX TEST KIT: READ ME FIRST'
Add-KitLine ('Set-up finished at ' + (Get-Date -Format 'HH:mm') + '.')
Add-KitLine ''

$ready = $true
if ($facts.elevatedPart -eq 'declined' -or -not $elevatedResult) {
    $ready = $false
    Add-KitLine 'SET-UP DID NOT FINISH'
    Add-KitLine 'The set-up needs administrator rights once, and did not get them.'
    Add-KitLine 'Close this sandbox, start it again from quadrant.wsb, and click Yes'
    Add-KitLine 'if Windows asks.'
    Add-KitLine ''
} else {
    Add-KitLine 'QUADRANT'
    if ($elevatedResult.appCopied) {
        Add-KitLine ('Copied to C:\QuadrantTest\App\Quadrant.exe. ' + $elevatedResult.appNote)
    } else {
        $ready = $false
        Add-KitLine ('NOT COPIED. ' + $elevatedResult.appNote)
    }
    Add-KitLine ''
    Add-KitLine 'WEBVIEW2 (the part of Windows that draws Quadrant''s window)'
    switch ($elevatedResult.webview2) {
        'found' { Add-KitLine ('Found, version ' + $elevatedResult.webview2Version + '. Quadrant should open.') }
        'installed' { Add-KitLine ('Installed from your dist folder, version ' + $elevatedResult.webview2Version + '. Quadrant should open.') }
        default {
            $ready = $false
            Add-KitLine ('MISSING. ' + $elevatedResult.webview2Note)
            Add-KitLine 'Quadrant will not open without it. To fix it, on the host:'
            Add-KitLine '  1. Go to https://developer.microsoft.com/en-us/microsoft-edge/webview2/'
            Add-KitLine '  2. Under "Evergreen Standalone Installer", download the x64 one.'
            Add-KitLine '  3. Save it as C:\Repos\WinScan\dist\MicrosoftEdgeWebView2RuntimeInstallerX64.exe'
            Add-KitLine '  4. Close this sandbox and start it again from quadrant.wsb.'
            Add-KitLine 'The sandbox has no network, so it cannot download it itself.'
        }
    }
    Add-KitLine ''
    Add-KitLine 'TEST DATA'
    $problems = @($elevatedResult.seedProblems)
    if ($problems.Count -eq 0) {
        Add-KitLine 'Planted with no problems.'
    } else {
        Add-KitLine ('Planted with ' + $problems.Count + ' problem(s). They are in C:\QuadrantResults\seed-log.txt:')
        foreach ($p in $problems) { Add-KitLine ('  - ' + $p) }
        Add-KitLine 'Carry on, and mention them in your report.'
    }
    Add-KitLine ''
    Add-KitLine 'DRIVES WITH NO USABLE RECYCLE BIN'
    $vhds = @($elevatedResult.vhds)
    if ($vhds.Count -eq 0) {
        Add-KitLine 'Not created (see seed-log.txt). Skip the checklist steps that use them,'
        Add-KitLine 'and note that you skipped them.'
    } else {
        foreach ($v in $vhds) { Add-KitLine ('  ' + $v.letter + '  ' + $v.purpose) }
        Add-KitLine 'The checklist calls them R: and S:. If the letters above differ, use these.'
    }
}
Add-KitLine ''
Add-KitLine 'UAC MODE'
Add-KitLine ($facts.uacText)
Add-KitLine ''
Add-KitLine 'WHAT TO DO NOW'
if ($ready) {
    Add-KitLine '1. On the host, open the CHECKLIST.md you copied into your results folder.'
    Add-KitLine '   (Or double-click "Open the checklist" here to read it in large text.)'
    Add-KitLine '2. Start at the "Start" section.'
} else {
    Add-KitLine 'Fix the item marked above first. The checklist will not work until then.'
}
Add-KitLine ''
Add-KitLine 'DESKTOP SHORTCUTS, IN THE ORDER YOU USE THEM'
Add-KitLine '  1 Start Quadrant (standard)'
Add-KitLine '  2 Collect pass 1 results'
Add-KitLine '  3 Prepare pass 2'
Add-KitLine '  4 Start Quadrant (administrator)'
Add-KitLine '  5 Collect pass 2 results'
Add-KitLine '  Take a screenshot: waits 3 seconds, then saves the whole screen into'
Add-KitLine '    C:\QuadrantResults\screenshots. Ctrl+Alt+S should do the same.'
Add-KitLine '  Change a scanned file: used in one Large Files step.'
Add-KitLine '  Check performance readings: run only with Quadrant open and idle.'
Add-KitLine ''
Add-KitLine 'Everything you need to keep ends up in C:\QuadrantResults, which is'
Add-KitLine 'C:\QuadrantSandbox\results on the host. The rest vanishes when the'
Add-KitLine 'sandbox closes.'

$readme = Join-Path $KitDesktop 'Read me first.txt'
try {
    [System.IO.File]::WriteAllLines($readme, [string[]]$lines.ToArray(), (New-Object System.Text.UTF8Encoding($false)))
    Copy-Item -LiteralPath $readme -Destination (Join-Path $KitResults 'read-me-first.txt') -Force
} catch {
    Add-KitProblem ('Could not write Read me first.txt: ' + $_.Exception.Message)
}

$facts.elevatedResult = $elevatedResult
$facts.problems = @($script:KitProblems)
Save-KitJson -Object $facts -Path $KitSetupStatePath
Write-KitLog '==== setup.ps1 finished'

# Open it in large text. Notepad may not be in the sandbox, so the kit has
# its own viewer.
Start-Process -FilePath $KitPowerShell -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "C:\QuadrantKit\view.ps1" -Path "' + $readme + '"')
exit 0
