# Contributing to Quadrant

Thanks for taking a look. Quadrant is a small Windows PC care app that deletes files and changes settings, so it is careful by design. Contributions are welcome, especially honest bug reports, interface fixes and new junk categories with tests.

## Before you start

- **Security issues do not go in the issue tracker as bug reports.** See [SECURITY.md](SECURITY.md) for how to report them.
- For anything larger than a bug fix, open an issue first so we can agree the shape before you write code.
- Read [AGENTS.md](AGENTS.md). It is short and lists the layout and the rules the code follows.

## Setup

The beta targets Windows 11 x64. Install WebView2, [Rust for MSVC](https://rustup.rs) and the [Microsoft C++ Build Tools](https://v2.tauri.app/start/prerequisites/) with Desktop development with C++ and a Windows SDK.

The native [llama.cpp build](https://github.com/ggml-org/llama.cpp/blob/master/docs/build.md) needs CMake and [LLVM with libclang](https://rust-lang.github.io/rust-bindgen/requirements.html). In the terminal running Cargo, ensure `cmake --version` works and `LIBCLANG_PATH` names the folder containing `libclang.dll`. A typical installation uses `C:\Program Files\LLVM\bin`. The engine builds without a model file.

```bat
git clone https://github.com/craigmccart/quadrant
cd quadrant
run.bat
```

`run.bat` builds and starts a debug copy. Allow extra time for the first C++ build. Run the app with standard rights.

To work on the interface without building the app, serve the `ui/` folder with any static server and open it in a browser. It runs on fake data from `ui/js/mock.js`.

## The gates

Run these checks in Command Prompt from the repository root before a pull request.

```bat
call tools\build-env.bat
cargo fmt --all --check
cargo clippy --workspace --all-targets --locked -- -D warnings
cargo test -p quadrant-core --locked
cargo deny --locked check
python tools/build-notices.py --check
build.bat
```

`build.bat` links Rust and llama.cpp with the static MSVC runtime and copies the result to `dist\Quadrant.exe`. CI uses the same release settings. To reproduce just the build in a fresh Command Prompt, run

```bat
call tools\build-env.bat
set "LLAMA_STATIC_CRT=1"
set "CMAKE_MSVC_RUNTIME_LIBRARY=MultiThreaded"
set "CARGO_TARGET_X86_64_PC_WINDOWS_MSVC_RUSTFLAGS=-Ctarget-feature=+crt-static"
cargo build --target x86_64-pc-windows-msvc --release -p quadrant --locked
```

Use temporary folders, scratch registry keys and synthetic readings for new tests. Keep real file removal, registry changes, process workloads and installer tests in disposable guests. The [performance fixture](tools/sandbox/DIAGNOSTICS.md) compares app readings with Windows inside the Sandbox.

Use Python 3.10 or newer for the maintenance scripts. After a dependency or asset change, run `python tools/build-notices.py` and review the generated changes. The generator reads the locked Windows graph and groups identical notices. Check new crates for separate third-party terms. Include the notices in the same pull request.

For interface changes, install Python Playwright in a virtual environment with `python -m pip install playwright`. With Microsoft Edge installed, run `python tools/check-ui.py`. It uses a disposable browser profile and the mock backend. Add `--screenshots` only to update both README images.

After changing `tools/check-release.py`, run `python tools/test_check_release.py`. It uses throwaway Git repositories.

GitHub also checks for secrets, scans Rust, JavaScript and workflows with CodeQL and reviews dependency changes. See the [beta release checklist](tools/sandbox/RELEASE.md) for isolated testing.

## Adding a junk or privacy category

1. **Add it to the allowlist** in `crates/core/src/cleanup.rs`. Categories are a fixed list on purpose; the interface can only ask for one by id.
2. **Add a test** in the same file showing it finds what it should and leaves the category's root folder in place.
3. **Write the description in plain words.** Say what will be removed and why it is safe. No scare wording.

## Design constraints

These come from the project's safety model and are not up for negotiation in a pull request:

- Destructive commands take ids, never paths. Ids are checked in the Rust core.
- Deleting never follows junctions or symlinks, never removes a category root, and skips locked files. Each rule has a test. Do not weaken one without changing its test on purpose and saying why.
- The web view gets no Tauri plugins. New capability means a new command in `src-tauri/src/commands.rs`.
- The interface builds every element with `h()` from `ui/js/dom.js`, never from HTML strings, because file and program names are untrusted. The Content Security Policy has no `unsafe-inline`.
- Ask Quadrant uses a fixed set of topics. Supply the answer, figures and review destination from app code. Treat model output and local names as untrusted. Keep inference offline and at standard rights. Test missing, changed and stale results, cancellation and fallback without a model.
- The sole external request from Quadrant's own code is the optional model download. Keep the source, revision, expected length and SHA-256 in Rust. Validate each HTTPS redirect in `crates/core/src/local_ai/transfer.rs`. Never accept a URL, path or model file from the web view. Keep scan and chat data out of the transfer. WebView2 can make its own connections, so do not claim that the whole app makes none.
- The optional Junk Cleaner server is separate. Preserve the loopback, proxy and redirect restrictions in `crates/core/src/ai.rs`. No telemetry, accounts or automatic updates.
- No npm and no bundler for the interface.

## Style

- Colours, sizes and radii come from `ui/css/tokens.css`. See [brand.md](brand.md).
- Interface text and docs: plain UK English, no em dashes, no exclamation marks.
- Commit messages in the imperative mood (`Skip empty categories`, not `Skipped`).
- If you change a type sent to the UI, update the interface and `ui/js/mock.js` with it. This includes assistant, model status and performance reports.

## Pull requests

Keep pull requests focused. Explain changes to deletion, elevation, the command list, model handling or network access and include the relevant tests. Leave model files, chat transcripts, identifying screenshots and guest logs out of the pull request.

By contributing you agree to follow the [Code of Conduct](CODE_OF_CONDUCT.md).
