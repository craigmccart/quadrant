# Measure the open kit build using its normal buttons, without a debug port.
# Run only inside the disposable guest. See DIAGNOSTICS.md.
if (($env:USERNAME -ne 'WDAGUtilityAccount') -or ($env:USERPROFILE -ne 'C:\Users\WDAGUtilityAccount') -or ($PSScriptRoot -ne 'C:\QuadrantKit')) {
    Write-Host 'This kit only runs inside Windows Sandbox. Nothing was changed.'
    exit 1
}
if (([Security.Principal.WindowsIdentity]::GetCurrent().Name -split '\\')[-1] -ne 'WDAGUtilityAccount') {
    throw 'The signed-in Sandbox account is required.'
}

$ErrorActionPreference = 'Stop'
. 'C:\QuadrantKit\common.ps1'
Add-Type -AssemblyName UIAutomationClient,UIAutomationTypes
$guestTemp = 'C:\Users\WDAGUtilityAccount\AppData\Local\Temp'
for ($dir = [IO.DirectoryInfo]::new($guestTemp); $null -ne $dir; $dir = $dir.Parent) {
    if ((-not $dir.Exists) -or ($dir.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        throw 'The guest temporary folder is missing or redirected.'
    }
}
if (-not (Test-Path -LiteralPath $KitResults -PathType Container)) { throw 'Missing mapped results folder.' }

# One background thread, confined to this PowerShell process. Its absolute
# deadline still applies if an accessibility or reference query stalls.
Add-Type -Language CSharp -TypeDefinition @'
using System;
using System.Diagnostics;
using System.IO;
using System.Threading;
namespace QuadrantKit {
    public sealed class Workload : IDisposable {
        volatile bool stop;
        readonly Thread worker;
        public string Failure;
        public int WrittenMiB;
        public long BusyMs;
        public Workload(bool sustained) {
            worker = new Thread(new ThreadStart(delegate { Run(sustained); }));
            worker.IsBackground = true;
            worker.Start();
        }
        void Run(bool sustained) {
            try {
                Thread.Sleep(600); // let the app take its first sample
                if (stop) return;
                var timer = Stopwatch.StartNew();
                if (!sustained) {
                    while (!stop && timer.ElapsedMilliseconds < 800) Thread.SpinWait(25000);
                } else {
                    var buffer = new byte[64 * 1024 * 1024];
                    for (int i=0; i<buffer.Length; i+=4096) buffer[i] = 42;
                    string path = Path.Combine(@"C:\Users\WDAGUtilityAccount\AppData\Local\Temp",
                        "quadrant-" + Guid.NewGuid().ToString("N") + ".tmp");
                    using (var file = new FileStream(path, FileMode.CreateNew, FileAccess.ReadWrite,
                        FileShare.None, 65536, FileOptions.WriteThrough | FileOptions.DeleteOnClose)) {
                        while (!stop && timer.ElapsedMilliseconds < 11500) {
                            if (WrittenMiB < 32 && timer.ElapsedMilliseconds >= WrittenMiB * 250) {
                                file.Write(buffer, WrittenMiB * 1024 * 1024, 1024 * 1024);
                                WrittenMiB++;
                            }
                            Thread.SpinWait(25000);
                        }
                    }
                    GC.KeepAlive(buffer);
                }
                BusyMs = timer.ElapsedMilliseconds;
            } catch (Exception e) { Failure = e.GetType().Name; }
        }
        public void Dispose() {
            stop = true;
            if (!worker.Join(2500)) throw new TimeoutException("Workload did not stop.");
        }
    }
}
'@

function Find-KitButton {
    param([string[]]$Names)
    $buttons = $window.FindAll([System.Windows.Automation.TreeScope]::Descendants, $buttonFilter)
    $matchesFound = @($buttons | Where-Object { ($Names -contains $_.Current.Name) -and $_.Current.IsEnabled })
    if ($matchesFound.Count -gt 1) { throw ('Ambiguous button: ' + ($Names -join ', ')) }
    if ($matchesFound.Count -eq 1) { return $matchesFound[0] }
}

function Wait-KitButton {
    param([string[]]$Names, [int]$TimeoutMs = 5000)
    $watch = [Diagnostics.Stopwatch]::StartNew()
    do {
        $button = Find-KitButton $Names
        if ($null -ne $button) { return $button }
        Start-Sleep -Milliseconds 200
    } while ($watch.ElapsedMilliseconds -lt $TimeoutMs)
    throw ('Could not find button: ' + ($Names -join ', '))
}

function Invoke-KitButton {
    param([System.Windows.Automation.AutomationElement]$Button)
    $pattern = $Button.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern)
    $pattern.Invoke()
}

# Inspect only known labels. Never save the process list or device details.
function Get-KitReadings {
    $elements = $window.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)
    $names = @($elements | ForEach-Object { $_.Current.Name } | Where-Object { $_ })
    $result = [ordered]@{}
    foreach ($label in @('Processor average','Processor peak','Memory at the end','Disk reads','Disk writes')) {
        $value = $null
        $index = [array]::IndexOf($names, $label)
        if ($index -ge 0) {
            for ($n = $index + 1; $n -lt $names.Count; $n++) {
                if ($names[$n] -eq $label) { continue }
                if ($names[$n] -match '^(Unavailable|<?[0-9.]+%|[0-9.]+ [KMGT]?B/s)$') { $value = $names[$n] }
                break
            }
        }
        $result[$label] = $value
    }
    $result.workloadListed = $names -contains 'powershell.exe'
    $result.ownProcessLabel = $names -contains ('Quadrant' + [char]0x2019 + 's main process')
    $result.stopped = [bool]($names -match '^Check stopped\.')
    return $result
}

function Get-KitReference {
    $paths = @('\Processor Information(_Total)\% Processor Time', '\PhysicalDisk(_Total)\Disk Read Bytes/sec', '\PhysicalDisk(_Total)\Disk Write Bytes/sec')
    try {
        Get-Counter -Counter $paths -SampleInterval 2 -MaxSamples 5 -ErrorAction Stop | ForEach-Object {
            $point = [ordered]@{ utc = $_.Timestamp.ToUniversalTime().ToString('o') }
            foreach ($counter in $_.CounterSamples) {
                foreach ($path in $paths) {
                    if ($counter.Path.EndsWith($path,[StringComparison]::OrdinalIgnoreCase) -and ($counter.Status -in 0,1)) {
                        $point[$path] = [Math]::Round($counter.CookedValue,2)
                    }
                }
            }
            $point
        }
    } catch {
        Write-Host 'Could not read the Windows reference counters. Mark the comparison incomplete.'
    }
}

function Measure-KitCase {
    param([ValidateSet('baseline','brief','sustained')][string]$Mode)
    $os = Get-CimInstance -ClassName Win32_OperatingSystem
    if ($Mode -eq 'sustained' -and ($os.FreePhysicalMemory -lt 512KB -or [IO.DriveInfo]::new('C').AvailableFreeSpace -lt 256MB)) {
        throw 'Not enough spare guest memory or disk space for the bounded workload.'
    }
    $startButton = Wait-KitButton @('Check performance','Check again')
    $process = [Diagnostics.Process]::GetCurrentProcess()
    $beforeCpu = $process.TotalProcessorTime.TotalMilliseconds
    $beforeRAM = $process.WorkingSet64
    $elapsed = [Diagnostics.Stopwatch]::StartNew()
    Invoke-KitButton $startButton
    [void](Wait-KitButton 'Stop')
    $work = $null
    try {
        if ($Mode -ne 'baseline') { $work = [QuadrantKit.Workload]::new($Mode -eq 'sustained') }
        $reference = @(Get-KitReference)
        [void](Wait-KitButton 'Check again' 15000)
        $elapsed.Stop()
        $process.Refresh()
        $cpuDelta = $process.TotalProcessorTime.TotalMilliseconds - $beforeCpu
        $ramDelta = $process.WorkingSet64 - $beforeRAM
        $os = Get-CimInstance -ClassName Win32_OperatingSystem
    } finally {
        if ($work) { $work.Dispose() }
        $process.Dispose()
    }
    if ($work -and $work.Failure) { throw ('Synthetic workload failed: ' + $work.Failure) }
    if ($Mode -eq 'sustained' -and $work.WrittenMiB -ne 32) { throw 'Write workload incomplete.' }
    $readings = Get-KitReadings
    $complete = ($reference.Count -eq 5) -and $readings.ownProcessLabel
    foreach ($point in $reference) { if ($point.Count -ne 4) { $complete = $false } }
    # PowerShell casts any non-empty string to true when a Boolean is on
    # the left of -eq. Only the displayed readings can say "Unavailable".
    foreach ($value in $readings.Values) {
        if ($null -eq $value -or ($value -is [string] -and $value -eq 'Unavailable')) { $complete = $false }
    }
    return [ordered]@{
        scenario = $Mode
        elapsedMs = $elapsed.ElapsedMilliseconds
        fixtureCpuPercent = [math]::Round(100 * $cpuDelta / ($elapsed.Elapsed.TotalMilliseconds * [Environment]::ProcessorCount),2)
        fixtureWorkingSetDelta = $ramDelta
        fixtureActiveMs = [long]$work.BusyMs
        fixtureWrittenMiB = [int]$work.WrittenMiB
        windowsMemoryPercent = [Math]::Round(100 * (1 - $os.FreePhysicalMemory / $os.TotalVisibleMemorySize),2)
        windowsSamples = $reference
        quadrant = $readings
        comparison = if ($complete) { 'needs review' } else { 'incomplete' }
    }
}

$record = [ordered]@{
    utc = [datetime]::UtcNow.ToString('o')
    windowsBuild = [Environment]::OSVersion.Version.ToString()
    state = 'incomplete'
    cases = @()
}
$report = Join-Path $KitResults ('diagnostics-' + [guid]::NewGuid().ToString('N') + '.json')
try {
    $app = Get-KitQuadrantProcess
    if (-not $app -or $app.Path -ne $KitExe -or $app.MainWindowHandle -eq [IntPtr]::Zero) {
        throw 'Open the verified kit copy of Quadrant first.'
    }
    $record.sha256 = Get-KitVerifiedHash
    $record.appToken = [QuadrantKit.Native]::TokenSummary($app.Id)
    if (-not (Test-KitPassToken -Mode Standard -Token $record.appToken) -and
        -not (Test-KitPassToken -Mode Admin -Token $record.appToken)) { throw 'Could not verify the app rights.' }
    $window = [System.Windows.Automation.AutomationElement]::FromHandle($app.MainWindowHandle)
    if ($window.Current.ProcessId -ne $app.Id) { throw 'Unexpected window owner.' }
    $buttonFilter = [System.Windows.Automation.PropertyCondition]::new(
        [System.Windows.Automation.AutomationElement]::ControlTypeProperty,
        [System.Windows.Automation.ControlType]::Button)
    Invoke-KitButton (Wait-KitButton 'System')
    Invoke-KitButton (Wait-KitButton @('Check performance','Check again'))
    $stopButton = Wait-KitButton 'Stop'
    Start-Sleep -Milliseconds 700
    $cancel = [Diagnostics.Stopwatch]::StartNew()
    Invoke-KitButton $stopButton
    [void](Wait-KitButton 'Check again')
    $record.cancelMs = $cancel.ElapsedMilliseconds
    $stopped = Get-KitReadings
    if (-not $stopped.stopped -or $stopped['Processor average']) { throw 'Could not verify cancellation.' }
    foreach ($mode in @('baseline','brief','sustained')) {
        Write-Host ('Checking ' + $mode)
        $record.cases += Measure-KitCase $mode
    }
    if (-not ($record.cases | Where-Object { $_.comparison -eq 'incomplete' })) {
        $record.state = 'needs review'
    }
} catch {
    $record.problem = $_.Exception.Message
    throw
} finally {
    Save-KitJson $record $report
    Write-Host ('Results: ' + $report + ' (' + $record.state + ')')
}
if ($record.state -eq 'incomplete') { exit 2 }
