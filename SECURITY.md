# Security

## Reporting vulnerabilities

Please do not open a public issue for a security problem. Report it privately instead:

1. Go to the [Security tab](https://github.com/craigmccart/quadrant/security) of this repository.
2. Choose **Report a vulnerability**.
3. Describe what you found and how to reproduce it.

You can also email craig.mccart@outlook.com.

Quadrant is maintained by one person, so there is no bug bounty, but every report will be acknowledged and looked at. Significant findings will be credited in the release notes unless you would rather stay anonymous.

## Supported versions

| Version | Supported |
|---------|-----------|
| 3.x (Rust) | Yes |
| 2.x (Python, tag `python-2.1`) | No |

## In scope

Quadrant deletes files and changes system settings, often with administrator rights, so these matter most:

- Anything that makes Quadrant delete, recycle or change something the user did not choose. That includes following a junction or symlink out of a folder, removing a category's root folder, or touching a protected Windows location.
- Anything that escapes the id and allowlist model: getting the interface to act on a path, registry key, task or program that did not come from the core's own allowlist or scan.
- Anything that lets a standard user or a file on disk gain privilege when Quadrant runs elevated. For example, getting it to run a program of your choosing as administrator.
- Anything that sends questions, scan results or local identifiers off the PC. Report an unexpected model download, a download from an unapproved destination or any way to replace the verified model.
- Any way for model output or a chat reply to approve a change, bypass review, act on an obsolete result or run the built-in model as administrator.
- Script or markup injection into the web view through file names, program names or other text read from the PC.

## Out of scope

- A clean that removes less than you expected. Open a normal issue.
- Problems in Windows, WebView2 or a local model server themselves.
- Attacks that already need administrator rights on the PC.
- Feature requests. Open a normal issue.

## How Quadrant is built to be safe

See the [threat model](threat-model.md) for the implementation and remaining risks.

- **Checked selections.** The Rust core checks file removal IDs against approved categories or the current scan. Startup and program changes require a fresh listing.
- **Careful deleting.** Files are opened without following reparse points and checked through the same handle that deletes them. Category roots are never removed. Locked files are skipped, not forced. Each rule has a unit test.
- **Protected locations.** Duplicates and Large Files protect Windows, Program Files, ProgramData, drive roots and system files. Clean-up and removal also protect the model folder, including partial downloads.
- **Read-only security checks.** The Security page only reports and opens the right Windows page. It never changes a setting.
- **Ask Quadrant.** The optional CPU model classifies questions locally. The app supplies the measured answers and review destinations. Chat cannot approve actions. Download, removal and inference require standard rights.
- **Optional download.** Choosing **Download model** requests a fixed Qwen2.5 Instruct file over HTTPS. Rust enforces the source, allowed delivery hosts, byte count and SHA-256. The download request carries no question or scan data. The host can see ordinary request information such as the source IP address.
- **Optional Junk Cleaner server.** A separate opt-in feature sends category names, sizes, counts and ratings to a loopback address. Redirects and proxies are disabled. Choose a trusted service because Quadrant cannot control that program's network use.
- **A locked-down web view.** A strict Content Security Policy, no Tauri plugins, and every element built from text, never from HTML strings.
- **No other requests from Quadrant's own code.** It has no telemetry, update check or account.
- **WebView2 connections.** Microsoft WebView2 displays the window and can make its own connections while the app is open, including before any download. Quadrant does not control or inspect them. The Content Security Policy does not let Quadrant's own page load or fetch anything from outside addresses.

## Contributing safely

If your change affects deletion, the command list, elevation, model handling or network access, explain it in the pull request and include a test. See [CONTRIBUTING.md](CONTRIBUTING.md).
