# Quadrant 3 Windows beta evidence

Development checks for the first beta, based on commit `51439c4`. The starting build had a failing dependency audit, could send a high memory warning to Startup, and showed only the first eight selected paths. The previous dashboard previews and connected commands gave no proof of native changes on Windows.

These results describe the development branch. Keep the [release checklist](RELEASE.md) open until the approved build has its own evidence.

## Automated checks

Rust tests use fixtures, including scratch files and registry keys. The local runs passed 148 tests each with normal and short (8.3) temporary folder names. Each skipped 11 machine-dependent tests and left two Recycle Bin tests ignored. The Windows CI job also runs the machine-dependent reads on its disposable runner. Neither run verifies recycling in the Windows shell.

The first Windows runner run rejected seven file fixtures. A short temporary path and the full path returned by Windows referred to the same file. Reproducing those seven failures locally confirmed the mismatch. The fix expands short names while preserving the handle identity checks. The regression test also checks that a junction cannot substitute for the reviewed directory.

The browser scripts use Playwright and the Edge mock. They exercised 156 page layouts and eight assistant layouts, including both themes, the minimum window and larger text. The check for forced colours is separate. The following table records what was exercised in code or the mock, and what still needs a real Windows guest.

| Tool | Development checks passed | Windows evidence outstanding |
| --- | --- | --- |
| Health Check | Score breakdown, unknown protection, priority, memory and space routing, cancellation and invalidation | Reconcile all readings and destinations with the guest |
| Junk Cleaner | Age filter, category scope, locked files, cancellation and receipt | Reconcile seeded files, permissions and actual freed bytes |
| Privacy | Allowed categories, review and receipt | Clear only seeded traces and preserve source documents |
| Duplicates | Content comparison, 61 groups, retained copies, changed targets and partial failures | Restore from the bin and verify original contents |
| Large Files | Hidden selections, nine picks, paged review, replacement and stale scans | Disabled and undersized bins, locked files and recovery |
| Disk Map | Folder totals in fixtures, linked trees and navigation | Compare against the guest, including inaccessible folders |
| Startup | Ambiguous matches, stale identity, confirm, cancel and undo | Read back approved disposable entries under both tokens |
| Programs | Search, version display, cancellation, uninstaller parsing and identity | Launch only a harmless fixture and verify the exact target |
| Scheduled Tasks | English CSV, changed action, cancel, switch and restore | Test rights and real schedule on English Windows |
| Security | Known and missing values, named checks, review routes | Compare all eight checks and Windows settings destinations |
| Network | Row parsing, filters, refresh and named process review | Compare IPv4 and IPv6 listeners, ownership and closure with Windows |
| System | Five intervals, rare spike, sustained load, unavailable readings and cancellation | Run the [timed counter comparison](DIAGNOSTICS.md) |
| Settings | Appearance, cleaning preferences, notices, model controls and failed setup | Restart, elevation, persistence and clean machine model setup |
| Ask Quadrant | Guided review without changes, follow-ups, stale results and inert confirmation replies | Final WebView2, network isolation, interrupted downloads and resource pressure |

An additional local check rendered all 13 pages in WebView2 159.0.4402.78 at 940 × 600 and 1280 × 760 in both themes and three text sizes. It exercised Health Check, guidance to a startup entry, a performance check and a follow-up question. The hidden test host used the web interface with synthetic data and no desktop bridge. The packaged Tauri app still needs guest testing.

Three local read-only runs of the release-mode core used fresh [file fixtures](COMPARISONS.md). Each found 521 files totalling 314 MiB, the correct five folder totals, both files at or above 100 MiB and two duplicate sets containing 5 MiB in extra copies. The one-byte near-match stayed outside the duplicate sets. All 521 files matched their reference contents after each run. No competitor was involved.

Run `python tools/check-ui.py` and `python tools/check-assistant.py` from the repository root. The second command writes synthetic screenshots under `target`. For the local Rust subset use the following in an MSVC build environment.

```powershell
cargo test -p quadrant-core --release --locked -- --skip tests::real_ --skip unknown_id_is_not_found --skip unknown_task_is_not_found --skip live_sampler_is_sane --skip overview_reads_this_machine
```

## Local AI selection

The same 16 ordinary and eight difficult cases ran through the assistant with both CPU models. These are scripted checks with known readings. They test the combined model and rules. Some difficult cases deliberately bypass inference or simulate invalid output and unavailable memory. No text from a model can become a command. The app supplies the wording and validates tool destinations.

| Qwen2.5 Instruct Q4_K_M | Ordinary answers and routes | Model topic used | Difficult cases | Median ordinary time | Peak test process working set |
| --- | --- | --- | --- | --- | --- |
| 0.5B | 16/16 | 11/16 | 8/8 | 1.13 s | 486 MiB |
| 1.5B | 16/16 | 7/16 | 8/8 | 2.50 s | 1,637 MiB |

Choose 0.5B for the beta. It used less memory and answered faster on the development PC. The timings include verification, model load and inference in a release-mode Rust test. They do not measure a clean guest, WebView2 overhead or first-time human performance. The questions are a regression set used during development, so these figures cannot predict accuracy on unfamiliar questions.

Both versions also passed a separate transfer test against the pinned source using temporary directories. The selected download verified 491,400,032 bytes, loaded offline, answered a classification request and was removed. Allow an extra 64 MiB during setup. The real download test requires explicit consent and is excluded from ordinary builds and tests.

For a repeat run, place the verified [pinned model files](../../crates/core/src/local_ai.rs) under `target/local-ai` using the listed filenames. The conversation test itself stays offline. Run with standard rights.

```powershell
foreach ($size in "0.5B", "1.5B") {
  $env:QUADRANT_BENCH_MODEL = $size
  cargo test -p quadrant-core --release --locked --features local-ai-bench assistant::tests::local_model_conversations -- --nocapture --test-threads=1
  if ($LASTEXITCODE) { throw "Conversation checks failed for $size" }
}
```

## Outstanding evidence

No release credit for native guest tests, comparative performance or human usability yet. Use the [comparison protocol](COMPARISONS.md), [guest checklist](CHECKLIST.md) and three independent first-use sessions. Keep the raw logs and any identifying screenshots private. Record the approved source commit and verified executable hash alongside each pass.
