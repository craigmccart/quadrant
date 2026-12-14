# Quadrant threat model

Last reviewed: December 2026, against version 3.0.0-beta.1. Line numbers are left out on purpose because they move; each mitigation names the file and the function or test to look for.

## What Quadrant is

A portable Windows app that looks at a PC and, only when the user says so, cleans junk, recycles duplicate or large files, switches startup items and scheduled tasks on or off, and starts a program's own uninstaller. It often runs as administrator, because some junk folders need it.

It is one EXE. The window is a web page shown in WebView2. All the real work happens in a Rust core (`crates/core`). The app shell (`src-tauri`) connects the two.

What it protects:

- The user's files and Windows itself, from being removed or changed without the user choosing it.
- Administrator rights, when the app is elevated, from being used by anything other than the user.
- Information about the PC (file names, paths, user name), from leaving the machine.

## Trust boundaries

**1. Web view to Rust core.** The page is treated as untrusted. It can only call the commands listed in `src-tauri/src/commands.rs`. It sends ids, not paths, and the core checks every id. Text shown on the page, such as file and program names, comes from the PC and is also untrusted.

**2. Standard to elevated.** When Quadrant runs as administrator, anything it reads from places a standard user can write (HKCU, the user profile, files next to the EXE) could be planted to steer what the elevated app does.

**3. Quadrant to the local model server.** Optional. Quadrant talks to Ollama or LM Studio on the same PC over plain HTTP. The model server is a separate program Quadrant does not control, so its replies are untrusted text.

**4. Quadrant to the file system and registry.** Between a scan and a clean, files can change. Folders can be swapped for junctions. Another program can hold a file open.

## Main threats and what stops them today

Severity is the maintainer's estimate of the harm if the mitigation were missing, on a PC where Quadrant runs elevated.

### T1. The page asks the core to delete an arbitrary path

Severity: high.

Mitigations in the code:

- Clean commands take category ids. `crates/core/src/cleanup.rs` checks each one against the fixed `DEFS` allowlist before doing anything.
- Large Files and Duplicates take numeric ids that index the scan the core is holding in `AppState` (`src-tauri/src/state.rs`, `crates/core/src/largefiles.rs`, `crates/core/src/duplicates.rs`). Duplicates refuses to remove every copy in a group.
- Startup and Programs ids are matched against a fresh listing (`crates/core/src/startup.rs`, `crates/core/src/programs.rs`).
- Scheduled tasks are the one place the page sends a task path rather than an id. `crates/core/src/tasks.rs` only acts if that path matches a fresh listing, and tasks under `\Microsoft\` are never listed.
- `reveal` takes a path but only opens Explorer at it; it does not delete or change anything.

### T2. A junction or symlink makes a clean reach outside its folder

Severity: high.

Mitigations in the code:

- Deleting opens each file with `FILE_FLAG_OPEN_REPARSE_POINT` and checks the real path through the same handle it then deletes with (`delete_checked` in `crates/core/src/fsops.rs`).
- The folder walk does not descend into reparse points (`crates/core/src/fsops/walk.rs`).
- A junction found inside a junk folder is removed as a link. Its target is not touched.
- Tests: `delete_checked_removes_a_junction_not_its_target` and `recycling_checks_the_real_path_behind_a_junction` in `fsops.rs`, `junction_inside_root_is_removed_as_a_link` in `cleanup.rs`, `junctions_are_not_followed` in `largefiles.rs` and `duplicates.rs`.

### T3. A clean removes a category's root folder or a Windows location

Severity: high.

Mitigations in the code:

- Only items strictly inside a category root qualify, and roots are vetted before use (`root_is_safe` in `cleanup.rs`). Tests: `children_deleted_root_kept`, `suspicious_roots_are_refused`.
- Duplicates and Large Files refuse protected paths: anything under Windows, Program Files or ProgramData, drive roots, `pagefile.sys`, `hiberfil.sys` and `swapfile.sys`, `$Recycle.Bin`, `System Volume Information`, and any path that is not a plain absolute path (`Protector` in `fsops.rs`). This is checked when the list is built and again on the real path behind the open handle.

### T4. A file changes between the scan and the clean

Severity: medium.

Mitigations in the code:

- Large Files and Duplicates compare size and modified time with the scan and skip the file if either changed (`fsops.rs`).
- The cleaner re-checks age and size through the handle just before deleting.
- Locked files are counted as skipped, not forced. Tests: `locked_files_are_skipped_not_fatal` in `cleanup.rs`, `locked_files_are_reported_not_fatal` in `fsops.rs`.

### T5. The Recycle Bin call misreads a file name

Severity: medium.

Mitigation in the code: `shell_safe` in `fsops.rs` refuses names the Windows shell would read differently (a trailing dot or space, device names such as `CON` or `NUL`, `.` and `..`). Test: `names_the_shell_would_misread_are_not_recycled`.

Large Files, Duplicates and Large old downloads keep the checked handle open while the shell works. The shell operation requests recycling, refuses a pre-delete callback that lacks the recycle flag, and requires a newly created bin item before reporting a successful move. No second permanent deletion is attempted. This still needs verification in Windows Sandbox. A trailing-dot name can fail the earlier metadata check and appear as changed since the scan.

### T6. A planted per-user uninstaller runs as administrator

Severity: high.

Mitigation in the code: when Quadrant is elevated, uninstallers registered under HKCU (which any standard user can write) are refused (`may_launch` in `programs.rs`). Test: `per_user_uninstallers_never_run_elevated`.

An unknown elevation state is treated as elevated. Windows helpers use full paths from the Windows or System directory. Uninstall commands must resolve to an existing program, with ambiguous or unexpanded variable paths refused. User-controlled associations are restricted when elevated.

### T7. A startup or task toggle is used to run something

Severity: medium.

Mitigations in the code:

- Startup items are switched off by writing a `StartupApproved` record, the same way Task Manager does. Nothing is deleted, and RunOnce items are refused (`startup.rs`).
- Scheduled tasks are switched by running `schtasks.exe /Change /TN <path> /ENABLE` or `/DISABLE` with each argument passed separately, not through a shell (`tasks.rs`).

### T8. Script injection into the web view

Severity: high, because the page can call every command.

Mitigations in the code:

- Every element is built with `h()` from `ui/js/dom.js`, never from HTML strings.
- The Content Security Policy in `src-tauri/tauri.conf.json` allows scripts and styles only from the app itself, with no `unsafe-inline`. `freezePrototype` is on.
- No Tauri plugins are installed (`src-tauri/Cargo.toml`), and `src-tauri/capabilities/default.json` grants only event listening.
- Release builds clear the `WEBVIEW2_*` override variables before the web view starts, so an environment variable cannot open a debugging port or swap the browser (`src-tauri/src/lib.rs`).

### T9. Scan data is sent off the machine

Severity: medium.

Mitigations in the code:

- `local_endpoint` in `crates/core/src/ai.rs` accepts only `http://127.0.0.1`, `http://localhost` or `http://[::1]` with an optional port. `localhost` is rewritten to `127.0.0.1`, so no name lookup happens.
- The HTTP client has redirects and proxies turned off.
- The prompt carries only category names, sizes, counts and ratings. Path-like words and the user, computer and domain names are scrubbed. Test: `prompt_carries_categories_only`.
- Opening Settings sends nothing. After opt-in, Check lists models on the chosen local server. Advice requires a separate model selection and user request. These UI choices are separate from the loopback restriction enforced by Rust.
- `ai.rs` is the only code that makes a network request. There is no telemetry and no update check.

### T10. Model replies inject content into the page

Severity: low.

Mitigation in the code: the reply is shown as text through `h()`, like everything else, so markup in it is not run.

## Residual risks

- **Unsigned binary.** SmartScreen may warn. Published downloads should be checked against their SHA-256 and GitHub build attestation.
- **No automatic updates.** Users need to download a new version for fixes.
- **Language support.** Scheduled Tasks relies on English field names in Windows output.
- **Changed files.** Large Files and Duplicates compare size and modified time. These do not establish file identity. Category cleaning lists eligible items again when it starts.
- **Recycle Bin.** A shell callback is evidence of the reported operation. Check actual recovery, including disabled and undersized bins, using the [Sandbox kit](tools/sandbox/CHECKLIST.md). Missing confirmation is reported separately from success.
- **Environment variables.** Some protected roots and cleaning targets are derived from the process environment.
- **Web view.** Page scripts can call all exposed commands. The core checks ids and paths independently of the UI.
- **Elevation.** Administrator mode applies to the whole process. Full standard and elevated passes remain outstanding for this beta.
