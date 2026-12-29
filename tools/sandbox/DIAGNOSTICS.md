# Check performance readings

Use the disposable Windows Sandbox kit with English Windows and the verified candidate. The script drives the open app through Windows UI Automation. It uses the same buttons as the user. It does not start an app, request elevation, change settings or contact a server.

## Run inside the guest

1. Finish kit setup and open **1 Start Quadrant (standard)**. Check that the sidebar offers to restart as administrator. Close any dialog and let other scans finish.
2. Double-click **Check performance readings** on the guest desktop. Leave Quadrant open and untouched for about a minute. The script checks the executable path, hash, window owner and token. It opens System, tests Stop and runs three checks.
3. Inspect the new `diagnostics-*.json` under `C:\QuadrantResults`. A file marked `needs review` contains readings for comparison. It is not a pass. If setup or UI Automation fails, record the failure, even if no JSON was produced.
4. Repeat during the administrator pass if Windows allows UI Automation to read the elevated window. If access is denied, record the gap and check the display manually. Keep the original privileges and security settings.

The equivalent command for an already signed-in guest, from a fresh Windows PowerShell process, is

```powershell
& "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File C:\QuadrantKit\diagnostics.ps1
```

The command needs an interactive desktop with the verified app open. Never run it in the SYSTEM account. The script rejects other users and paths. It does not meet the separate requirement for first-use sessions with real people.

## Review the results

Match `sha256`, the Windows build and app token to the pass. Record each case as passed, failed or unavailable. Retain disagreements and repeat uncertain readings. Keep JSON and screenshots private.

| Case | What the fixture does | What to verify |
| --- | --- | --- |
| Cancel | Stops a check during the first interval. | The app says it stopped and leaves no partial result. Record `cancelMs`. Confirm that a fresh check works. |
| Baseline | Adds no workload beyond the reference sampler. | Five readings take about ten seconds. Check processor average and peak, memory at the end and disk rates. A busy guest may have a high baseline. |
| Brief | Keeps one thread busy for about 800 ms. | Look for a temporary increase. A single high sample must never identify an app as the cause. One thread may have little effect on a PC with many cores. |
| Sustained | Keeps one thread busy for up to 11.5 seconds, touches 64 MiB of memory and writes 32 MiB to a fresh guest-only file. Windows removes it on close. | Compare PowerShell with its baseline. Check `fixtureActiveMs`, `fixtureCpuPercent`, `fixtureWorkingSetDelta` and `fixtureWrittenMiB`. One thread cannot saturate a multicore machine. A process may fall below the five largest entries. |

Compare the five Windows `Get-Counter` samples with the app's mean and peak. Compare available memory at the end using `windowsMemoryPercent`. The sample windows overlap but start at slightly different times. The capture includes PowerShell and UI Automation. Recheck large differences against Task Manager.

Disk rates cover the guest's physical disks as Windows sees them. Virtualisation and caching can affect those values. The script records the amount it wrote separately. Do not assign all drive traffic to the PowerShell process.

If a counter or accessibility label is missing, the result is incomplete. A displayed zero needs a valid Windows reading. Verify the unavailable state with the automated missing-counter fixture. Use a separate constrained guest for low-memory checks. This script refuses to start the sustained workload with less than 512 MiB available RAM or 256 MiB free on the guest drive.
