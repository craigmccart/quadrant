# Sandbox test kit

Use a fresh Windows Sandbox on Windows 11 Pro with virtualisation and Windows Sandbox enabled. This kit deliberately changes the disposable guest. Never run its PowerShell scripts on the host.

1. For a release test, verify the candidate and its attestation as described in the [release checklist](RELEASE.md). Put the verified `Quadrant.exe` and `Quadrant.exe.sha256` in the mapped build folder. For local development, use a separate folder with the current `build.bat` output and label the results as local.
2. Check the three `HostFolder` paths in [quadrant.wsb](quadrant.wsb). Map only the build and these scripts as read-only. Create an empty, private `C:\QuadrantSandbox\results` for this run. This is the only writable host share.
3. Double-click `quadrant.wsb` and follow the [guest checklist](CHECKLIST.md). Setup and launch compare the app with the mapped copy and check the checksum when present. Match the recorded hash to the host verification.

Setup checks the registered WebView2 version, client state path and Microsoft signatures on the browser and x64 loader. A stale registration can remain after installation. If verification fails, keep the logs and use a fresh guest with a working runtime.

Setup requires a non-elevated desktop with medium integrity. It stops before planting test data if the desktop is elevated or its rights are unknown. The administrator shortcut requests elevation before starting Quadrant. Both shortcuts check the desktop, setup result, launcher token, seeded user and app token. Stop on wrong or unreadable rights.

With the kit app open, use [Check performance readings](DIAGNOSTICS.md) for a bounded comparison with Windows. Keep each JSON file private. A completed script leaves the measured values for review.

Keep networking disabled here. Use a separate disposable Windows 11 machine for model setup and offline AI tests.

## Testing with a separate profile

If Sandbox always starts with an elevated desktop, the supplied shortcuts cannot run both passes. A restricted administrator process can still have high integrity. Keep the kit guards in place.

For a separate controlled run, use a fresh offline guest and an account-aware test harness. The supplied kit does not create this account. Keep the administrator as the controller. Create a disposable local user outside Administrators and load its profile. Seed its folders, registry hive and drive settings by user SID. Have that user populate the Recycle Bin, launch the verified app and restore the selected files. Check that the app owner matches the seeded SID, with `elevated=no` and `integrity=Medium`. Collect receipts and compare hashes for that same user.

Use fresh fixtures and private results for the administrator run. Separate launches leave the in-app restart in step 66 unverified.
