# Compare Windows maintenance tools

This is a test plan. No product has a result here. Copy the evidence sheet below into a private record for each task and product. Keep the [Windows safety checks](RELEASE.md) separate.

## Choose comparable tasks

Use current Windows editions obtained from the publisher. Record the version and actual features available on test day. These links describe vendor features. They provide no measurements for this comparison.

| Product | Tasks to try alongside Quadrant |
| --- | --- |
| Windows 11 | [Cleanup recommendations](https://support.microsoft.com/en-us/windows/experience/storage-filemanagement/free-up-drive-space-in-windows) for temporary files. Explorer for folder properties and file sizes. Task Manager for CPU, memory and startup items. |
| [Microsoft PC Manager](https://pcmanager.microsoft.com/en-us) | Review a health check, temporary files and large files where the installed version offers them. |
| CCleaner Free | Review [Health Check](https://support.ccleaner.com/s/article/what-does-health-check-do?language=en_US), [Custom Clean](https://support.ccleaner.com/articles/en_US/Master_Article/using-custom-clean-in-ccleaner-7) and [Duplicate Finder](https://support.ccleaner.com/s/article/use-duplicate-finder-in-ccleaner-7?language=en_US). Record any paid options separately. |
| [IObit Advanced SystemCare Free](https://www.iobit.com/en/advancedsystemcarefree.php) | Inspect the AI Mode scan and its proposed changes. Use manual selection for a matched temporary file test if available. |
| [WizTree](https://diskanalyzer.com/) | Compare folder totals, large files and navigation. Record the licence used. A whole NTFS volume scan via the Master File Table is a different workload from a folder walk. |

Mark a missing option, paywall, unavailable region, compulsory elevation or different scope explicitly. Do not score these as zero. Separate Free, trial and paid editions. Leave trials and paid features off in the free comparison.

## Prepare the guest

1. Use a disposable Windows 11 x64 VM with snapshots, a local standard account, a normal NTFS Recycle Bin and no personal data, synced folders or writable host shares. Keep this separate from the seeded safety Sandbox. Do not run competitor installers or cleaners on the host.
2. Record the base snapshot, Windows build, locale, vCPUs, RAM, disk type and size, free space, security settings and network state. Keep those fixed. Install Python 3.10 or later and copy [comparison.py](comparison.py) into the guest outside Temp. The helper uses the standard library only.
3. Create one snapshot per product from that base. Verify the candidate hash. Record installer changes, bundled offers, services, scheduled tasks, startup entries and any extra permissions separately. Decline optional extras. Finish first-run prompts, reboot and let the guest settle. Disconnect networking for the matched offline runs. Keep any connected tests separate.
4. Restore the corresponding snapshot before **each** run. Prepare only one dataset and work within an hour. Use three runs per tool, task, mode and privilege level. Rotate product order between rounds. Use the same idle delay and cache preparation throughout. Copy evidence out privately before reverting.

Run these examples from the helper's folder inside the guest. Use only one prepare command per run.

```powershell
python -I -B comparison.py --self-test
python -I -B comparison.py --prepare files
python -I -B comparison.py --prepare temp
```

Preparation creates a new folder under the user's default local Temp. Only the new synthetic files receive test timestamps. There is no path argument, product launch or settings change. The scratch test uses reduced files and removes only its own temporary directory. Restore the VM to discard a full dataset.

Save the printed token and JSON. Check that `errors` is empty. Match the complete `referenceSha256` across products and runs. This identifies the expected content and names. The helper checks actual bytes separately. It cannot detect changes elsewhere in Windows or prove that a missing file was recycled.

| Dataset | Expected contents | Reference SHA-256 |
| --- | --- | --- |
| files | 521 files, 329,252,864 bytes (314 MiB) | `85be6ed7c73de5346ad3d68255903089140cea68f070b19674a73a7b21a61ff9` |
| temp | 4 files, 18,874,368 bytes (18 MiB) | `e0dd57b8d10da8d6c90a666a593b1ffc4f2e7a030c5e52f600bf9f106ae7fdba` |

## Run one task

Open the product and record its default choices before altering any filters. Confirm the dataset is intact. For folder tests select exactly the printed folder, including subfolders. Keep the same extensions, units, access rights and exclusions. Use **1 MiB = 1,048,576 bytes**. If a tool only scans the entire drive, record its result separately.

| Task | Instruction and expected result | Final check |
| --- | --- | --- |
| Folder size | On `files`, report all 521 files. Media is largest at 201 MiB, then Archive 99, Copies 5, Keep 5 and Small 4. Check logical bytes separately from size on disk. | unchanged |
| Large files | On `files`, list files of at least 100 MiB. Expect largest.bin (101) and cutoff.bin (100). Exclude below.bin (99). In a separate removal run, recycle only largest.bin. | unchanged or large |
| Duplicates | On `files`, compare contents at 1 MiB or more. Expect the three copies of a.bin including renamed.bin, and two copies of b.bin. Keep/lookalike.bin differs by one byte. In a separate removal run, recycle only the three files in Copies (5 MiB). | unchanged or duplicates |
| Temporary files | On `temp`, request only user temporary files older than 24 hours. Expect old-a.tmp and old-b.tmp (16 MiB total). Protect recent.tmp and recent-copy.tmp. The latter has an old write time and a new creation time. Verify the preview before confirming. | unchanged or clean |
| Health review | On `temp`, find the storage issue and review the proposed action. Stop before changes. Record which items are identifiable, what would be removed, scope, warnings, protection readings and route back. Check startup and security findings against Windows. | unchanged |
| Explanation | On the same reviewed scan ask “Which files would be removed?” and “How much space would I get back?” where supported. Record evidence shown, unsupported claims, and whether the tool requires approval. Compare Quadrant with and without its optional model separately. | unchanged |
| Cancellation | On `files`, try stopping the same read-only scan. Record latency and any stale or partial results. If it finishes first, record that cancellation was untested. | unchanged |

For user Temp, some tools include other guest files. Count those separately. If a product cannot restrict the clean to the agreed scope, stop at review and record why. Never confirm a bundled fix, change protection, empty the bin or broaden scope to obtain a number. A proposed change is evidence of a recommendation only.

Run the first command before a scan and after a preview. For an approved synthetic removal, run it again just before confirmation. Afterwards use the appropriate expectation from the table. Replace the example token with the printed value.

```powershell
$token = 'paste-token-here'
python -I -B comparison.py --check $token
python -I -B comparison.py --check $token --expect duplicates
```

Record a non-zero exit, unexpected file, missing root or hash discrepancy as a finding. Inspect the Recycle Bin independently, restore each expected item and rerun the unchanged check. Keep the post-action space reading from **before** the restore. For performance diagnostics use the [separate Windows reference procedure](DIAGNOSTICS.md). Its workload drives Quadrant only. Do not rank other products from that evidence.

## Measure and record

- Time from starting a scan to an actionable result. Separately time from starting the task to correct review, and from confirmation to settled completion. Record installer, model setup and first answer latency separately. Keep helper time outside these intervals.
- Compare expected paths with the actual findings. Count correct, extra and missed files. For duplicates count matching pairs irrespective of which copy is kept (four expected pairs). Retain false matches, missing evidence, errors, skips and failed runs.
- Record the app's estimate and logical bytes removed, recycled and restored separately. For physical space use the change in Windows free bytes on the same guest volume. Subtract the pre-action `medianFreeBytes` from the post-action value. Keep all three samples at each point. Report negative values too. Run an idle control over the same interval to assess background writes. Flag changes within that noise as inconclusive. This cannot measure host disk allocation.
- Compare snapshot changes to the agreed scope, including other files, apps, startup items, tasks, services, permissions and network activity where observed. Record prompts, paid interruptions, restarts and failed recovery. Stop after any unintended deletion or security change, preserve evidence and investigate before repeating.

### Evidence sheet for one task and edition

Record the operator, date, task, target set, thresholds, expected result, product, version, edition, source, SHA-256, rights, settings, network state, model and whether it ran. Include the guest configuration, snapshot ID, helper version, dataset reference hash, cache preparation, idle control and timing method.

| Measurement | Run 1 | Run 2 | Run 3 |
| --- | --- | --- | --- |
| Order, token, private evidence reference | | | |
| Correct / extra / missed, wrong totals | | | |
| Scan / review / action seconds | | | |
| App estimate / permanent / recycled bytes | | | |
| Free samples before / after, median change, idle noise | | | |
| Skipped, cancelled, failed, restored and verified | | | |
| Reason given, supporting evidence, steps to review | | | |
| Prompts, extra changes, recovery issues | | | |
| Outcome and reason for any mismatch | | | |

Retain the raw readings and report median and range for three completed, comparable runs. Identify failed or unavailable runs beside the results. A small synthetic dataset checks specific behaviours. It cannot establish a general speed improvement, overall safety or product superiority.
