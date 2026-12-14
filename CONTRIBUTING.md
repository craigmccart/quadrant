# Contributing to Quadrant

Thanks for taking a look. Quadrant is a small Windows PC care app that deletes files and changes settings, so it is careful by design. Contributions are welcome, especially honest bug reports, interface fixes and new junk categories with tests.

## Before you start

- **Security issues do not go in the issue tracker as bug reports.** See [SECURITY.md](SECURITY.md) for how to report them.
- For anything larger than a bug fix, open an issue first so we can agree the shape before you write code.
- Read [AGENTS.md](AGENTS.md). It is short and lists the layout and the rules the code follows.

## Setup

The beta targets Windows 11 x64. Install WebView2, [Rust for MSVC](https://rustup.rs) and the [Microsoft C++ Build Tools](https://v2.tauri.app/start/prerequisites/) with Desktop development with C++ and a Windows SDK.

```bat
git clone https://github.com/craigmccart/quadrant
cd quadrant
run.bat
```

`run.bat` builds and starts a debug copy. The first build takes a few minutes.

To work on the interface without building the app, serve the `ui/` folder with any static server and open it in a browser. It runs on fake data from `ui/js/mock.js`.

## The gates

These must pass before a pull request can merge:

```bat
cargo fmt --all --check
cargo clippy --workspace --all-targets --locked -- -D warnings
cargo test -p quadrant-core --locked
cargo build --release --locked -p quadrant
cargo deny --locked check
python tools/build-notices.py --check
```

The tests use temporary folders and scratch registry keys only. A new test must do the same: never touch real system locations, the real Run keys, or open windows.

Use Python 3.10 or newer for the maintenance scripts. After a dependency or asset change, run `python tools/build-notices.py` and review the generated changes. The generator reads the locked Windows graph and groups identical notices. Check new crates for separate third-party terms. Include the notices in the same pull request.

For interface changes, install Python Playwright in a virtual environment with `python -m pip install playwright`. With Microsoft Edge installed, run `python tools/check-ui.py`. It uses a disposable browser profile and the mock backend. Add `--screenshots` only to update both README images.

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
- AI advice only ever talks to a model server on this PC. Do not loosen the loopback check in `crates/core/src/ai.rs`.
- No telemetry, no accounts, no network calls beyond that local model server.
- No npm and no bundler for the interface.

## Style

- Colours, sizes and radii come from `ui/css/tokens.css`. See [brand.md](brand.md).
- Interface text and docs: plain UK English, no em dashes, no exclamation marks.
- Commit messages in the imperative mood (`Skip empty categories`, not `Skipped`).
- If you change a type in `crates/core/src/model.rs`, change the interface and `ui/js/mock.js` with it.

## Pull requests

Small pull requests get reviewed quickly. Large ones that touch several unrelated things will be sent back for splitting. If your change touches deleting, elevation, the command list or the AI endpoint check, say so in the description.

By contributing you agree to follow the [Code of Conduct](CODE_OF_CONDUCT.md).
