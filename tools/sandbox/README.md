# Sandbox test kit

This kit tests Quadrant inside Windows Sandbox, a throwaway copy of Windows that needs Windows 11 Pro with virtualisation on and "Windows Sandbox" ticked in Windows features. Build `dist\Quadrant.exe` with `build.bat` and create the folder `C:\QuadrantSandbox\results`. Then double-click `quadrant.wsb` here and follow `CHECKLIST.md`. Nothing runs on your own PC: every script refuses to work outside the sandbox. If your repo is not at `C:\Repos\WinScan`, change the two `HostFolder` paths in `quadrant.wsb` first.
