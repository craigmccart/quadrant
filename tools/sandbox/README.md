# Sandbox test kit

Use a fresh Windows Sandbox on Windows 11 Pro with virtualisation and Windows Sandbox enabled. This kit deliberately changes the disposable guest. Never run its PowerShell scripts on the host.

1. For a release test, verify the candidate and its attestation as described in the [release checklist](RELEASE.md). Put the verified `Quadrant.exe` and `Quadrant.exe.sha256` in the mapped build folder. For local development, use a separate folder with the current `build.bat` output and label the results as local.
2. Check the three `HostFolder` paths in [quadrant.wsb](quadrant.wsb). Map only the build and these scripts as read-only. Create an empty, private `C:\QuadrantSandbox\results` for this run. This is the only writable host share.
3. Double-click `quadrant.wsb` and follow the [guest checklist](CHECKLIST.md). Setup and launch compare the app with the mapped copy and check the checksum when present. Match the recorded hash to the host verification.

With the kit app open, use [Check performance readings](DIAGNOSTICS.md) for a bounded comparison with Windows. Keep each JSON file private. A completed script leaves the measured values for review.

Keep networking disabled here. Use a separate disposable Windows 11 machine for model setup and offline AI tests.
