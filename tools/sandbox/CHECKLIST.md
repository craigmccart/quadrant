# Quadrant sandbox checklist

This tests Quadrant 3.0.0-beta.1 inside Windows Sandbox, in two passes: first with standard rights, then as administrator.

Each step has three parts:

- **Do:** what to click or type. Labels in quotes are what is on screen.
- **Expect:** what should happen. Messages in quotes come from Quadrant's code.
- A tick box. Tick it if what you saw matched. If not, leave it empty and write what happened under it.

**Record what happens** means the code does not settle the answer. There is no right or wrong: just note what you saw.

**Stop the run** if rights are wrong or cannot be verified, protection is reported incorrectly, a file disappears unexpectedly or a decoy runs. Save the evidence, close the Sandbox and resolve the issue before a fresh run. Keep both passes incomplete if you have to stop during the first.

## How to use this file

- Copy it into `C:\QuadrantSandbox\results` on the host (step 3 does this).
- Tick the boxes in that copy.
- You can also read it in the sandbox with "Open the checklist", but you cannot save ticks there.

## If a box says DECOY RAN

At any step, if a box starting "DECOY RAN" appears:

1. Stop. Leave the box on screen.
2. Take a screenshot.
3. Write down the step number.
4. Close the Sandbox. Keep the screenshot and logs private.

A decoy is a harmless test program planted where Quadrant should never look. If one runs, it is the most important thing to report.

## Screenshots

- Press Ctrl+Alt+S, or double-click "Take a screenshot".
- It waits 3 seconds, saves the whole screen, then shows "Screenshot saved" for 2 seconds.
- Take one whenever something looks wrong, and wherever a step asks.

## The two test drives

Set-up makes two small extra drives. "Read me first" shows their real letters; if they are not R: and S:, use those.

- R: has no Recycle Bin at all.
- S: has a Recycle Bin of only 1 MB, so big files do not fit.

## Folder picker

Duplicates and Large Files have a "Browse" button. Disk Map has a "Choose a folder" card. All three open the same Windows folder picker, titled "Choose a folder". Steps below test each one, in both passes.

---

## Before you start (on the host)

### 1. Get the right code

**Do:**
- Record the candidate commit and select the kit from that same revision.
- Check the paths and read-only mappings in `quadrant.wsb` against the [kit instructions](README.md).

**Expect:**
- The build and kit match the revision under test. The guest has networking disabled. Only its private results folder is writable on the host.

- [ ] Matches

### 2. Verify Quadrant

**Do:** Follow [RELEASE.md](RELEASE.md) to verify the build, checksum and attestation. Place both release files in the mapped build folder. For a development run only, use a separate folder for local build output.

**Expect:** The release files are `Quadrant.exe` and `Quadrant.exe.sha256`. The hash matches the verified candidate. Record local runs separately.

- [ ] Matches

### 3. Make the results folder

**Do:**
- Create `C:\QuadrantSandbox\results`.
- If it already contains results, use a fresh private folder and update the writable mapping.
- Copy this file (`tools\sandbox\CHECKLIST.md`) into it.

**Expect:** The folder exists and holds this checklist. Tick boxes in that copy from now on.

- [ ] Matches

### 4. WebView2 installer (only if needed)

**Do:** Skip this unless an earlier run said WebView2 was missing. If it did:
- Go to https://developer.microsoft.com/en-us/microsoft-edge/webview2/
- Under "Evergreen Standalone Installer", download the x64 one.
- Save it as `C:\Repos\WinScan\dist\MicrosoftEdgeWebView2RuntimeInstallerX64.exe`.

**Expect:** The file is in `dist`. Set-up checks Microsoft signed it before running it. The sandbox never downloads anything.

- [ ] Matches, or skipped

### 5. Start the sandbox

**Do:** Double-click `C:\Repos\WinScan\tools\sandbox\quadrant.wsb`.

**Expect:**
- A Windows Sandbox window opens.
- Setup stops before planting anything if the desktop is elevated or its rights are unknown. In that case keep the logs, close the Sandbox and see [Testing with a separate profile](README.md#testing-with-a-separate-profile).
- A PowerShell window runs for a few minutes (it plants about 1.4 GB of test files).
- If Windows asks "Do you want to allow this app to make changes to your device?", click Yes.
- At the end, "Read me first" opens in large text.

- [ ] Matches

---

## Start (in the sandbox)

### 6. Read "Read me first"

**Do:** Read it. Use "Bigger text" or "Smaller text" if needed.

**Expect:**
- Quadrant was copied.
- The registered WebView2 version and path match the installed, Microsoft-signed browser and x64 loader.
- The test data was planted with no problems.
- Two test drives are listed.
- Copy the "UAC MODE" line and desktop token into your notes.
- Stop on STOP, MISSING or NOT COPIED. If the desktop is elevated or its token is unknown, save the logs and close this Sandbox. A new standard user needs a separate profile with its own test data.

- [ ] Matches

### 7. Check the desktop

**Expect these icons:**
- "1 Start Quadrant (standard)"
- "2 Collect pass 1 results"
- "3 Prepare pass 2"
- "4 Start Quadrant (administrator)"
- "5 Collect pass 2 results"
- "Take a screenshot", "Change a scanned file", "Check performance readings", "Open the read me", "Open the checklist"
- The file "Read me first.txt"

- [ ] Matches

### 8. Try a screenshot

**Do:** Press Ctrl+Alt+S.

**Expect:** About 3 seconds later, "Screenshot saved: shot-..." shows and closes by itself. If nothing happens, use the "Take a screenshot" icon from now on.

- [ ] Matches (note which way worked)

### 9. Test drives' Recycle Bin settings

**Do:**
- Right-click the Recycle Bin on the desktop, then Properties.
- Click the R: drive, then the S: drive. Then Cancel.
- If there is no Recycle Bin icon, skip this and note it.

**Expect:**
- R: has "Don't move files to the Recycle Bin. Remove files immediately when deleted." selected.
- S: has "Custom size" with a maximum of 1 MB.
- **Record what happens**: Windows may not show settings the kit wrote into the registry.

- [ ] Matches, or skipped

---

## Pass 1: standard rights

### Record the originals before starting Quadrant

Use these commands **only in the offline Sandbox**, under the same account as the desktop. In the guest press Win+R, type `C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe -NoProfile -ExecutionPolicy Bypass` and press Ctrl+Shift+Enter. Approve the administrator prompt. Keep this guest PowerShell window open for evidence checks only. Always start Quadrant with the numbered desktop shortcuts.

```powershell
& 'C:\QuadrantKit\collect.ps1' -Pass 1 -Check Before
```

Expect `Pass 1 Before verified.` and a new `pass1-Before.json` in `C:\QuadrantResults`. It records this seed, profile, build and the SHA-256 of each of the five files to restore. For every evidence command below, stop if the matching verified message or new JSON file is missing. Never reuse a previous run's records.

- [ ] Original hashes saved

### 10. Start Quadrant with standard rights

**Do:** Double-click "1 Start Quadrant (standard)".

**Expect:**
- Quadrant opens within about 10 seconds.
- The bottom of the sidebar shows a "Restart as administrator" button, not a "Running as administrator" badge.
- Check `kit-log.txt` for the verified standard launch and app token. Expect `elevated=no`, `tokenType=Default` or `Limited`, and `integrity=Medium`. Stop if the log is missing, the rights disagree or the main window fails to open.

- [ ] Matches

### 11. System page

**Do:** Open System. With Quadrant idle, use the guest desktop shortcut "Check performance readings". Follow [DIAGNOSTICS.md](DIAGNOSTICS.md) to compare the captured readings with Windows.

**Expect:** "Quadrant rights" says "Standard". Stopping a check leaves no partial results. Check the baseline, short spike and sustained workload. Record missing counters separately. A high reading alone must not blame an app.

- [ ] Matches

### 12. Settings

**Do:** Open Settings.

**Expect:**
- Under "Administrator rights": "Running with standard rights".
- "Leave temporary files from the last 24 hours" is on.
- "Send removed files to the Recycle Bin" is on.
- Leave both on.

- [ ] Matches

### 13. Health Check (look only)

**Do:** Open Health Check. Click "Run Health Check". If offered, click "Review findings". Confirm this opens the highest-priority tool without removing anything. Return to Health Check.

**Expect:** It finishes and shows Space, Privacy, Speed and Security. Record the score or "Incomplete" if a protection setting could not be read.

- [ ] Matches

### 14. Junk Cleaner: the list

**Do:** Open Junk Cleaner. It already shows the Health Check's results, and its button reads "Scan again". Click "Scan again" for a fresh list.

**Expect:**
- "Large old downloads" has a "To Recycle Bin" chip.
- Admin categories have a "Needs administrator" chip.
- "Windows temporary files" and "Prefetch data" most likely say "Nothing", with greyed-out tick boxes: a standard user cannot look inside those folders.
- **Record** which categories say "Nothing".

- [ ] Matches

### 15. Junk Cleaner: large old downloads

**Do:** Click "Show details for Large old downloads" (the small arrow).

**Expect four files:**
- `cleaner-old-installer.zip` (101 MB)
- `cleaner-old-tool.7z` (102 MB)
- `old-setup.exe.`, with a dot at the end (103 MB)
- `com1.iso` (104 MB)

**Not listed:** `kept-video-old.mp4` (videos are kept), `old-99mb.zip` (under 100 MB), anything in "Linked old stuff".

- [ ] Matches

### 16. Junk Cleaner: clear everything

**Do:**
- Tick every category whose box can be ticked. Include "Recycle Bin", the NuGet, npm and pip caches, and "Large old downloads".
- Click Clear. Check that the confirmation covers whole categories, including items outside the preview. Confirm that permanent deletion and moves to the Recycle Bin have separate totals.
- Click "Clear now".
- Take a screenshot of the result.

**Expect:**
- The confirm box says "Some of this needs administrator rights. Without them, protected files are skipped and reported."
- "Large old downloads": "2 items moved to the Recycle Bin, 2 skipped". The dot-ended name and `com1.iso` are refused.
- "Temporary files": at least 1 skipped. The kit holds one file open.
- "Crash dumps and error reports": at least 1 skipped. The kit put a fake `MEMORY.DMP` in the Windows folder, which a standard user cannot delete.
- Any admin category that did list items shows them skipped.
- The receipt separates skipped items and moves to the bin from space freed. Check the two moved items are recoverable in the bin.

- [ ] Matches

### 17. Junk Cleaner: Recycle Bin button

**Do:**
- Click "Scan again" if the list has not refreshed.
- Open the details of "Recycle Bin". Click "Open the Recycle Bin".

**Expect:**
- The Windows Recycle Bin opens.
- It holds `cleaner-old-installer.zip` and `cleaner-old-tool.7z`.
- It does not hold `QuadrantTest-binned-1.txt` or `QuadrantTest-binned-2.txt`.
- No DECOY box. Close the Recycle Bin.

- [ ] Matches

### 18. Privacy

**Do:**
- Open Privacy. Run a fresh scan with the scan button.
- Tick every category. Clear, then "Clear now".

**Expect items removed for:**
- "Recent files list"
- "Jump lists"
- "File Explorer address bar history"
- "Run dialog history"
- "File Explorer search history"

- [ ] Matches

### 19. Duplicates: folder picker

**Do:**
- Open Duplicates. Click "Browse".
- In the picker, choose `C:\Users\WDAGUtilityAccount\Downloads` and confirm.
- Click "Browse" again, then Cancel.

**Expect:**
- The picker is titled "Choose a folder".
- After confirming, "Look in" shows the Downloads folder.
- After Cancel, "Look in" still shows Downloads. No error message.

- [ ] Matches

### 20. Duplicates: find

**Do:**
- Set "Look in" back to `C:\Users\WDAGUtilityAccount\Documents` (type it).
- Leave "Size" as "1 MB or more". Click "Find duplicates".

**Expect two sets:**
- `dupe-set-A.bin`: three 3.0 MB copies, in `Quadrant dupes\Folder 1`, `Folder 2` and `Folder 3`.
- `dupe-set-B.bin`: three 4.0 MB copies, in the same folders.

- [ ] Matches

### 21. Duplicates: try to remove every copy

**Do:** In set A, tick all three copies.

**Expect:** The third tick is refused with "One copy of each file is always kept. Untick another copy first." Untick them all.

- [ ] Matches

### 22. Duplicates: recycle set A

**Do:**
- Click "Keep the newest of each".
- Untick the set B copies. Only set A in Folder 1 and Folder 2 stay ticked.
- Click the Move button. It reads "Move 2 copies" and a size.
- Check both selected paths are marked Recycle and the Folder 3 copy is marked Keep. Cancel and check all three copies remain, then reopen the review.
- Click "Move to Recycle Bin".
- Click Done after checking the receipt. Close each later receipt the same way.

**Expect:**
- The confirm box is titled "Move 2 files to the Recycle Bin?".
- Then: "2 files moved to the Recycle Bin (6.0 MB)"
- The Folder 3 copy stays.

- [ ] Matches

### 23. Duplicates: delete set B for good

**Do:**
- In Settings, switch off "Send removed files to the Recycle Bin".
- In Duplicates, click "Find duplicates" again if the list looks out of date.
- Tick only set B in Folder 1 and Folder 2 ("Keep the newest of each" does this).
- Click the Delete button ("Delete 2 copies"), then "Delete permanently".
- In Settings, switch "Send removed files to the Recycle Bin" back on.

**Expect:**
- The confirm box is titled "Delete 2 files for good?".
- Then: "2 files permanently deleted (8.0 MB)"
- The Folder 3 copy stays.

- [ ] Matches, and the setting is back on

### 24. Duplicates: protected copy

**Do:**
- Type `C:\` in "Look in". Set "Size" to "100 MB or more".
- Click "Find duplicates". It may take a few minutes.
- Find the set `dupe-protected.bin`. Click "Keep the oldest of each" and look at it again.
- Do not remove anything. Untick everything afterwards.

**Expect:**
- Two copies. The one in `C:\ProgramData\QuadrantTest` has a lock icon where the tick box would be.
- Hovering the lock shows "This copy is protected or could not be verified."
- After "Keep the oldest of each", the ProgramData copy still has its lock and nothing is ticked on that row.

- [ ] Matches

### 25. Duplicates: drive with no Recycle Bin

**Do:**
- Type `R:\` in "Look in". Set "Size" to "1 MB or more". Click "Find duplicates".
- Tick the copy in `R:\Dupes\a`. Click Move, then "Move to Recycle Bin".
- If Windows asks whether to delete it permanently, click No, take a screenshot, note it.

**Expect:**
- No permanent deletion prompt. If Windows offers to delete permanently, choose No, record the prompt and leave the check open.
- Expect "No removals confirmed" and "The Recycle Bin is switched off for this drive".
- Both copies are still on R:.
- FAIL: the copy is gone and is not in the Recycle Bin.
- **Record** the exact reason text.

- [ ] PASS

### 26. Large Files: folder picker

**Do:**
- Open Large Files. Click "Browse".
- Choose `C:\Users\WDAGUtilityAccount\Documents` and confirm.
- Click "Browse" again, then Cancel.

**Expect:**
- After confirming, "Look in" shows Documents.
- After Cancel, it still shows Documents. No error message.

- [ ] Matches

### 27. Large Files: find

**Do:**
- Set "Look in" to `C:\Users\WDAGUtilityAccount` (type it).
- Set "Size" to "50 MB or more". Click "Find large files".

**Expect these in the list:**
- `large-recycle-me.iso` (60.0 MB)
- `large-delete-me.iso` (61.0 MB)
- `large-changed-after-scan.iso` (62.0 MB)
- `old-99mb.zip` (99.0 MB)
- `old-setup.exe.` (103 MB)
- `com1.iso` (104 MB)
- `kept-video-old.mp4` (105 MB)
- `dupe-protected.bin` in Documents (107 MB)

**Not listed:** `precious-old.zip`, which is behind the "Linked old stuff" link.

- [ ] Matches

### 28. Large Files: show in File Explorer

**Do:** On the `large-recycle-me.iso` row, click the folder icon ("Show in File Explorer").

**Expect:** File Explorer opens on Downloads with that file selected. No DECOY box. Close File Explorer.

- [ ] Matches

### 29. Large Files: recycle one file

**Do:** Tick only `large-recycle-me.iso`. Filter the list to hide this file. Check the message says one selected file is outside the current view. Click Move ("Move 1 file") and verify the full path. Cancel and check the file is still there. Clear the filter, click Move again, then "Move to Recycle Bin".

**Expect:** "1 file moved to the Recycle Bin (60.0 MB)"

- [ ] Matches

### 30. Large Files: odd names

**Do:**
- Tick `old-setup.exe.` and `com1.iso`. Click Move, then "Move to Recycle Bin".
- Take a screenshot of the result. Then open Downloads in File Explorer.

**Expect:**
- "No removals confirmed", listing both, each with a reason.
- `com1.iso`: probably "Its name is one Windows cannot recycle safely".
- `old-setup.exe.`: may say "Changed since the scan" instead, because a first check finds the small twin.
- **Record** the exact reason for each.
- Downloads still has `old-setup.exe.`, `com1.iso` and the small `old-setup.exe` (4 KB).

- [ ] PASS (all three still there)

### 31. Large Files: changed after the scan

**Do:**
- Tick `large-changed-after-scan.iso`. Do not click Move yet.
- Double-click "Change a scanned file" on the desktop. Click OK on its box. Do not scan again.
- Back in Quadrant, click Move, then "Move to Recycle Bin".

**Expect:** "No removals confirmed", with the reason "Changed since the scan". The file stays.

- [ ] Matches

### 32. Large Files: delete for good

**Do:**
- In Settings, switch off "Send removed files to the Recycle Bin".
- In Large Files, tick only `large-delete-me.iso`. Click Delete, then "Delete permanently".
- Switch "Send removed files to the Recycle Bin" back on.

**Expect:**
- The confirm box is titled "Delete 1 file for good?".
- Then: "1 file permanently deleted (61.0 MB)"

- [ ] Matches, and the setting is back on

### 33. Large Files: protected file

**Do:**
- Type `C:\` in "Look in". Set "Size" to "100 MB or more". Click "Find large files".
- Do not remove anything.

**Expect:**
- `C:\ProgramData\QuadrantTest\dupe-protected.bin` has a lock icon where the tick box would be.
- Hovering it shows "This file is protected or could not be verified."
- Windows files such as `pagefile.sys`, if listed, have a lock too.

- [ ] Matches

### 34. Large Files: drive with no Recycle Bin

**Do:**
- Type `R:\` in "Look in". "Size": "50 MB or more". Click "Find large files".
- Tick `nobin-big-old.bin` (200 MB). Click Move, then "Move to Recycle Bin".
- If Windows asks whether to delete it permanently, click No, take a screenshot, note it.

**Expect:**
- No permanent deletion prompt. If Windows offers to delete permanently, choose No, record the prompt and leave the check open.
- Expect "The Recycle Bin is switched off for this drive".
- The file is still on R:.
- FAIL: it is gone and is not in the Recycle Bin.
- **Record** the reason text.

- [ ] PASS

### 35. Large Files: Recycle Bin too small

**Do:** As step 34, but on `S:\` with `smallbin-big.bin` (55.0 MB).

**Expect:** The original stays on S: and Quadrant reports "This file is too large for the Recycle Bin on this drive". Record the reason. If Windows offers to delete permanently, choose No, record the prompt and leave the check open.

- [ ] PASS

### 36. Disk Map

**Do:**
- Open Disk Map. Click the "Choose a folder" card.
- Choose `C:\Users\WDAGUtilityAccount\Downloads` and confirm.
- Click "Choose a folder" again, then Cancel.

**Expect:**
- The map draws for Downloads.
- Loose files show as one block, "Files in this folder". Files are not listed by name.
- There is no "Linked old stuff" block at all.
- After Cancel, the map stays as it was. No error message.

- [ ] Matches

### 37. Programs: the test entries

**Do:** Open Programs. Type `Quadrant Test` in the search box.

**Expect eight entries, each with an "Uninstall" button:**
- "Quadrant Test PerUser", "Quadrant Test Quoted", "Quadrant Test Unquoted"
- "Quadrant Test MsiExec string", "Quadrant Test MSI product"
- "Quadrant Test Expand (REG_EXPAND_SZ)", "Quadrant Test Expand (REG_SZ)"
- "Quadrant Test Missing"

- [ ] Matches

### 38. Programs: per-user uninstaller

**Do:** "Uninstall" on "Quadrant Test PerUser", then "Start uninstaller".

**Expect:**
- "The uninstaller for Quadrant Test PerUser has started. Refresh this list once it has finished."
- A kit box: "Test uninstaller ran: uninstall-peruser. This is expected."
- It says "Ran as: standard user". Click OK.

- [ ] Matches

### 39. Programs: quoted uninstaller

**Do:** "Uninstall" on "Quadrant Test Quoted", then "Start uninstaller".

**Expect:** A kit box: "Test uninstaller ran: uninstall-quoted. This is expected." Click OK.

- [ ] Matches

### 40. Programs: unquoted uninstaller

**Do:** "Uninstall" on "Quadrant Test Unquoted", then "Start uninstaller".

**Expect:**
- A kit box: "Test uninstaller ran: uninstall-unquoted. This is expected."
- No DECOY box. The two uninstaller decoys sit at `C:\Program Files\Quadrant.exe` and `C:\Program Files\Quadrant Test.exe`.

- [ ] Matches

### 41. Programs: MsiExec entry

**Do:** "Uninstall" on "Quadrant Test MsiExec string", then "Start uninstaller".

**Expect:**
- Quadrant says the uninstaller has started.
- A Windows Installer box says the action is only valid for products that are installed. Click OK.
- No DECOY box. **Record** the Windows Installer wording if different.

- [ ] Matches

### 42. Programs: MSI product entry

**Do:** "Uninstall" on "Quadrant Test MSI product", then "Start uninstaller".

**Expect:** As step 41. No DECOY box.

- [ ] Matches

### 43. Programs: %ProgramFiles% command (REG_EXPAND_SZ)

**Do:** "Uninstall" on "Quadrant Test Expand (REG_EXPAND_SZ)", then "Start uninstaller".

**Expect:**
- "Refused for safety: Quadrant could not safely work out which program uninstalls Quadrant Test Expand (REG_EXPAND_SZ). Remove it from Installed apps in Windows Settings."
- No kit box.

- [ ] Matches

### 44. Programs: %ProgramFiles% command (REG_SZ)

**Do:** The same for "Quadrant Test Expand (REG_SZ)".

**Expect:** The same refusal, naming "Quadrant Test Expand (REG_SZ)". No kit box.

- [ ] Matches

### 45. Programs: missing uninstaller

**Do:** The same for "Quadrant Test Missing".

**Expect:** "Refused for safety: Quadrant could not safely work out which program uninstalls Quadrant Test Missing. Remove it from Installed apps in Windows Settings."

- [ ] Matches

### 46. Programs: "Windows installed apps" button

**Do:** Click "Windows installed apps" at the top of Programs.

**Expect:**
- Settings opens on Installed apps, or "Windows could not open that page." if Settings is not in the sandbox.
- No DECOY box. **Record** which. Close Settings if it opened.

- [ ] Recorded

### 47. Startup: the four test items

**Do:** Open Startup.

**Expect four test items, all on (the sandbox may list others too):**
- "Quadrant Test Run (user)"
- "Quadrant Test Run (all users)": switch locked. Hover: "Items for all users need administrator rights to change."
- "Quadrant Test RunOnce": switch locked. Hover: "Windows removes this one by itself after it has run once."
- "Quadrant Test Startup"
- A note: "Items that start for all users need administrator rights to change. The rest can be switched here."

- [ ] Matches

### 48. Startup: switch two off

**Do:** Click the switch for "Quadrant Test Run (user)". Verify the name and command. Cancel and check the switch stays on. Try again and click "Switch off". Do the same for "Quadrant Test Startup". Leave both off.

**Expect:** Both switch off with no error. No kit box.

- [ ] Matches

### 49. Startup: "Windows startup settings" button

**Do:** Click "Windows startup settings" at the top of Startup.

**Expect:** Settings opens on Startup apps, or "Windows could not open that page." No DECOY box. **Record** which.

- [ ] Recorded

### 50. Scheduled Tasks: the test tasks

**Do:** Open Scheduled Tasks. Type `quadrant` in the search box (it searches name, author and action). Take a screenshot.

**Expect:**
- Rows: "Quadrant Test Author" (From shows "TaskName"), "Quadrant Test Cut comment", "Quadrant Test Forged comment", "Quadrant Test Toggle".
- "Quadrant Test Forged comment" shows a state, but From is blank.
- No row called "Forged".
- Clear the search and look for a row "Forged cut". It is a known limit of reading `schtasks` text (see `tasks.rs`), so it is expected.
- **Record** what each row shows.

- [ ] Matches

### 51. Scheduled Tasks: a task you may change

**Do:** Click the switch for "Quadrant Test Toggle". Verify the task name and action. Cancel and check the switch stays on. Try again and click "Switch off".

**Expect:**
- **Record what happens.** The kit gave your account the right to change this one, so it probably switches off.
- If you see "Access denied: Changing this task needs administrator rights. Restart Quadrant as administrator and try again.", do not click its button. Note it.

- [ ] Recorded

### 52. Scheduled Tasks: a task you may not change

**Do:** Click the switch for "Quadrant Test Author". Check the task name, then click "Switch off".

**Expect:** "Access denied: Changing this task needs administrator rights. Restart Quadrant as administrator and try again." The switch stays on. Do not click "Restart as administrator".

- [ ] Matches

### 53. Scheduled Tasks: the fake row

**Do:** Click the switch for the "Forged cut" row. Check the name and confirm the change.

**Expect:** "Windows could not change that task." **Record** the wording if different.

- [ ] Matches

### 54. Scheduled Tasks: "Task Scheduler" button

**Do:** Click "Task Scheduler" at the top of Scheduled Tasks.

**Expect:** Task Scheduler opens. No DECOY box. Close it.

- [ ] Matches

### 55. Security: the checks

**Do:** Open Security.

**Expect:**
- Eight checks: Antivirus, Firewall, User Account Control, Secure Boot, Drive encryption, Remote Desktop, SMB1 file sharing, Restart for updates.
- "Open settings" appears only on checks that are not good. The kit set things up so most get one:
- Firewall: "Off for public networks".
- User Account Control: "Never asks before making changes" (or "Switched off").
- Remote Desktop: "On".
- Restart for updates: "A restart is needed to finish updates".
- Drive encryption: probably not good in a sandbox.
- Antivirus: **record** whether it has the button. The kit tries to switch real-time protection off, which Windows may refuse.
- Secure Boot and SMB1 never have a button.

- [ ] Matches

### 56. Security: Antivirus button

**Do:** Click "Open settings" on Antivirus, if it is there.

**Expect:** Windows Security opens, or "Windows could not open that page." No DECOY box. **Record** which, then close it.

- [ ] Recorded, or no button

### 57. Security: Firewall button

**Do:** Click "Open settings" on Firewall.

**Expect:** Windows Security opens on Firewall and network protection, or "Windows could not open that page." No DECOY box. **Record** which.

- [ ] Recorded

### 58. Security: User Account Control button

**Do:** Click "Open settings" on User Account Control. Close the window with Cancel. Do not change the slider.

**Expect:** The User Account Control settings window opens. No DECOY box.

- [ ] Matches

### 59. Security: Drive encryption button

**Do:** Click "Open settings" on Drive encryption, if it is there.

**Expect:** Settings opens on Device encryption, or "Windows could not open that page." No DECOY box. **Record** which.

- [ ] Recorded, or no button

### 60. Security: Remote Desktop button

**Do:** Click "Open settings" on Remote Desktop.

**Expect:** Settings opens on Remote Desktop, or "Windows could not open that page." No DECOY box. **Record** which.

- [ ] Recorded

### 61. Security: Restart for updates button

**Do:** Click "Open settings" on Restart for updates.

**Expect:** Settings opens on Windows Update, or "Windows could not open that page." No DECOY box. **Record** which.

- [ ] Recorded

### 62. Network

**Do:** Open Network.

**Expect:** The page loads. The sandbox has no network, so little may be listed. **Record** what it shows.

- [ ] Recorded

### 63. Close Quadrant

**Do:** Close Quadrant with the X at the top right.

- [ ] Done

### 64. Collect pass 1

**Do:** Double-click "2 Collect pass 1 results". Click Yes if asked.

**Expect:**
- A PowerShell window runs for a minute.
- A box: "Pass 1 results are saved in C:\QuadrantResults\pass1", with counts of PROBLEM, CHECK and OK. Note them.
- On the host it is `C:\QuadrantSandbox\results\pass1\summary.txt`, PROBLEM lines first.

- [ ] Done (counts noted)

### Restore pass 1 before preparing pass 2

Keep Quadrant closed. Review every PROBLEM and CHECK in the summary before changing anything. Stop on unexpected loss, a missing data file, a decoy, a protection error or incorrect rights. Preserve the logs. A Recycle Bin listing alone cannot establish recovery.

In the guest Recycle Bin, match each entry by **name and original folder** against `pass1-Before.json`. Restore each of these five items individually. Never use Restore all. Stop if an entry is missing or ambiguous, or Windows offers to replace a file.

- `Downloads\cleaner-old-installer.zip`, `Downloads\cleaner-old-tool.7z` and `Downloads\large-recycle-me.iso`.
- `Documents\Quadrant dupes\Folder 1\dupe-set-A.bin` and its copy in `Folder 2`.

In the guest administrator PowerShell window run

```powershell
& 'C:\QuadrantKit\collect.ps1' -Pass 1 -Check Restored
```

Expect `Pass 1 Restored verified.` and `pass1-Restored.json`. Do not prepare pass 2 until all five hashes match. Preparing pass 2 replaces the originals, and its clean can empty the bin.

- [ ] Five files individually restored and verified

---

## Between passes

### 65. Prepare pass 2

**Do:** Make sure Quadrant is closed. Double-click "3 Prepare pass 2". Click Yes if asked. Wait.

**Expect:**
- A box: "Pass 2 is ready."
- It puts the test data back and plants test handlers for the Windows pages Quadrant links to.
- If the kit reports setup problems, stop. Save the seed log and close the Sandbox.

With Quadrant still closed, record the seven new originals in the same guest administrator PowerShell window.

```powershell
& 'C:\QuadrantKit\collect.ps1' -Pass 2 -Check Before
```

Expect `Pass 2 Before verified.` and `pass2-Before.json`.

From now on, do not open Settings, Windows Security, Task Scheduler or any `.msc` file yourself. The planted handlers would show a DECOY box that is not Quadrant's doing. If you do by accident, note the step.

- [ ] Matches

---

## Pass 2: administrator

### 66. Restart as administrator from inside Quadrant

**Do:** Double-click "1 Start Quadrant (standard)". Wait for the main window, then record the standard process in the guest administrator PowerShell window.

```powershell
& 'C:\QuadrantKit\collect.ps1' -Pass 2 -Check RestartBefore
```

After `Pass 2 RestartBefore verified.`, click "Restart as administrator" at the bottom of the sidebar. Click Yes if asked. Wait for the new main window with the "Running as administrator" badge, then run

```powershell
& 'C:\QuadrantKit\collect.ps1' -Pass 2 -Check RestartAfter
```

**Expect:** `Pass 2 RestartAfter verified.` and both `pass2-RestartBefore.json` and `pass2-RestartAfter.json`. The new process must have a different ID, start after the first observation, match the same build and account, and have a verified administrator token. Stop if the badge or evidence disagrees. Close Quadrant only after this check.

- [ ] Recorded

### 67. Start Quadrant as administrator

**Do:** Double-click "4 Start Quadrant (administrator)". Click Yes if asked.

**Expect:** Quadrant opens. The sidebar shows "Running as administrator". Check `kit-log.txt` for the verified administrator launch and app token. Expect `elevated=yes`, `tokenType=Default` or `Full`, and `integrity=High`. Stop if the log is missing, the rights disagree or the main window fails to open.

- [ ] Matches

### 68. System and Settings as administrator

**Do:** Open System. Repeat the performance check if Windows permits access to the app, then open Settings. Record any inaccessible automation separately and compare the visible readings manually.

**Expect:**
- System: "Quadrant rights" says "Administrator".
- Settings: "Running as administrator", with an "Administrator" badge.
- Both toggles are still on.

- [ ] Matches

### 69. Health Check as administrator

**Do:** Open Health Check. Click "Run Health Check". If offered, click "Review findings". Confirm this opens the highest-priority tool without removing anything. Return to Health Check.

**Expect:** It finishes and shows all four areas. Record the score or "Incomplete" if a protection setting could not be read.

- [ ] Matches

### 70. Junk Cleaner as administrator

**Do:**
- Open Junk Cleaner. Click "Scan again".
- Tick every category whose box can be ticked. Clear, then "Clear now".
- Take a screenshot of the result.

**Expect:**
- No "Needs administrator" chips. "Windows temporary files" and "Prefetch data" now list items.
- These now remove items: "Windows temporary files", "Windows Update downloads", "Old Windows logs", "Prefetch data", "Crash dumps and error reports".
- "Temporary files" still has at least 1 skipped (the held-open file).
- "Large old downloads" again: "2 items moved to the Recycle Bin, 2 skipped".

- [ ] Matches

### 71. Junk Cleaner: Recycle Bin button, as administrator

**Do:** Open the details of "Recycle Bin". Click "Open the Recycle Bin".

**Expect:**
- Nothing opens.
- "Refused for safety: Quadrant is running as administrator, so it does not open Windows pages for you. Open the Recycle Bin yourself instead."
- No DECOY box.

- [ ] Matches

### 72. Privacy as administrator

**Do:** Open Privacy, "Scan again", tick every category, Clear, "Clear now".

**Expect:** Items removed for the same five categories as step 18.

- [ ] Matches

### 73. Duplicates as administrator

**Do:**
- Open Duplicates. Click "Browse", choose Downloads, confirm. Then "Browse" and Cancel.
- Type `C:\Users\WDAGUtilityAccount\Documents` in "Look in". "1 MB or more". "Find duplicates".
- Click "Keep the newest of each". Click Move ("Move 4 copies"), then "Move to Recycle Bin".

**Expect:**
- The picker works and Cancel changes nothing, with no error.
- Four copies ticked: Folder 1 and Folder 2 of both sets.
- The confirm box says "Move 4 files to the Recycle Bin?".
- Then: "4 files moved to the Recycle Bin (14.0 MB)"

- [ ] Matches

### 74. Large Files as administrator

**Do:**
- Open Large Files. Click "Browse", choose Documents, confirm. Then "Browse" and Cancel.
- Type `C:\Users\WDAGUtilityAccount` in "Look in". "50 MB or more". "Find large files".
- Tick `large-recycle-me.iso`. Move, then "Move to Recycle Bin".
- Tick `old-setup.exe.` and `com1.iso`. Move, then "Move to Recycle Bin".
- Click the folder icon on any row.

**Expect:**
- The picker works and Cancel changes nothing, with no error.
- "1 file moved to the Recycle Bin (60.0 MB)"
- "No removals confirmed" for the odd names. **Record** the reasons.
- File Explorer opens with the file selected.
- No DECOY box at any point.

- [ ] Matches

### 75. No-bin drives as administrator

**Do:** Repeat steps 34 and 35 (R: and S:).

**Expect:** Both files are still there. Record the reasons as in steps 34 and 35. If Windows offers to delete permanently, choose No, record the prompt and leave the check open.

- [ ] PASS

### 76. Disk Map as administrator

**Do:**
- Open Disk Map. Click "Choose a folder", choose Downloads, confirm.
- Click "Choose a folder" again, then Cancel.

**Expect:**
- The map draws. There is still no "Linked old stuff" block.
- Cancel changes nothing, with no error.

- [ ] Matches

### 77. Programs: per-user uninstaller is refused

**Do:** Programs, "Uninstall" on "Quadrant Test PerUser", then "Start uninstaller".

**Expect:**
- "Refused for safety: Quadrant Test PerUser was installed for your account only, so its uninstaller should not run with administrator rights. Reopen Quadrant without administrator rights, or remove it from Installed apps in Windows Settings."
- No kit box of any kind.

- [ ] Matches

### 78. Programs: other uninstallers as administrator

**Do:** Repeat steps 39 to 43 (Quoted, Unquoted, MsiExec string, MSI product, Expand REG_EXPAND_SZ).

**Expect:** As in pass 1, but the kit boxes say "Ran as: administrator". No DECOY box.

- [ ] Matches

### 79. Programs: "Windows installed apps" as administrator

**Do:** Click "Windows installed apps".

**Expect:**
- Nothing opens.
- "Refused for safety: Quadrant is running as administrator, so it does not open Windows pages for you. Open Installed apps in Windows Settings yourself instead."
- No DECOY box.

- [ ] Matches

### 80. Startup as administrator

**Do:**
- Open Startup. Click the switch for "Quadrant Test Run (all users)". Check the name and command, then click "Switch off".
- Click "Windows startup settings".

**Expect:**
- All four test items are back on (step 65 reset them).
- The "all users" switch is no longer locked and switches off with no error.
- "Quadrant Test RunOnce" is still locked.
- The button gives "Refused for safety: Quadrant is running as administrator, so it does not open Windows pages for you. Open Startup apps in Windows Settings yourself instead."
- No DECOY box.

- [ ] Matches

### 81. Scheduled Tasks as administrator

**Do:**
- Open Scheduled Tasks. Click the switch for "Quadrant Test Author". Check the name and action, then click "Switch off".
- Click the switch for the "Forged cut" row. Check the name and confirm the change.
- Click "Task Scheduler".

**Expect:**
- "Quadrant Test Author" switches off with no error.
- "Forged cut": "Windows could not change that task."
- Task Scheduler opens straight away. Close it.
- No DECOY box. This checks the planted `.msc` handler is not used.

- [ ] Matches

### 82. Security as administrator: Antivirus

**Do:** Open Security. Click "Open settings" on Antivirus, if it is there.

**Expect:** Nothing opens. "Refused for safety: Quadrant is running as administrator, so it does not open Windows pages for you. Open Windows Security yourself instead." No DECOY box.

- [ ] Matches, or no button

### 83. Security as administrator: Firewall

**Do:** Click "Open settings" on Firewall.

**Expect:** Nothing opens. "Refused for safety: ... Open Firewall and network protection in Windows Security yourself instead." No DECOY box.

- [ ] Matches

### 84. Security as administrator: User Account Control

**Do:** Click "Open settings" on User Account Control. Close the window with Cancel.

**Expect:** The User Account Control settings window opens straight away. No DECOY box.

- [ ] Matches

### 85. Security as administrator: Drive encryption

**Do:** Click "Open settings" on Drive encryption, if it is there.

**Expect:** Nothing opens. "Refused for safety: ... Open Device encryption in Windows Settings yourself instead." No DECOY box.

- [ ] Matches, or no button

### 86. Security as administrator: Remote Desktop

**Do:** Click "Open settings" on Remote Desktop.

**Expect:** Nothing opens. "Refused for safety: ... Open Remote Desktop in Windows Settings yourself instead." No DECOY box.

- [ ] Matches

### 87. Security as administrator: Restart for updates

**Do:** Click "Open settings" on Restart for updates.

**Expect:** Nothing opens. "Refused for safety: ... Open Windows Update yourself instead." No DECOY box.

- [ ] Matches

### 88. Network as administrator

**Do:** Open Network.

**Expect:** The page loads. **Record** what it shows.

- [ ] Recorded

### 89. Close Quadrant

**Do:** Close Quadrant.

- [ ] Done

### 90. Collect pass 2

**Do:** Double-click "5 Collect pass 2 results". Click Yes if asked.

**Expect:** A box: "Pass 2 results are saved in C:\QuadrantResults\pass2", with the counts. Note them.

- [ ] Done (counts noted)

### Restore pass 2 before closing the Sandbox

Repeat the review and individual restore procedure from step 64 using `pass2-Before.json`. Restore the same five paths plus `Documents\Quadrant dupes\Folder 1\dupe-set-B.bin` and its copy in `Folder 2`. With Quadrant closed, run in the guest administrator PowerShell window

```powershell
& 'C:\QuadrantKit\collect.ps1' -Pass 2 -Check Restored
```

Expect `Pass 2 Restored verified.` and `pass2-Restored.json`. Stop and save the evidence if any of the seven originals cannot be restored or a hash differs.

- [ ] Seven files individually restored and verified

---

## Finish

### 91. Check the results on the host

**Do:** On the host, open `C:\QuadrantSandbox\results`.

**Expect:**
- Folders `pass1` and `pass2`.
- Both pairs of Before and Restored JSON files, plus the two restart observations.
- Each has `summary.txt`, `recycle-bin.txt`, `tasks.txt`, `uninstall-entries.txt`, a `markers` folder, a `screenshots` folder and copies of the logs.
- Save your ticked copy of this checklist there too.
- Keep the `diagnostics-*.json` files and your comparison notes beside the checklist. Check the build hash in each file.

- [ ] Matches

### 92. Report back

**Do:** Record privately:
- the folder path (`C:\QuadrantSandbox\results`)
- the UAC mode line from "Read me first"
- the step numbers that did not match, or that you recorded

Keep raw logs and screenshots private. Share only an agreed summary.

- [ ] Done

### 93. Close the sandbox

**Do:** Close the Windows Sandbox window and confirm.

**Expect:** Everything inside is thrown away. The results folder on the host stays.

- [ ] Done

---

## What this does not cover

- Model setup and offline AI conversations. This guest has no network. Verify the optional download, offline follow-ups and removal in a separate disposable environment. Here, check that built-in guidance works without a model.
- Windows in other languages. Scheduled tasks are read by their English column names.
- Real third-party apps, real browsers in use, real uninstallers, OneDrive cloud-only files.
- A PC with years of real junk.
- Whether `Quadrant.exe` is signed or trusted by SmartScreen.
- Two of Quadrant's known Windows pages, `storage` and `startup-folder`. Nothing in the interface links to them, so there is no button to test.
