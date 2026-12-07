<picture>
  <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/craigmccart/quadrant/master/assets/quadrant-logo-dark.png">
  <img src="https://raw.githubusercontent.com/craigmccart/quadrant/master/assets/quadrant-logo-light.png" alt="Quadrant" height="56">
</picture>

[![Licence](https://img.shields.io/github/license/craigmccart/quadrant?style=flat-square&label=licence&color=D2A85C)](LICENSE)
[![Platform](https://img.shields.io/badge/platform-Windows%2010%20%7C%2011-D2A85C?style=flat-square)](#prerequisites)
[![Built with](https://img.shields.io/badge/built%20with-Rust%20%2B%20Tauri%202-D2A85C?style=flat-square)](#tech-stack)

**Honest PC care for Windows. One Health Check, four areas, no scare tactics.**

Quadrant looks at your PC across four areas (Space, Privacy, Speed and Security), shows you exactly what it found, and only removes or changes something after you say so.

> 100% local. No account, no telemetry, no upsell, no API keys. Nothing leaves your machine.

![Quadrant Health Check, dark theme](assets/screenshot-dark.png)
![Quadrant Health Check, light theme](assets/screenshot-light.png)

## Why this exists

Most PC cleaners earn their money by worrying you. They show a big red number, hide what they are about to delete, and nag you to upgrade. Some run with administrator rights and very little care about what they touch.

Quadrant is the opposite: a small, open tool that tells you plainly what is on your PC, lets you look at every file before it goes, and treats deleting things as the risky operation it is.

## How Quadrant is different

- **It shows before it removes.** Every category can be opened to see the files inside. Nothing is cleared by a scan.
- **No invented urgency.** The score is worked out from four plain measures. Red is only used when something is actually wrong.
- **Security settings are read-only.** Quadrant reports on antivirus, firewall, drive encryption and the rest, then opens the right Windows page. It never changes them itself.
- **Built to be safe when elevated.** See the safety model below.
- **One portable file.** About 13 MB, no installer, no background service.

## Features

### Health Check

One pass over all four areas, with a score out of 100 and a dial that shows each area separately. It only reads. You then choose what to act on.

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

- Quadrant will only talk to a model server on this PC (`127.0.0.1`). Any other address is refused in the Rust core, so a scan cannot be sent elsewhere.
- The model only sees category names and sizes, never file names or paths.
- It is off until you choose a model in Settings. Without one, no request is made.

## Safety model

Deleting files with administrator rights is where cleaners do damage, so the rules are strict and each one has a test:

- The interface can only ask for things by id, never by file path. Ids are checked in the Rust core against a fixed allowlist of categories or the scan it just ran.
- Deleting never follows junctions or symlinks, and never removes a category's root folder.
- Windows system locations are protected and cannot be removed through Duplicates or Large Files.
- Files that changed since the scan are skipped. Locked files are counted as skipped, not forced.
- The web view has a strict Content Security Policy, no Tauri plugins, and builds every element from text, never from HTML strings, because file and program names are untrusted.
- Release builds ignore the WebView2 override environment variables.

## Status

Version 3.0.0 is a full rebuild in Rust. The old Python app (2.1) is preserved at the git tag `python-2.1` and is no longer built.

Checked so far on one Windows 11 PC: Health Check, the Junk Cleaner scan, Startup, Security, duplicate and large file removal on test files, and local model advice through Ollama. Not yet checked: a full junk or privacy clean on a real machine, and running as administrator. Scheduled Tasks currently needs Windows in English. Treat it as a beta.

## Download and check

Get Quadrant from the [Releases page](https://github.com/craigmccart/quadrant/releases). Download both `Quadrant.exe` and `Quadrant.exe.sha256`. It is one portable file with no installer: put it in any folder and run it.

It needs the WebView2 runtime, which comes with Windows 11 and current Windows 10.

Each release is built on GitHub Actions from this repository. It comes with a checksum file and a build attestation, so you can check your copy is the one this repository built.

### Windows SmartScreen

`Quadrant.exe` is not code-signed, and a new download has no reputation with Microsoft yet. So the first time you run it, Windows SmartScreen may show "Windows protected your PC". Choose **More info**, then **Run anyway**.

SmartScreen cannot tell you where an unsigned file came from. The two checks below can, so it is worth running them first.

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

- **Windows 10 or 11** with the WebView2 runtime (included with Windows 11 and current Windows 10)
- **Rust** to build from source - [rustup.rs](https://rustup.rs)

## Quick Start

```bat
:: Build and run a debug copy
run.bat

:: Build the portable release to dist\Quadrant.exe
build.bat
```

For a full clean of system folders, right-click the EXE and choose **Run as administrator**, or use the button inside the app.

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

97 unit tests cover the core, including every deletion rule. They use temporary folders and scratch registry keys only, never real system locations:

```bat
cargo test -p quadrant-core
```

To preview the interface on mock data without building the app, serve the `ui/` folder and open it in a browser.

## Tech Stack

Rust, Tauri 2, WebView2, plain HTML/CSS/JavaScript. Typefaces: Fraunces, Schibsted Grotesk and IBM Plex Mono (SIL Open Font Licence). Icons: Lucide (ISC).

## Licence

MIT. See [LICENSE](LICENSE).
