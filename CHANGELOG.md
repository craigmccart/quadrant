# Changelog

All notable changes to Quadrant are recorded in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

Versions before 3.0.0 were WinScan, a Python app. Its last version, 2.1, is kept at the git tag `python-2.1`.

## [3.0.0-beta.1] - Unreleased

First public beta candidate for Windows 11 x64. Quadrant is a portable Windows PC care app. It looks at your PC across four areas (Space, Privacy, Speed and Security), shows you what it found, and only removes or changes something after you say so.

### Changed

- Health Check shows why an area needs review. High memory opens System and a nearly full system drive opens Disk Map. The score explanation, storage and recent activity are available on the dashboard.
- Large Files and Duplicates show every selection for review, including items hidden by a filter. Duplicate sets also show the retained copies.
- Individual security findings override a reassuring average. Incomplete checks hide the overall score. Cleaning, file removal, startup changes and the temporary-file age setting invalidate the last result.
- Recycled bytes are tracked separately from space freed. Previous receipts remain readable. Moves require a shell recycle request and confirmation of the item in the bin.
- Optional Junk Cleaner advice requires explicit opt-in, a local server check and a model selection. Opening Settings contacts no server.
- Bundled licence notices are available offline in Settings.
- Portable builds link the MSVC runtime statically. Building from source now requires CMake and LLVM with libclang.
- Rebuilt from scratch: a Rust core with a Tauri 2 shell, replacing the Python and CustomTkinter app (WinScan 2.1). The window is plain HTML, CSS and JavaScript in WebView2. The old app is kept at the tag `python-2.1` and is no longer built.
- Renamed from WinScan to Quadrant, with a new look in dark and light themes and a new app icon.
- Questions and scan results stay on the PC. No account or API key is needed.

### Added

- **Ask Quadrant** helps users understand scan results and open the relevant tool. An optional Qwen2.5 0.5B Instruct model classifies questions locally. The app supplies measured answers and built-in guidance without the model. Chat cannot approve a change.
- **Check performance** samples CPU use and physical disk activity for about ten seconds. It shows memory at the end, process rankings and Quadrant's own usage. Users can stop or repeat the check.
- **Health Check**: one read-only pass over all four areas, with a score out of 100 and a dial for each area.
- **Junk Cleaner**: temporary files, Windows Update downloads, thumbnail cache, crash dumps, old logs, Prefetch data, the Recycle Bin, browser caches (Chrome, Edge, Brave, Firefox) and developer caches (NuGet, npm, pip). File previews show up to 500 items per category.
- **Privacy**: recent files, jump lists, and File Explorer and Run box history.
- **Duplicates** (compares file contents and always keeps one copy), **Large Files** and **Disk Map**.
- **Startup** (switch apps off), **Programs** (start a program's own uninstaller) and **Scheduled Tasks** (enable or disable).
- **Security** (eight read-only checks, each linked to the Windows page where you can change it), **Network** and **System**.
- Optional advice from a local model: it explains a junk scan in plain English and suggests an order to clear things in. It receives category names, sizes, counts and ratings. It is off until you pick a model in Settings.
- Settings for theme (Auto, Dark, Light), text size, and whether Large Files and Duplicates use the Recycle Bin or delete permanently.
- A short history of past clean-ups on the Health Check page, kept on this PC with counts and sizes only.
- A button to restart as administrator, for cleaning that needs it.

### Removed

- The `legacy/` folder with the Python app, the old WinScan icon and other leftovers. 2.1 is still at the tag `python-2.1`.

### Security

- Rust checks removal IDs, protects category roots and skips locked files. Deletion never follows junctions or symlinks. Large Files and Duplicates check the scanned file identity and timestamps. Duplicates verifies the content of a retained copy before removal.
- Recycling, including the "Large old downloads" category, checks the file through a handle it holds while recycling, and refuses names Windows would read differently (a trailing dot or space, device names such as `NUL`).
- Windows programs Quadrant starts (schtasks, PowerShell, Explorer, msiexec, mmc and the UAC settings) are started by full path from the real System or Windows folder, so a file with the same name placed next to `Quadrant.exe` cannot run in their place.
- Uninstall commands are read into a full program path. An unquoted path with spaces cannot be redirected to a planted `C:\Program.exe`, and a command that does not point to an existing file is refused, with a pointer to Installed apps in Windows Settings.
- Per-user uninstallers are refused while Quadrant runs as administrator. If Windows cannot say whether Quadrant is elevated, its safety checks assume it is.
- While Quadrant runs as administrator, or cannot tell, it does not open Windows pages through file associations a standard user could change. Task Scheduler and the UAC settings open directly. For other pages, such as Windows Settings and Windows Security, Quadrant names the page so you can open it yourself.
- The scheduled task list is read as whole records, so text in one task's comment cannot show false details for another task or hide a task.
- The only external request from Quadrant's own code is the optional model download. Rust checks the HTTPS destination, pinned revision, size and SHA-256. Setup, removal and inference require standard rights. Ordinary clean-up protects the model directory. Microsoft WebView2 can make its own connections while the app is open.
- Junk Cleaner can separately use a loopback model server with redirects and proxies disabled.
- The web view has a strict Content Security Policy and no Tauri plugins. Release builds ignore the WebView2 override environment variables.
- Every pull request and every push to master runs formatting, lint, tests and a release build, plus gitleaks, cargo-deny (RustSec advisories, licences and sources), CodeQL and dependency review. Actions are pinned to commit SHAs with least-privilege permissions. The lockfile now includes glib 0.22.11 and removes the need for the Linux-only RUSTSEC-2024-0429 exception. Dependency review runs on pull requests.
- Added a security policy with private reporting, a contributing guide, a code of conduct and a threat model.
- Release builds are not code-signed. Each one comes with a SHA-256 checksum file and a GitHub build provenance attestation. The file released is the one that was tested, not a new build. See [Download and check](https://github.com/craigmccart/quadrant#download-and-check).

### Known gaps

This build is awaiting isolated Windows testing and first-time user review.

- Windows 10 is unverified. Full junk and privacy cleans and elevation checks remain outstanding for this build.
- Scheduled Tasks needs Windows in English.
- Model setup, offline answers and performance readings still need verification on the release build. The optional CPU model requires compatible hardware and sufficient free memory.
- `Quadrant.exe` is not code-signed, so SmartScreen may warn the first time you run it.
- There are no automatic updates. Fixes reach you only when you download a new copy.
- Disabled and undersized Recycle Bins require isolated Windows validation before publication.
- Running as administrator applies to the whole app, not to single actions.

The full list, with the reasoning, is in [threat-model.md](https://github.com/craigmccart/quadrant/blob/master/threat-model.md).

[3.0.0-beta.1]: https://github.com/craigmccart/quadrant/releases/tag/v3.0.0-beta.1
