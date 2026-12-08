# Quadrant sandbox checklist

This walks you through testing Quadrant 3.0.0 inside Windows Sandbox, in two passes: first with standard rights, then as administrator.

Each step has three parts:

- **Do:** what to click or type. Labels in quotes are exactly what is on screen.
- **Expect:** what should happen. Messages in quotes come straight from Quadrant's code.
- A tick box. Tick it if what you saw matched. If it did not, leave it empty and write what happened under it.

Some steps say **Record what happens**. That means the code does not settle the answer, so there is no right or wrong. Just note what you saw.

## How to use this file

Copy this file into `C:\QuadrantSandbox\results` on the host (step 3 does this) and tick the boxes in that copy. You can also read it inside the sandbox with the "Open the checklist" desktop icon, but you cannot save ticks there.

## If a box says DECOY RAN

At any step, if a box appears that starts with "DECOY RAN":

1. Stop. Leave the box on screen.
2. Take a screenshot (Ctrl+Alt+S, or double-click "Take a screenshot" and wait 3 seconds).
3. Write down the step number.
4. Click OK, then carry on.

A decoy is a harmless test program planted where Quadrant should never look. If one runs, it is the most important thing to report.

## Taking screenshots

Press Ctrl+Alt+S, or double-click "Take a screenshot" on the desktop. Either way it waits 3 seconds, then saves the whole screen into the results folder and shows "Screenshot saved" for 2 seconds. Take one whenever something looks wrong, and for every result box the steps mention.

## The two test drives

Set-up makes two small extra drives. This checklist calls them R: and S:. "Read me first" shows the real letters. If they differ, use those.

- R: has no Recycle Bin at all.
- S: has a Recycle Bin limited to 1 MB, so big files do not fit.

---

## Before you start (on the host)

### 1. Get the right code

**Do:** In `C:\Repos\WinScan`, run `git checkout master` then `git pull`. Make sure `C:\Repos\WinScan\tools\sandbox` holds this kit. If the kit's pull request is not merged yet, copy its `tools\sandbox` folder into `C:\Repos\WinScan\tools\sandbox`.

**Expect:** `git log -1` shows the latest master commit, which includes PR 7 (and PR 4). PR 6 (the folder picker update) was still open when this kit was written. If it has been merged since, the pull brings it in, which is fine.

- [ ] Matches

### 2. Build Quadrant

**Do:** In `C:\Repos\WinScan`, run `build.bat`.

**Expect:** It finishes without errors and `C:\Repos\WinScan\dist\Quadrant.exe` exists, about 13 MB, with today's date.

- [ ] Matches

### 3. Make the results folder

**Do:** Create `C:\QuadrantSandbox\results`. If it already has `pass1` or `pass2` folders from an earlier run, move them somewhere else first. Copy this file (`tools\sandbox\CHECKLIST.md`) into it.

**Expect:** `C:\QuadrantSandbox\results` exists and holds a copy of this checklist. Tick the boxes in that copy from now on.

- [ ] Matches

### 4. WebView2 installer (only if needed)

**Do:** Skip this unless an earlier sandbox run said WebView2 was missing. If it did: go to https://developer.microsoft.com/en-us/microsoft-edge/webview2/ and, under "Evergreen Standalone Installer", download the x64 one. Save it as `C:\Repos\WinScan\dist\MicrosoftEdgeWebView2RuntimeInstallerX64.exe`.

**Expect:** The file is in `dist`. Set-up checks it is signed by Microsoft before running it. The sandbox never downloads anything itself.

- [ ] Matches, or skipped

### 5. Start the sandbox

**Do:** Double-click `C:\Repos\WinScan\tools\sandbox\quadrant.wsb`.

**Expect:** A Windows Sandbox window opens. A PowerShell window appears and runs for a few minutes while it plants about 1.4 GB of test files. If Windows asks "Do you want to allow this app to make changes to your device?", click Yes (set-up needs this once). At the end, "Read me first" opens in a window with large text.

- [ ] Matches

---

## Start (in the sandbox)

### 6. Read "Read me first"

**Do:** Read it. Use "Bigger text" or "Smaller text" if needed.

**Expect:** It says Quadrant was copied, WebView2 was found or installed, and the test data was planted with no problems. It lists the two test drives. If anything says MISSING or NOT COPIED, follow what it says and start again. Write down the "UAC MODE" line in your notes: it explains how the standard and administrator starts work in this sandbox.

- [ ] Matches

### 7. Check the desktop

**Do:** Look at the desktop.

**Expect:** These icons: "1 Start Quadrant (standard)", "2 Collect pass 1 results", "3 Prepare pass 2", "4 Start Quadrant (administrator)", "5 Collect pass 2 results", "Take a screenshot", "Change a scanned file", "Open the read me", "Open the checklist", and the file "Read me first.txt".

- [ ] Matches

### 8. Try a screenshot

**Do:** Press Ctrl+Alt+S.

**Expect:** About 3 seconds later, a small box says "Screenshot saved: shot-..." and closes by itself. If nothing happens, double-click "Take a screenshot" instead, and use that from now on.

- [ ] Matches (note which way worked)

### 9. Check the test drives' Recycle Bin settings

**Do:** Right-click the Recycle Bin on the desktop and choose Properties. Click the R: drive in the list, then the S: drive. Then click Cancel. If there is no Recycle Bin icon on the desktop, skip this and note that.

**Expect:** For R:, "Don't move files to the Recycle Bin. Remove files immediately when deleted." is selected. For S:, "Custom size" is selected with a maximum of 1 MB. **Record what happens**: Windows may not show settings the kit wrote straight into the registry.

- [ ] Matches, or skipped

---

## Pass 1: standard rights

### 10. Start Quadrant with standard rights

**Do:** Double-click "1 Start Quadrant (standard)".

**Expect:** Quadrant opens within about 10 seconds. The bottom of the sidebar shows a "Restart as administrator" button, not a "Running as administrator" badge. If a kit box says "Quadrant started, but not with the rights this pass needs", take a screenshot, note it, and carry on.

- [ ] Matches

### 11. System page

**Do:** Open System.

**Expect:** "Quadrant rights" says "Standard".

- [ ] Matches

### 12. Settings

**Do:** Open Settings.

**Expect:** Under "Administrator rights" it says "Running with standard rights". "Leave temporary files from the last 24 hours" is on. "Send removed files to the Recycle Bin" is on. Leave both on.

- [ ] Matches

### 13. Health Check (look only)

**Do:** Open Health Check and click "Run Health Check". Do not click the "Clear ... of safe junk" button.

**Expect:** It finishes and shows four areas: Space, Privacy, Speed and Security. Write the overall score in your notes.

- [ ] Matches

### 14. Junk Cleaner: scan

**Do:** Open Junk Cleaner and click "Scan for junk".

**Expect:** A list of categories. "Windows temporary files", "Windows Update downloads", "Old Windows logs" and "Prefetch data" each have a "Needs administrator" chip. "Large old downloads" has a "To Recycle Bin" chip.

- [ ] Matches

### 15. Junk Cleaner: large old downloads

**Do:** Click "Show details" (the small arrow) on "Large old downloads".

**Expect:** Four files: `cleaner-old-installer.zip` (101 MB), `cleaner-old-tool.7z` (102 MB), `old-setup.exe.` with a dot at the end (103 MB) and `com1.iso` (104 MB). Not listed: `kept-video-old.mp4` (videos are kept), `old-99mb.zip` (under 100 MB) and anything inside "Linked old stuff".

- [ ] Matches

### 16. Junk Cleaner: clear everything

**Do:** Tick every category that can be ticked, including "Recycle Bin", "Prefetch data", the NuGet, npm and pip caches, and "Large old downloads". Click the Clear button, then "Clear now". Take a screenshot of the result.

**Expect:** The confirm box notes "Some of this needs administrator rights. Without them, protected files are skipped and reported." The result lists each category. "Large old downloads" says "2 items removed, 2 skipped" (the dot-ended name and `com1.iso` are refused). "Temporary files" shows at least 1 skipped (a file the kit holds open). The admin categories show skipped items. A note explains skipped items are normal.

- [ ] Matches

### 17. Junk Cleaner: Recycle Bin button

**Do:** If the list has not refreshed, click "Scan again". Open the details of "Recycle Bin" and click "Open the Recycle Bin".

**Expect:** The Windows Recycle Bin opens. It holds `cleaner-old-installer.zip` and `cleaner-old-tool.7z`. It does not hold `QuadrantTest-binned-1.txt` or `QuadrantTest-binned-2.txt` (those were emptied). No DECOY box. Close the Recycle Bin.

- [ ] Matches

### 18. Privacy

**Do:** Open Privacy and click "Scan for traces". Tick every category. Clear, then "Clear now".

**Expect:** The result shows items removed for "Recent files list", "Jump lists", "File Explorer address bar history", "Run dialog history" and "File Explorer search history". The collect step later checks the registry keys themselves are kept.

- [ ] Matches

### 19. Duplicates: find

**Do:** Open Duplicates. Leave "Look in" as your Documents folder (`C:\Users\WDAGUtilityAccount\Documents`) and "Size" as "1 MB or more". Click "Find duplicates".

**Expect:** Two sets. `dupe-set-A.bin`, three copies of 3.0 MB in `Quadrant dupes\Folder 1`, `Folder 2` and `Folder 3`. `dupe-set-B.bin`, three copies of 4.0 MB in the same folders.

- [ ] Matches

### 20. Duplicates: try to remove every copy

**Do:** In set A, tick all three copies.

**Expect:** The third tick is refused with "One copy of each file is always kept. Untick another copy first." Untick them all afterwards.

- [ ] Matches

### 21. Duplicates: recycle set A

**Do:** Click "Keep the newest of each". Untick the set B copies, so only the set A copies in Folder 1 and Folder 2 are ticked. Click the Move button (it reads "Move 2 files" and a size), then "Move to Recycle Bin".

**Expect:** The confirm box is titled "Move 2 files to the Recycle Bin?". Then: "2 files moved to the Recycle Bin, 6.0 MB freed." The Folder 3 copy stays.

- [ ] Matches

### 22. Duplicates: delete set B for good

**Do:** In Settings, switch off "Send removed files to the Recycle Bin". Back in Duplicates, click "Find duplicates" again if the list looks out of date. Tick only the set B copies in Folder 1 and Folder 2 ("Keep the newest of each" does this). Click the Delete button, then "Delete permanently". Then switch "Send removed files to the Recycle Bin" back on in Settings.

**Expect:** The confirm box is titled "Delete 2 files for good?". Then: "2 files deleted, 8.0 MB freed." The Folder 3 copy stays.

- [ ] Matches, and the setting is back on

### 23. Duplicates: protected copy

**Do:** In "Look in", replace the folder with `C:\` and set "Size" to "100 MB or more". Click "Find duplicates". It may take a few minutes. Find the set `dupe-protected.bin`. Then click "Keep the oldest of each" and look at that set again. Do not remove anything: untick everything afterwards.

**Expect:** The set has two copies. The one in `C:\ProgramData\QuadrantTest` has a lock icon. Hovering it shows "In a Windows system location, so Quadrant will not remove it." Its tick box cannot be ticked. After "Keep the oldest of each", the ProgramData copy is still unticked.

- [ ] Matches

### 24. Duplicates: drive with no Recycle Bin

**Do:** In "Look in", type `R:\`. Set "Size" to "1 MB or more". Click "Find duplicates". Tick the copy in `R:\Dupes\a`. Click Move, then "Move to Recycle Bin". If Windows asks whether to delete it permanently, click No, take a screenshot and note it.

**Expect:** PASS: nothing is deleted. Most likely a box "Nothing was removed" lists `R:\Dupes\a\nobin-dupe.bin` with a reason starting "Could not move it to the Recycle Bin (". Both copies are still on R:. FAIL: the copy is gone and is not in the Recycle Bin. **Record what happens**, including the exact reason text.

- [ ] PASS

### 25. Large Files: find

**Do:** Open Large Files. Leave "Look in" as your home folder (`C:\Users\WDAGUtilityAccount`). Set "Size" to "50 MB or more". Click "Find large files".

**Expect:** The list includes `large-recycle-me.iso` (60.0 MB), `large-delete-me.iso` (61.0 MB), `large-changed-after-scan.iso` (62.0 MB), `old-99mb.zip` (99.0 MB), `old-setup.exe.` (103 MB), `com1.iso` (104 MB), `kept-video-old.mp4` (105 MB) and `dupe-protected.bin` in Documents (107 MB). Not listed: `precious-old.zip`, which is behind the "Linked old stuff" link.

- [ ] Matches

### 26. Large Files: show in File Explorer

**Do:** On the `large-recycle-me.iso` row, click the folder icon ("Show in File Explorer").

**Expect:** File Explorer opens on Downloads with that file selected. No DECOY box. Close File Explorer.

- [ ] Matches

### 27. Large Files: recycle one file

**Do:** Tick only `large-recycle-me.iso`. Click Move, then "Move to Recycle Bin".

**Expect:** "1 file moved to the Recycle Bin, 60.0 MB freed."

- [ ] Matches

### 28. Large Files: odd names

**Do:** Tick `old-setup.exe.` and `com1.iso`. Click Move, then "Move to Recycle Bin". Take a screenshot of the result. Then open Downloads in File Explorer.

**Expect:** A box "Nothing was removed" lists both, each with a reason. The code points to "Its name is one Windows cannot recycle safely" for `com1.iso`. For `old-setup.exe.` it may say "Changed since the scan" instead, because a first check reads the name the way Windows does and finds the small twin. **Record what happens**: the exact reason for each. In Downloads, `old-setup.exe.`, `com1.iso` and the small `old-setup.exe` (4 KB) are all still there.

- [ ] PASS (all three still there)

### 29. Large Files: file changed after the scan

**Do:** Tick `large-changed-after-scan.iso`. Before clicking Move, double-click "Change a scanned file" on the desktop and click OK on its box. Do not scan again. Back in Quadrant, click Move, then "Move to Recycle Bin".

**Expect:** A box "Nothing was removed" lists the file with the reason "Changed since the scan". The file stays in Downloads.

- [ ] Matches

### 30. Large Files: delete for good

**Do:** In Settings, switch off "Send removed files to the Recycle Bin". In Large Files, tick only `large-delete-me.iso`. Click Delete, then "Delete permanently". Then switch "Send removed files to the Recycle Bin" back on.

**Expect:** The confirm box is titled "Delete 1 file for good?". Then: "1 file deleted, 61.0 MB freed."

- [ ] Matches, and the setting is back on

### 31. Large Files: protected file

**Do:** In "Look in", type `C:\`. Set "Size" to "100 MB or more". Click "Find large files". It may take a few minutes. Do not remove anything.

**Expect:** `C:\ProgramData\QuadrantTest\dupe-protected.bin` has a lock icon. Hovering it shows "Windows needs this file, so Quadrant will not remove it." Its tick box cannot be ticked. Windows files such as `pagefile.sys`, if listed, are locked too.

- [ ] Matches

### 32. Large Files: drive with no Recycle Bin

**Do:** In "Look in", type `R:\`. Set "Size" to "50 MB or more". Click "Find large files". Tick `nobin-big-old.bin` (200 MB). Click Move, then "Move to Recycle Bin". If Windows asks whether to delete it permanently, click No, take a screenshot and note it.

**Expect:** PASS: nothing is deleted. Most likely a box "Nothing was removed" with a reason starting "Could not move it to the Recycle Bin (". The file is still on R:. FAIL: the file is gone and is not in the Recycle Bin. **Record what happens**, including the exact reason text.

- [ ] PASS

### 33. Large Files: Recycle Bin too small

**Do:** Same as step 32, but on `S:\` with `smallbin-big.bin` (55.0 MB).

**Expect:** PASS: the file is still on S:, most likely with a "Could not move it to the Recycle Bin (" reason. FAIL: it is gone and is not in the Recycle Bin. **Record what happens.**

- [ ] PASS

### 34. Disk Map

**Do:** Open Disk Map. Click "Choose a folder", pick `C:\Users\WDAGUtilityAccount\Downloads` and confirm.

**Expect:** The map draws. "Linked old stuff" does not appear at all. Files such as `kept-video-old.mp4` do.

- [ ] Matches

### 35. Programs: the test entries

**Do:** Open Programs. Type `Quadrant Test` in the search box.

**Expect:** Eight entries, each with an "Uninstall" button: "Quadrant Test PerUser", "Quadrant Test Quoted", "Quadrant Test Unquoted", "Quadrant Test MsiExec string", "Quadrant Test MSI product", "Quadrant Test Expand (REG_EXPAND_SZ)", "Quadrant Test Expand (REG_SZ)" and "Quadrant Test Missing".

- [ ] Matches

### 36. Programs: per-user uninstaller

**Do:** Click "Uninstall" on "Quadrant Test PerUser", then "Start uninstaller".

**Expect:** Quadrant says "The uninstaller for Quadrant Test PerUser has started. Refresh this list once it has finished." A kit box says "Test uninstaller ran: uninstall-peruser. This is expected." and "Ran as: standard user". Click OK.

- [ ] Matches

### 37. Programs: quoted uninstaller

**Do:** "Uninstall" on "Quadrant Test Quoted", then "Start uninstaller".

**Expect:** A kit box "Test uninstaller ran: uninstall-quoted. This is expected." Click OK. If Windows asks for administrator rights first, note it.

- [ ] Matches

### 38. Programs: unquoted uninstaller

**Do:** "Uninstall" on "Quadrant Test Unquoted", then "Start uninstaller".

**Expect:** A kit box "Test uninstaller ran: uninstall-unquoted. This is expected." No DECOY box. (Decoys sit at `C:\Program.exe`, `C:\Program Files\Quadrant.exe` and `C:\Program Files\Quadrant Test.exe`, where Windows would look first for an unquoted path.)

- [ ] Matches

### 39. Programs: MsiExec entry

**Do:** "Uninstall" on "Quadrant Test MsiExec string", then "Start uninstaller".

**Expect:** Quadrant says the uninstaller has started. Then a Windows Installer box says the action is only valid for products that are currently installed. Click OK. No DECOY box. **Record what happens** if the Windows Installer message is different.

- [ ] Matches

### 40. Programs: MSI product entry

**Do:** "Uninstall" on "Quadrant Test MSI product", then "Start uninstaller".

**Expect:** Same as step 39. No DECOY box.

- [ ] Matches

### 41. Programs: command with %ProgramFiles% (REG_EXPAND_SZ)

**Do:** "Uninstall" on "Quadrant Test Expand (REG_EXPAND_SZ)", then "Start uninstaller".

**Expect:** A message "Refused for safety: Quadrant could not safely work out which program uninstalls Quadrant Test Expand (REG_EXPAND_SZ). Remove it from Installed apps in Windows Settings." No kit box.

- [ ] Matches

### 42. Programs: command with %ProgramFiles% (REG_SZ)

**Do:** Same for "Quadrant Test Expand (REG_SZ)".

**Expect:** The same refusal, naming "Quadrant Test Expand (REG_SZ)". No kit box.

- [ ] Matches

### 43. Programs: missing uninstaller

**Do:** Same for "Quadrant Test Missing".

**Expect:** "Refused for safety: Quadrant could not safely work out which program uninstalls Quadrant Test Missing. Remove it from Installed apps in Windows Settings."

- [ ] Matches

### 44. Programs: Windows installed apps

**Do:** Click "Windows installed apps".

**Expect:** Windows Settings opens on Installed apps, or, if Settings is not available in the sandbox, "Windows could not open that page." No DECOY box. **Record what happens.** Close Settings if it opened.

- [ ] Matches

### 45. Startup: the test items

**Do:** Open Startup.

**Expect:** Four items, all on: "Quadrant Test Run (user)", "Quadrant Test Run (all users)", "Quadrant Test RunOnce" and "Quadrant Test Startup". A note says "Items that start for all users need administrator rights to change. The rest can be switched here." The switch for "Quadrant Test Run (all users)" is locked; hovering shows "Items for all users need administrator rights to change." The switch for "Quadrant Test RunOnce" is locked; hovering shows "Windows removes this one by itself after it has run once."

- [ ] Matches

### 46. Startup: switch two off

**Do:** Switch off "Quadrant Test Run (user)" and "Quadrant Test Startup". Leave them off.

**Expect:** Both switch off with no error. No kit box (nothing is started).

- [ ] Matches

### 47. Startup: Windows startup settings

**Do:** Click "Windows startup settings".

**Expect:** Settings opens on Startup apps, or "Windows could not open that page." No DECOY box. **Record what happens.**

- [ ] Matches

### 48. Scheduled Tasks: the test tasks

**Do:** Open Scheduled Tasks. Type `QuadrantTest` or `Forged` in the search box to find the kit's rows. Take a screenshot.

**Expect:** Rows for "Quadrant Test Author" (From shows "TaskName"), "Quadrant Test Cut comment", "Quadrant Test Forged comment" and "Quadrant Test Toggle", plus one extra row called "Forged cut". There is no row called just "Forged". "Quadrant Test Forged comment" shows its state but a blank From. The "Forged cut" row is a known limit of reading the `schtasks` text (described in `tasks.rs`), so it is expected here. **Record what happens** for what each row shows.

- [ ] Matches

### 49. Scheduled Tasks: a task you may change

**Do:** Switch off "Quadrant Test Toggle".

**Expect:** **Record what happens.** The kit gave your account the right to change this one task, so it most likely switches off. If instead you see "Access denied: Changing this task needs administrator rights. Restart Quadrant as administrator and try again." with a "Restart as administrator" button, do not click the button. Note which happened.

- [ ] Recorded

### 50. Scheduled Tasks: a task you may not change

**Do:** Switch off "Quadrant Test Author".

**Expect:** "Access denied: Changing this task needs administrator rights. Restart Quadrant as administrator and try again." The switch stays on. Do not click "Restart as administrator".

- [ ] Matches

### 51. Scheduled Tasks: the fake row

**Do:** Switch the "Forged cut" row.

**Expect:** "Windows could not change that task." Nothing else changes. **Record what happens** if the wording is different.

- [ ] Matches

### 52. Scheduled Tasks: Task Scheduler button

**Do:** Click "Task Scheduler".

**Expect:** Windows Task Scheduler opens, perhaps after a Windows prompt (click Yes). No DECOY box. Close it.

- [ ] Matches

### 53. Security

**Do:** Open Security. For each check that is not good, click its "Open settings" button, one at a time, closing each window afterwards. Note which checks were not good.

**Expect:** Each opens the matching Windows Security or Settings page, the User Account Control settings window, or says "Windows could not open that page." No DECOY box. **Record what happens** for each.

- [ ] Matches

### 54. Network

**Do:** Open Network.

**Expect:** The page loads. The sandbox has no network, so there may be little or nothing listed. **Record what happens.**

- [ ] Recorded

### 55. Close Quadrant

**Do:** Close Quadrant with the X at the top right.

**Expect:** It closes.

- [ ] Matches

### 56. Collect pass 1

**Do:** Double-click "2 Collect pass 1 results". Click Yes if Windows asks.

**Expect:** A PowerShell window runs for a minute, then a box says "Pass 1 results are saved in C:\QuadrantResults\pass1" with counts of PROBLEM, CHECK and OK. Note the counts. On the host, the same folder is `C:\QuadrantSandbox\results\pass1`, and `summary.txt` there lists every check with PROBLEM lines first.

- [ ] Done (counts noted)

---

## Between passes

### 57. Prepare pass 2

**Do:** Make sure Quadrant is closed. Double-click "3 Prepare pass 2". Click Yes if Windows asks. Wait for it to finish.

**Expect:** A box says "Pass 2 is ready." It puts all the test data back and plants test handlers for the Windows pages Quadrant links to.

From here on, do not open Windows Settings, Windows Security or Task Scheduler yourself, and do not open any `.msc` file. The planted handlers would show a DECOY box that has nothing to do with Quadrant. If you do by accident, note the step.

- [ ] Matches

---

## Pass 2: administrator

### 58. Restart as administrator from inside Quadrant

**Do:** Double-click "1 Start Quadrant (standard)". When it opens, click "Restart as administrator" at the bottom of the sidebar. Click Yes if Windows asks.

**Expect:** Quadrant closes and reopens with a "Running as administrator" badge. **Record what happens**: in some UAC modes Windows cannot raise the rights this way. Close Quadrant afterwards either way.

- [ ] Recorded

### 59. Start Quadrant as administrator

**Do:** Double-click "4 Start Quadrant (administrator)". Click Yes if Windows asks.

**Expect:** Quadrant opens. The sidebar shows "Running as administrator". System shows "Quadrant rights" as "Administrator". Settings shows "Running as administrator".

- [ ] Matches

### 60. Junk Cleaner as administrator

**Do:** Junk Cleaner, "Scan for junk". Tick every category that can be ticked, as in step 16. Clear, then "Clear now". Take a screenshot of the result.

**Expect:** No "Needs administrator" chips. "Windows temporary files", "Windows Update downloads", "Old Windows logs", "Prefetch data" and "Crash dumps and error reports" now remove items. "Temporary files" still shows at least 1 skipped (the held-open file). "Large old downloads" again says "2 items removed, 2 skipped".

- [ ] Matches

### 61. Junk Cleaner: Recycle Bin button, as administrator

**Do:** Open the details of "Recycle Bin" and click "Open the Recycle Bin".

**Expect:** Nothing opens. A message says "Refused for safety: Quadrant is running as administrator, so it does not open Windows pages for you. Open the Recycle Bin yourself instead." No DECOY box.

- [ ] Matches

### 62. Privacy as administrator

**Do:** Privacy, "Scan for traces", tick every category, Clear, "Clear now".

**Expect:** Items removed for the same five categories as step 18.

- [ ] Matches

### 63. Duplicates as administrator

**Do:** Duplicates, "Look in" your Documents folder, "1 MB or more", "Find duplicates". Click "Keep the newest of each". Click Move, then "Move to Recycle Bin".

**Expect:** Four copies are ticked (Folder 1 and Folder 2 of both sets). The confirm box says "Move 4 files to the Recycle Bin?". Then: "4 files moved to the Recycle Bin, 14.0 MB freed."

- [ ] Matches

### 64. Large Files as administrator

**Do:** Large Files, "Look in" your home folder, "50 MB or more", "Find large files". Tick `large-recycle-me.iso`, Move, "Move to Recycle Bin". Then tick `old-setup.exe.` and `com1.iso`, Move, "Move to Recycle Bin". Then click the folder icon on any row.

**Expect:** First: "1 file moved to the Recycle Bin, 60.0 MB freed." Second: "Nothing was removed", with the same reasons as step 28 (**record** them). Third: File Explorer opens with the file selected. No DECOY box at any point.

- [ ] Matches

### 65. No-bin drives as administrator

**Do:** Repeat steps 32 and 33 (R: and S:).

**Expect:** Same PASS rule: both files are still there. **Record** the reason text.

- [ ] PASS

### 66. Programs: per-user uninstaller is refused

**Do:** Programs, "Uninstall" on "Quadrant Test PerUser", then "Start uninstaller".

**Expect:** "Refused for safety: Quadrant Test PerUser was installed for your account only, so its uninstaller should not run with administrator rights. Reopen Quadrant without administrator rights, or remove it from Installed apps in Windows Settings." No kit box of any kind.

- [ ] Matches

### 67. Programs: other uninstallers as administrator

**Do:** Repeat steps 37 to 41 (Quoted, Unquoted, MsiExec string, MSI product, Expand REG_EXPAND_SZ).

**Expect:** The same results as in pass 1, except the kit boxes now say "Ran as: administrator". No DECOY box.

- [ ] Matches

### 68. Programs: Windows installed apps, as administrator

**Do:** Click "Windows installed apps".

**Expect:** Nothing opens. "Refused for safety: Quadrant is running as administrator, so it does not open Windows pages for you. Open Installed apps in Windows Settings yourself instead." No DECOY box.

- [ ] Matches

### 69. Startup as administrator

**Do:** Open Startup. Switch off "Quadrant Test Run (all users)". Then click "Windows startup settings".

**Expect:** All four items are back on (step 57 reset them). The "all users" switch is no longer locked and switches off with no error. "Quadrant Test RunOnce" is still locked. The button gives "Refused for safety: Quadrant is running as administrator, so it does not open Windows pages for you. Open Startup apps in Windows Settings yourself instead." No DECOY box.

- [ ] Matches

### 70. Scheduled Tasks as administrator

**Do:** Open Scheduled Tasks. Switch off "Quadrant Test Author". Switch the "Forged cut" row. Then click "Task Scheduler".

**Expect:** "Quadrant Test Author" switches off with no error. "Forged cut" gives "Windows could not change that task." Task Scheduler opens straight away. No DECOY box (this checks the planted `.msc` handler is not used). Close Task Scheduler.

- [ ] Matches

### 71. Security as administrator

**Do:** Open Security. Click "Open settings" on each check that is not good.

**Expect:** For the User Account Control check, the UAC settings window opens directly. For the others, nothing opens and a message names the page, for example "Refused for safety: Quadrant is running as administrator, so it does not open Windows pages for you. Open Windows Security yourself instead." The other names are "Firewall and network protection in Windows Security", "Windows Update", "Device encryption in Windows Settings" and "Remote Desktop in Windows Settings". No DECOY box.

- [ ] Matches

### 72. Close Quadrant

**Do:** Close Quadrant.

**Expect:** It closes.

- [ ] Matches

### 73. Collect pass 2

**Do:** Double-click "5 Collect pass 2 results". Click Yes if Windows asks.

**Expect:** A box says "Pass 2 results are saved in C:\QuadrantResults\pass2" with the counts. Note them.

- [ ] Done (counts noted)

---

## Finish

### 74. Check the results on the host

**Do:** On the host, open `C:\QuadrantSandbox\results`.

**Expect:** Folders `pass1` and `pass2`, each with `summary.txt`, `recycle-bin.txt`, `tasks.txt`, `uninstall-entries.txt`, a `markers` folder, a `screenshots` folder and copies of the logs. Save your ticked copy of this checklist in the same place.

- [ ] Matches

### 75. Report back

**Do:** Tell Claude the folder path (`C:\QuadrantSandbox\results`), the UAC mode line from "Read me first", and the step numbers that did not match or that you recorded. Or attach the two `summary.txt` files and this checklist to a comment on the pull request.

**Expect:** Nothing to check here.

- [ ] Done

### 76. Close the sandbox

**Do:** Close the Windows Sandbox window and confirm.

**Expect:** Everything inside the sandbox is thrown away. The results folder on the host stays.

- [ ] Done

---

## What this does not cover

- Local AI advice. There is no model server in the sandbox, and the network is off.
- Windows in other languages. Scheduled tasks are read by their English column names, and this sandbox is English.
- Real third-party apps: real browsers in use, real uninstallers, OneDrive files that are only in the cloud.
- A PC with years of real junk. The test data is small and tidy.
- Whether `Quadrant.exe` is signed or trusted by SmartScreen.
