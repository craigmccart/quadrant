# Quadrant 3.0.0-beta.1 release checklist

Target Windows 11 x64 with WebView2. Windows 10 is unverified. Leave the beta unpublished while any required evidence is missing. Record the commit, build SHA-256, Windows build, date and result for each pass. Keep raw logs and identifying screenshots private.

See the [development checks and remaining Windows evidence](VERIFICATION.md) before starting a fresh candidate pass.

## Candidate

- [ ] Required GitHub checks pass on the candidate commit. Review the findings on the pull request and any outstanding repository alerts.
- [ ] Run the Release workflow manually on that commit, on master. Check the hash and verify the workflow attestation. Copy the verified candidate into the Sandbox kit's mapped build folder. Do not substitute an older local executable. This exact file is the one that will be released.
- [ ] GitHub keeps the candidate for 90 days. If testing will take longer, run the Release workflow again before then with the old run ID in `keep_run`. It checks the same file and keeps it for another 90 days.
- [ ] Run the [standard and elevated passes](CHECKLIST.md) in a fresh [Windows Sandbox](README.md). Confirm actual rights in the guest. Record unavailable checks without marking them as passes. Do not run the seed or collection scripts on the host.
- [ ] Confirm ordinary recycled files can be restored with the original content. On the disabled and undersized bin drives, the original must remain and no permanent deletion may occur. Confirm receipts distinguish moved, permanently deleted and skipped items.
- [ ] Check junk and privacy cleaning, protected locations, locked and changed files, cancellation, duplicates and startup toggles. Confirm that a change invalidates Health Check. Stop for any unexpected removal, misleading protection result or privilege failure.
- [ ] Compare [performance readings](DIAGNOSTICS.md) with Windows. Check cancellation, a short spike and sustained load. Record missing counters and any unavailable comparisons. Confirm that high memory opens System and low disk space opens Disk Map.
- [ ] Use a separate disposable Windows 11 guest for optional model setup, interruption, retry, restart, offline follow-ups and removal. Verify no download before consent and no external requests during inference. Check inference with networking on as well as off. Record WebView2 connections separately from those made by `Quadrant.exe`. Check guidance without the model and after a change invalidates previous results.

## Product comparisons

Before making a comparison, follow the [matched workloads and evidence sheet](COMPARISONS.md). Record three runs per comparable task and edition in separate disposable guests. Keep missing results explicit and claims out of the release notes until the evidence supports them.

## First-time users

Use three independent sessions with fresh profiles and disposable data. Do not coach, point out controls or demonstrate the app first. Ask each person to inspect the PC, explain what needs attention and review a proposed clean without deleting anything. Afterwards ask what would happen if they confirmed it.

| Session | Found the check | Explained findings | Reviewed without changes | Understood consequences |
| --- | --- | --- | --- | --- |
| A | Pending | Pending | Pending | Pending |
| B | Pending | Pending | Pending | Pending |
| C | Pending | Pending | Pending | Pending |

Resolve critical confusion and repeat affected tests on the revised candidate.

## Publication

- [ ] Review the supported platform, known gaps and changelog. Date the beta entry before tagging. Change documentation only. Any change to the app needs a new candidate and new checks.
- [ ] Record the approved build in `.github/approved-build.json`, using the run that currently holds the files. Then run `python tools/check-release.py`. It stops if the app has changed since that build.

  ```json
  {
    "version": "3.0.0-beta.1",
    "commit": "the full commit the build was made from",
    "run": "the run ID",
    "sha256": "the SHA-256 of Quadrant.exe"
  }
  ```

- [ ] Tag the master commit that holds that record as `v3.0.0-beta.1`. The tag builds nothing. Check that GitHub creates a draft pre-release with the approved EXE and its checksum and does not mark it latest.
- [ ] Verify the draft files against the [download instructions](../../README.md#download-and-check). Confirm the attested repository, workflow and commit. The attested commit is the one the candidate was built from, which can be earlier than the tag. The SHA-256 must match the tested candidate. If it differs, do not publish.
- [ ] Craig reviews the draft before publication. Confirm the public download and feedback links work. Track reports privately for safety issues and pause distribution if an unintended deletion is reported.
