# Quadrant threat model

Last reviewed: December 2026, against version 3.0.0-beta.1. Line numbers are left out on purpose because they move; each mitigation names the file and the function or test to look for.

## What Quadrant is

A portable Windows app that looks at a PC and, only when the user says so, cleans junk, recycles duplicate or large files, switches startup items and scheduled tasks on or off, and starts a program's own uninstaller. It often runs as administrator, because some junk folders need it.

The portable EXE includes the local inference engine. The optional model is a separate data file. WebView2 displays the app. The Tauri shell (`src-tauri`) connects it to a Rust core (`crates/core`).

What it protects:

- The user's files and Windows itself, from being removed or changed without the user choosing it.
- Administrator rights, when the app is elevated, from being used by anything other than the user.
- Information about the PC (file names, paths, user name), from leaving the machine.

## Trust boundaries

**1. Web view to Rust core.** The page is treated as untrusted. It can only call the commands listed in `src-tauri/src/commands.rs`. File removal uses IDs checked in Rust. Text read from the PC, including file, program and process names, is untrusted.

**2. Standard to elevated.** When Quadrant runs as administrator, anything it reads from places a standard user can write (HKCU, the user profile, files next to the EXE) could be planted to steer what the elevated app does.

**3. Junk Cleaner to a local model server.** This optional feature uses plain HTTP on loopback. Ollama, LM Studio or another local service controls its own logging and network use. Its replies are untrusted text.

**4. Quadrant to the file system and registry.** Between a scan and a clean, files can change. Folders can be swapped for junctions. Another program can hold a file open.

**5. Model setup to the internet.** In Quadrant's own code, only the user-requested download may reach external hosts. The model provider and delivery network can observe the file requested, timing and client IP. They receive no scan or chat content.

**6. Ask Quadrant to the native inference engine.** The app runs the verified model locally with standard rights. The model classifies questions. Only the app resolves a topic into an answer and a permitted review destination.

**7. WebView2 to the internet.** Microsoft WebView2 is a separate runtime that displays the page. Isolated tests recorded it connecting to outside addresses at start-up and while the app was open. The tests recorded addresses and ports, not content or purpose. Quadrant does not control or inspect these connections. The Content Security Policy in `src-tauri/tauri.conf.json` only lets the page load the app's own files and call the Rust core.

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

- Large Files and Duplicates compare size, volume, file index, creation time and last write time against the scan (`FileIdentity` in `fsops.rs`). A file without a verifiable identity cannot be selected for removal.
- Duplicates checks the content digest of the selected file and a retained copy, holding the retained file open during removal (`verify_copy` in `duplicates.rs`). The review includes hidden selections and retained copies (`ui/js/removeflow.js`).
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

- Startup changes require a fresh match for the reviewed entry. Quadrant writes a `StartupApproved` record and refuses RunOnce items (`startup.rs`). See `changed_entry_needs_another_review`.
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
- The loopback client disables redirects and proxies. Only Junk Cleaner sends category names, sizes, counts and ratings. It excludes paths and identifying names. See `prompt_carries_categories_only`.
- Opening Settings reads local model status. The separate Junk Cleaner integration requires opt-in, a server check, model selection and a request for advice.
- Ask Quadrant accepts the user's question, previous topic and limited context, such as which areas need review and whether a performance check exists. Raw reports and process lists stay outside the model prompt. Anything the user types can be part of that local input.
- The download code in `local_ai/transfer.rs` accepts the fixed model specification and a file writer. It has no chat or scan input. Quadrant's own code has no telemetry or update check.

### T10. A model response leads to an unsafe change

Severity: high.

- `assistant.rs` accepts a fixed set of topic labels. Code supplies the actual measurements, explanations and review links. The model has no tool interface. A chat reply cannot authorise a change. The separate server's reply is rendered as text with `h()`.
- `assistant_ask` in `src-tauri/src/commands.rs` checks the evidence revision before returning an answer. Performance readings older than two minutes are omitted. A shared lock prevents the built-in model and the diagnostic check from running together.
- `diagnostics.rs` uses short, cancellable samples. Only matching processes present at both ends contribute to CPU rankings. File paths and command lines are not requested. Missing counters are unavailable. Physical disk totals cannot attribute traffic to a process.

### T11. A model download is redirected, replaced or loaded with elevated rights

Severity: high.

- `local_ai.rs` pins the Qwen2.5 Instruct repository, revision, filename, size and SHA-256. The web view supplies no download URL or destination. The downloader requires HTTPS, disables proxies and automatic redirects, and checks each destination against a short list before connecting.
- `local_ai/store.rs` uses the current user's local application data folder. It checks free space and creates a new partial file. The transfer checks length and digest before publication by handle. Inference verifies the model again. Linked folders, reparse points, multiple hard links and cloud placeholders are rejected.
- `local_ai::start` rejects elevated or uncertain privileges for setup, removal and inference. `fsops.rs` protects the model folder, including partial downloads, from ordinary clean-up and file removal.
- The download button is the consent step in the interface. A compromised web view could still invoke exposed commands directly. The destination, size, identity and privilege checks remain in Rust.

## Residual risks

- **Unsigned binary.** SmartScreen may warn. Published downloads should be checked against their SHA-256 and GitHub build attestation.
- **No automatic updates.** Users need to download a new version for fixes.
- **Language support.** Scheduled Tasks relies on English field names in Windows output.
- **Changed files.** A file identity check alone cannot prove that the bytes are unchanged. Duplicates also verifies content. Category cleaning lists eligible items again when it starts.
- **Local AI.** A valid model can misclassify a question. The native parser remains part of the trusted code. Validate model setup, cancellation, resource limits and offline answers in a separate disposable Windows guest.
- **Recycle Bin.** A shell callback is evidence of the reported operation. Check actual recovery, including disabled and undersized bins, using the [Sandbox kit](tools/sandbox/CHECKLIST.md). Missing confirmation is reported separately from success.
- **Environment variables.** Some protected roots and cleaning targets are derived from the process environment.
- **Web view.** Page scripts can call all exposed commands. The core checks ids and paths independently of the UI.
- **Elevation.** Administrator mode applies to the whole process. Full standard and elevated passes remain outstanding for this beta.
