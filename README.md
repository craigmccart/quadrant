<picture>
  <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/craigmccart/quadrant/master/assets/quadrant-logo-dark.png">
  <img src="https://raw.githubusercontent.com/craigmccart/quadrant/master/assets/quadrant-logo-light.png" alt="Quadrant" height="56">
</picture>

[![Licence](https://img.shields.io/github/license/craigmccart/quadrant?style=flat-square&label=licence&color=D2A85C)](LICENSE)
[![Platform](https://img.shields.io/badge/platform-Windows%2011%20x64-D2A85C?style=flat-square)](#prerequisites)
[![Built with](https://img.shields.io/badge/built%20with-Rust%20%2B%20Tauri%202-D2A85C?style=flat-square)](#tech-stack)

**Honest PC care for Windows. One Health Check, four areas, no scare tactics.**

Quadrant looks at your PC across four areas (Space, Privacy, Speed and Security), shows you exactly what it found, and only removes or changes something after you say so.

> **3.0.0-beta.1 is in testing.** The first Windows download is pending safety checks. The screenshots use example data.
>
> Scans run locally. No account, telemetry, upsell or API keys.

![Quadrant Health Check, dark theme](assets/screenshot-dark.png)
![Quadrant Health Check, light theme](assets/screenshot-light.png)

## Why this exists

A PC cleaner needs to earn trust before it removes anything. Quadrant starts with a read-only check. You choose which findings to review, inspect the details and confirm any changes.

## How Quadrant is different

- **It shows before it removes.** File previews show up to the 500 largest items per category. Windows lists and the Recycle Bin show totals. Cleaning applies to the entire selected category, including eligible files found when cleaning begins.
- **No invented urgency.** The score is worked out from four plain measures. Red is only used when something is actually wrong.
- **Security settings are read-only.** Quadrant reports on antivirus, firewall, drive encryption and the rest, then opens the right Windows page. It never changes them itself.
- **Built to be safe when elevated.** See the safety model below.
- **One portable file.** No installer or background service.

## Features

### Health Check

Use **Run Health Check** to inspect Space, Privacy, Speed and Security. **Review findings** opens the highest-priority tool. Each row also opens its own tool. Review your selection before confirming a clean.

The score is a guide. The dial hides the total if security settings could not be read. A high average cannot hide an individual protection problem. After a change, run a fresh check.

**Recent activity** shows the last four receipts. Files moved to the Recycle Bin still occupy space. Only permanent removals contribute to the estimate of space freed.

### Clean

- **Junk Cleaner**: temporary files, Windows Update downloads, thumbnail cache, crash dumps, old logs, Prefetch data, the Recycle Bin, browser caches (Chrome, Edge, Brave, Firefox) and developer caches (NuGet, npm, pip).
- **Privacy**: recent files list, jump lists, and File Explorer and Run box history.
- **Duplicates**: compares file contents, not names. One copy of every file is always kept.
- **Large Files**: biggest files first, with where each one lives.
- **Disk Map**: measures a drive or folder once, then lets you step in and out.

### Optimise

- **Startup**: see and switch off apps that start with Windows.
- **Programs**: installed programs, with a button that starts each program's own uninstaller.
- **Scheduled Tasks**: view tasks and enable or disable them.

### Inspect

- **Security**: eight protection checks, each linked to the Windows page where you can change it.
- **Network**: adapters and connections.
- **System**: hardware, Windows version, memory and uptime.

### Optional local AI advice

Quadrant can ask a model running on your own PC to explain a junk scan in plain English and suggest an order to clear things in. It works with [Ollama](https://ollama.com), LM Studio, or anything else that offers the same local API. No account, no API key, no cost.

- Turn on **Use a local model** in Settings. Choose **Check** to query the local server, then select a model yourself.
- **Ask local model** in Junk Cleaner sends category names, sizes, counts and ratings. It excludes file names and paths.
- The Rust core permits only loopback addresses, with redirects and proxies disabled. Choose a trusted local service. Quadrant cannot control what that separate program does.

## Safety model

Deleting files with administrator rights is where cleaners do damage, so the rules are strict and each one has a test:

- The interface can only ask for things by id, never by file path. Ids are checked in the Rust core against a fixed allowlist of categories or the scan it just ran.
- Deleting never follows junctions or symlinks, and never removes a category's root folder.
- Windows system locations are protected and cannot be removed through Duplicates or Large Files.
- Large Files and Duplicates skip files whose size or modified time has changed since the scan. Locked files are counted as skipped, not forced.
- The web view has a strict Content Security Policy, no Tauri plugins, and builds every element from text, never from HTML strings, because file and program names are untrusted.
- Release builds ignore the WebView2 override environment variables.

## Status

The beta targets **Windows 11 x64** with WebView2. Windows 10 compatibility is unverified. Scheduled Tasks needs Windows in English. Version 2.1 of the old WinScan app is archived at the `python-2.1` tag.

The [release checklist](tools/sandbox/RELEASE.md) tracks outstanding Windows Sandbox and first-time user tests. Previous Windows 11 checks do not establish safety for this build. Use a disposable environment for clean-up and administrator testing.

## Download and check

When published, the [Releases page](https://github.com/craigmccart/quadrant/releases) will list the portable `Quadrant.exe` and `Quadrant.exe.sha256`. Download both from the same release. There is no automatic updater.

### Windows SmartScreen

The beta is unsigned. Windows may warn when you open it. Check both the hash and build provenance before running it. Stop if the checks fail or the origin is unclear. These checks establish integrity and origin. They cannot establish that a program is safe.

### Check the checksum

This shows your copy matches the file on the release page, byte for byte. In PowerShell, go to the folder you downloaded to and run:

```powershell
Get-FileHash .\Quadrant.exe -Algorithm SHA256
```

Compare the `Hash` it prints with the long string at the start of `Quadrant.exe.sha256` (you can open it in Notepad). Upper or lower case does not matter.

Or let PowerShell compare them. This prints `True` when they match and `False` when they do not:

```powershell
(Get-FileHash .\Quadrant.exe -Algorithm SHA256).Hash -eq (Get-Content .\Quadrant.exe.sha256).Split(' ')[0]
```

If they do not match, delete the download and get it again from the Releases page.

### Check where it was built

This needs [GitHub CLI](https://cli.github.com), signed in with a GitHub account (run `gh auth login` once). Then, in the download folder:

```powershell
gh attestation verify .\Quadrant.exe --repo craigmccart/quadrant
```

A pass means the file was built by this repository's GitHub Actions workflow, from a commit in this repository, and has not changed since. If the file was changed, or built somewhere else, the check fails.

Prefer to build it yourself? See [Quick Start](#quick-start).

## Prerequisites

- Windows 11 x64 with WebView2
- [Rust for MSVC](https://rustup.rs) and [Microsoft C++ Build Tools](https://v2.tauri.app/start/prerequisites/) with Desktop development with C++ and a Windows SDK. CI uses Rust 1.96.1.

## Quick Start

```bat
:: Build and run a debug copy
run.bat

:: Build the portable release to dist\Quadrant.exe
build.bat
```

Start with standard rights. Administrator mode applies to the whole app. Check elevated operations only in an isolated test environment during beta preparation.

## Project Structure

```
quadrant/
├── crates/core/     # quadrant-core: all scanning, cleaning and inspection logic. No UI code.
├── src-tauri/       # The app shell. commands.rs lists everything the interface may call.
├── ui/              # The interface: plain HTML, CSS and JS modules. No bundler, no npm.
├── tools/           # Dev scripts: icon sprite, app icon and logo builders, and a screenshot driver.
├── brand.md         # Design direction, fonts and palette.
└── AGENTS.md        # AI assistant project context.
```

## Testing

Run the core suite with `cargo test -p quadrant-core --locked`. Two tests that would touch the real Recycle Bin are excluded by default.

With Python, Playwright and Microsoft Edge available, `python tools/check-ui.py` exercises the browser preview with mock data. See [Contributing](CONTRIBUTING.md) for the other checks.

## Tech Stack

Rust, Tauri 2, WebView2, plain HTML/CSS/JavaScript. Typefaces: Fraunces, Schibsted Grotesk and IBM Plex Mono (SIL Open Font Licence). Icons from [Lucide and Feather](ui/img/LICENSE-Lucide.txt) under ISC and MIT. See **Settings → Licences and notices** for the bundled notices.

## Licence

MIT. See [LICENSE](LICENSE).
