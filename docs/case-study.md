# Quadrant: building a PC cleaner that has to earn its admin rights

Quadrant is a Windows 11 app that looks for junk, duplicate files, startup clutter and weak security settings, then lets you decide what to change. It's written in Rust with a Tauri window. The code is public and the first beta is still in testing, so there is no download yet.

I'm a cybersecurity professional moving into AppSec, AI security and DevSecOps. I built this by directing two AI coding tools, Claude and Codex. My part was the intent, the architecture and the security logic.

I built it because I no longer wanted to pay for PC tune-up tools.

## The problem

A PC cleaner is an awkward thing to secure. It deletes files, it often runs as administrator, and it reads names and commands that other programs can control. A small mistake can delete the wrong file or hand someone else's program administrator rights.

The question behind most of the design was: what happens if something on the PC lies to it?

## From Python to Rust

It started as WinScan, a Python app. In November 2026 it was rebuilt from scratch as Quadrant, with a Rust core that does the work and a plain HTML, CSS and JavaScript window on top.

That split is also the main trust boundary. The window can ask for things, but Rust decides. When you delete a file, the window sends an ID from a scan and never a path. Rust checks that ID against its own list before touching anything.

I went with Rust because I understood it to be a secure language. Its compiler rules out many common memory bugs. It can't tell you that you're about to delete the wrong file, so the checks below still had to be designed and tested.

## Decisions that shaped it

**Check the file you're deleting, not its name.** A folder can be swapped for a link between the scan and the clean. Quadrant opens each file without following links, checks it, then deletes or recycles it while still holding it open.

**Don't let a standard user's settings run as administrator.** Any program you run can register an uninstaller under your own account. If Quadrant ran that as administrator, it would give that program administrator rights. It refuses. If Windows can't say whether Quadrant is running as administrator, it assumes the answer is yes.

**Use full paths for Windows tools.** Quadrant is a portable app, so it could be sitting in a Downloads folder beside a fake `powershell.exe`. Writing the [threat model](../threat-model.md) turned up that it was starting Windows tools by name alone. [PR #7](https://github.com/craigmccart/quadrant/pull/7) fixed that and several related problems.

**Give the AI model very little power.** The optional assistant uses a small model on your own PC. The model only works out what your question is about. The app supplies the figures and the wording, and nothing said in the chat can approve a change. The model file is pinned by version, size and SHA-256.

## Testing it without trusting it

Unit tests can't tell you what Windows will really do with a full Recycle Bin. So the project has its own test kit for Windows Sandbox, a throwaway copy of Windows. It plants harmless test files, traps and decoy programs, then works through 93 steps as a standard user and as an administrator.

Testing real builds in the Sandbox led to fixes like these:

- **A file could have been lost for good.** With a 1 MB Recycle Bin and a 55 MB file, Windows offered to delete the file permanently instead of recycling it. The test answered No and the file survived. Quadrant now checks the bin's limit first and refuses.
- **A reassuring score was wrong.** Health Check could rate Speed as good while memory use was high. Anything over 85% is now flagged and takes you to the right page.
- **Buttons were hidden.** At 175% display scaling, the taskbar covered part of the clean-up review. The window now checks the space available before it opens.

The first two were fixed in [PR #20](https://github.com/craigmccart/quadrant/pull/20) and the third in [PR #21](https://github.com/craigmccart/quadrant/pull/21).

## Checking the checks

AI tools helped write and run the tests too, so their results needed checking as well.

In an earlier round, separate AI reviewers were told to disprove the test record using the raw files. They found a step marked as passed that hadn't passed. A script was looking for the words "Windows Update" and found them on the wrong Settings page. The step was reopened and the total came down from 81 to 80.

The same round showed that the privacy wording was too broad. Some of the docs said the model download was the only outside connection. That's true of Quadrant's own code, but WebView2, the Microsoft component that draws the window, makes connections of its own. [PR #23](https://github.com/craigmccart/quadrant/pull/23) corrects the docs.

## The pipeline

Every pull request runs formatting, linting, tests and a release build. It also gets secret scanning, a dependency audit, CodeQL and dependency review. Release builds come from GitHub Actions with a checksum and signed build provenance, so you can check where a file was built.

## Where it stands

The latest test build, made from commit `ed747c3` and tested on 31 December 2026, has 80 of the 93 Sandbox steps supported by evidence and 13 open. The open ones need a person at the keyboard or a full Windows PC.

Some things aren't done:

- After files are restored, Windows leaves small Recycle Bin records behind, so the strictest recovery check still fails. The files themselves came back intact. Windows did the same without Quadrant on an earlier build.
- There have been no first-use sessions with real people yet.
- The app isn't code-signed, and Windows 10 is untested.
- The open checks have to be finished on this exact file, because the file that was tested is the one that gets released.

## Have a look

- [Threat model](../threat-model.md)
- [Development checks and their limits](../tools/sandbox/VERIFICATION.md)
- [The Sandbox checklist](../tools/sandbox/CHECKLIST.md)
- [The Rust core](../crates/core/src)
