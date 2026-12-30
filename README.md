<picture>
  <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/craigmccart/quadrant/master/assets/quadrant-logo-dark.png">
  <img src="https://raw.githubusercontent.com/craigmccart/quadrant/master/assets/quadrant-logo-light.png" alt="Quadrant" height="56">
</picture>

[![Licence](https://img.shields.io/github/license/craigmccart/quadrant?style=flat-square&label=licence&color=D2A85C)](LICENSE)
[![Platform](https://img.shields.io/badge/platform-Windows%2011%20x64-D2A85C?style=flat-square)](#prerequisites)
[![Built with](https://img.shields.io/badge/built%20with-Rust%20%2B%20Tauri%202-D2A85C?style=flat-square)](#tech-stack)

Quadrant checks storage, privacy, performance and security on Windows. Ask about a finding, inspect the evidence and choose what to change. The tools work without an AI model.

> **3.0.0-beta.1 is in testing.** The first Windows download is pending safety checks. The screenshots use example data.
>
> Quadrant runs scans and processes questions on this PC. The optional model download needs internet access. Microsoft WebView2, which displays the window, can make its own connections while the app is open. You do not need an account or API key.

![Quadrant Health Check, dark theme](assets/screenshot-dark.png)
![Quadrant Health Check, light theme](assets/screenshot-light.png)

Read the [case study](docs/case-study.md) for the security decisions, what testing led to and what is still open.

## Features

### Health Check

Use **Run Health Check** to inspect Space, Privacy, Speed and Security. **Review findings** opens the highest-priority tool. Each row also opens its own tool. Review your selection before confirming a clean.

The score is a guide. The dial hides the total if security settings could not be read. A high average cannot hide an individual protection problem. High memory use opens System for a closer look. A nearly full system drive opens Disk Map. After a change, run a fresh check.

**Recent activity** shows the last four receipts. Files moved to the Recycle Bin still occupy space. Only permanent removals contribute to the estimate of space freed.

### Ask Quadrant

Open **Ask Quadrant** or press **Ctrl+/**. Try “Which app is using my memory?” Choose **Check performance** and repeat the question when the readings are ready. A review button opens the relevant tool. You still confirm each change there.

Built-in guidance works offline. The optional **Qwen2.5 0.5B Instruct** model helps identify the topic of a question or follow-up. Quadrant supplies the figures, explanations and actions from its own checks. The assistant can misunderstand a question. Check the supporting reading before acting.

To add the model, open **Settings → Ask Quadrant** with standard rights. Check its name, size and source, then choose **Download model**. This fetches one Q4_K_M file from Qwen on Hugging Face (491,400,032 bytes). Quadrant checks the file against its [built-in specification](crates/core/src/local_ai.rs) before use. Choose **Remove model** in Settings to reclaim the space.

The model runs on the CPU through [llama.cpp](https://github.com/ggml-org/llama.cpp). It needs AVX2, FMA, F16C and BMI2, spare memory and space for the file plus 64 MiB. If setup is skipped, resources are low or the app is elevated, the tools and built-in guidance remain available.

### Check performance

In **System**, choose **Check performance** during a slowdown. The check takes five readings over about ten seconds. **Stop** cancels it. There is no background service.

Compare average CPU use, the peak, memory at the end and disk reads and writes. Process lists group matching names. Shared memory can appear in several entries. Windows can hide some processes or counters. One spike cannot explain a slowdown, and the disk totals cannot identify which app caused the traffic.

### Clean

- **Junk Cleaner** covers temporary files, Windows Update downloads, thumbnail cache, crash dumps, old logs, Prefetch data, the Recycle Bin, browser caches (Chrome, Edge, Brave, Firefox) and developer caches (NuGet, npm, pip).
- **Privacy** clears the recent files list, jump lists, and File Explorer and Run box history.
- **Duplicates** compares file contents. Review the copies marked **Keep** alongside those selected for removal.
- **Large Files** lists the biggest files first. The confirmation includes selections hidden by a search.
- **Disk Map** measures a drive or folder once, then lets you step in and out.

Junk Cleaner and Privacy act on whole categories. File previews show up to the 500 largest items. Windows lists and the Recycle Bin show totals. A clean includes eligible files found when cleaning begins.

### Optimise

- **Startup** lets you review and switch off apps that start with Windows.
- **Programs** lists installed software and starts each program's own uninstaller on request.
- **Scheduled Tasks** lets you review, enable or disable tasks.

### Inspect

- **Security** shows eight protection checks and directs you to Windows for changes.
- **Network** lists adapters and connections.
- **System** shows hardware, Windows version, memory and uptime.

### Optional server for Junk Cleaner

Junk Cleaner can separately ask [Ollama](https://ollama.com), LM Studio or a compatible server on this PC to summarise a junk scan. Ask Quadrant works independently of this setting.

- Turn on **Use a local model** in Settings. Choose **Check** to query the local server, then select a model yourself.
- **Ask local model** in Junk Cleaner sends category names, sizes, counts and ratings. It excludes file names and paths.
- The Rust core permits only loopback addresses, with redirects and proxies disabled. Choose a trusted local service. Quadrant cannot control what that separate program does.

## Safety model

Start with standard rights. Administrator mode applies to the whole app.

- File removal uses IDs checked in the Rust core against approved categories or a stored scan.
- Deleting never follows junctions or symlinks, and never removes a category's root folder.
- Windows system locations are protected and cannot be removed through Duplicates or Large Files.
- Large Files and Duplicates check file identity, size and timestamps. Duplicates rechecks the contents of a selected copy and a retained copy before removal. Locked or changed files are skipped.
- Security checks report protection settings and point to Windows for changes. Quadrant leaves the settings alone.
- The web view has a strict Content Security Policy, no Tauri plugins, and builds every element from text, never from HTML strings, because file and program names are untrusted.
- Release builds ignore the WebView2 override environment variables.

## Status

The beta targets **Windows 11 x64** with WebView2. Windows 10 compatibility is unverified. Scheduled Tasks needs Windows in English. Version 2.1 of the old WinScan app is archived at the `python-2.1` tag.

The [release checklist](tools/sandbox/RELEASE.md) tracks isolated Windows checks, offline model tests and first use by real people. Verification of the candidate is still outstanding. Use disposable environments for clean-up and administrator testing.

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
- To build the native CPU engine, install [CMake](https://cmake.org/download/) and [LLVM with libclang](https://rust-lang.github.io/rust-bindgen/requirements.html). Put `cmake.exe` on `PATH` and set `LIBCLANG_PATH` to the folder containing `libclang.dll`, usually `C:\Program Files\LLVM\bin`. Building does not download model weights.

## Quick Start

```bat
:: Build and run a debug copy
run.bat

:: Build the portable release to dist\Quadrant.exe
build.bat
```

The portable build includes the CPU engine and links the MSVC runtime statically. See [Contributing](CONTRIBUTING.md) for the release flags. The model is stored separately in the current user's local application data under `Quadrant\models`.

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

Run the core suite with `cargo test -p quadrant-core --locked`. Leave tests involving the real Recycle Bin to a disposable guest.

With Python, Playwright and Microsoft Edge available, `python tools/check-ui.py` exercises the browser preview with mock data. See [Contributing](CONTRIBUTING.md) for the other checks.

## Tech Stack

Rust, Tauri 2, WebView2, plain HTML/CSS/JavaScript. Typefaces: Fraunces, Schibsted Grotesk and IBM Plex Mono (SIL Open Font Licence). Icons from [Lucide and Feather](ui/img/LICENSE-Lucide.txt) under ISC and MIT. See **Settings → Licences and notices** for the bundled notices.

## Licence

MIT. See [LICENSE](LICENSE).
