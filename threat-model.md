# Quadrant threat model

Last reviewed: December 2026, against version 3.0.0. Line numbers are left out on purpose because they move; each mitigation names the file and the function or test to look for.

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

### T6. A planted per-user uninstaller runs as administrator

Severity: high.

Mitigation in the code: when Quadrant is elevated, uninstallers registered under HKCU (which any standard user can write) are refused (`may_launch` in `programs.rs`). Test: `per_user_uninstallers_never_run_elevated`.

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
- Nothing is sent until the user picks a model in Settings.
- `ai.rs` is the only code that makes a network request. There is no telemetry and no update check.

### T10. Model replies inject content into the page

Severity: low.

Mitigation in the code: the reply is shown as text through `h()`, like everything else, so markup in it is not run.

## Residual risks

These are real and not yet fixed. They are listed so users and contributors can judge them.

1. **Unsigned binary.** `build.bat` does not sign `Quadrant.exe`. Windows SmartScreen will warn on first run, and users cannot check the file came from this project except by building it themselves.
2. **No auto-update.** Security fixes only reach users who download a new copy.
3. **Helper programs found by name.** `schtasks.exe`, `powershell.exe` and `explorer.exe` are started by bare name (`tasks.rs`, `security.rs`, `shell.rs`), and `msiexec.exe` likewise in `programs.rs`. Windows looks in the EXE's own folder first. A file with one of those names placed next to a portable `Quadrant.exe` (for example in Downloads) would run with Quadrant's rights, including administrator. Fix: start them by full path from the System folder.
4. **Unquoted uninstall commands.** A machine-wide `UninstallString` with spaces and no quotes is passed to `CreateProcessW` with no program name (`programs.rs`), so Windows may try `C:\Program.exe` first. Writing that entry, or that file, already needs administrator rights, so the extra risk is small.
5. **English-only scheduled tasks.** `tasks.rs` reads the output of `schtasks` by its English column names. On Windows in another language the page is likely to show an error or wrong states.
6. **One cleaner category recycles by path.** "Large old downloads" in `cleanup.rs` sends files to the Recycle Bin by path, not through a held handle, and without the `shell_safe` check. It re-checks the file and its real folder just before, but a fast swap could still race it.
7. **"Changed since the scan" is size and modified time only.** A file replaced by another of the same size within the same second would not be noticed. File ids are not compared.
8. **Recycling may become a permanent delete.** If the Recycle Bin cannot hold a file, the shell call used by the `trash` crate may delete it outright with no prompt. This is inferred from its flags and has not been tested.
9. **Protected locations come from environment variables.** The protected roots and the junk folders are worked out from variables such as `%SystemRoot%` (`fsops.rs`, `util.rs`). They are read from the user's own environment.
10. **The admin check fails open.** If Windows cannot answer whether the process is elevated, `is_elevated` in `elevation.rs` says no. That would let an HKCU uninstaller run (T6) in the rare case the check fails while elevated.
11. **The whole command list is reachable from page script.** `withGlobalTauri` is on, so any script that did get into the page could call every command. T8 is what stands in the way.
12. **Running elevated is broad.** Elevation is for the whole app, not per action. Every scan and inspection runs with full rights once the user restarts as administrator.
13. **Not yet checked on a real machine:** a full junk or privacy clean, and running as administrator (see the Status section of `README.md`).
