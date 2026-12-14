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
- Anything that sends data off the machine. The only network call Quadrant makes is to a loopback model server, and only when the user has turned AI advice on.
- Script or markup injection into the web view through file names, program names or other text read from the PC.

## Out of scope

- A clean that removes less than you expected. Open a normal issue.
- Problems in Windows, WebView2 or a local model server themselves.
- Attacks that already need administrator rights on the PC.
- Feature requests. Open a normal issue.

## How Quadrant is built to be safe

The details, with the file each rule lives in, are in [threat-model.md](threat-model.md). In short:

- **Ids, not paths.** The interface asks for things by id. The Rust core checks every id against a fixed category allowlist, a fresh listing, or the scan it is holding.
- **Careful deleting.** Files are opened without following reparse points and checked through the same handle that deletes them. Category roots are never removed. Locked files are skipped, not forced. Each rule has a unit test.
- **Protected locations.** Windows, Program Files, ProgramData, drive roots and system files cannot be removed through Duplicates or Large Files.
- **Read-only security checks.** The Security page only reports and opens the right Windows page. It never changes a setting.
- **Local AI only.** The model server address must be a loopback address. Redirects and proxies are off. The model receives category names, sizes, counts and ratings. File names and paths are excluded.
- **A locked-down web view.** A strict Content Security Policy, no Tauri plugins, and every element built from text, never from HTML strings.
- **No network otherwise.** No telemetry, no update check, no account.

## Contributing safely

If your change touches deleting, the command list in `src-tauri/src/commands.rs`, elevation or the AI endpoint check, say so in the pull request and include a test. See [CONTRIBUTING.md](CONTRIBUTING.md).
