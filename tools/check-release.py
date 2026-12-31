"""Check that the approved build is the right one to release. Changes nothing.

.github/approved-build.json records the exact build that passed testing. This
checks the record, the version, and that the app's source has not changed since
that build. The Release workflow then checks the file itself.

Before tagging, run: python tools/check-release.py
On a tag, the Release workflow runs it again with --tag.
"""
import argparse
import json
import os
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
RECORD = ROOT / ".github/approved-build.json"
FIELDS = {
    "version": r"[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?",
    "commit": r"[0-9a-f]{40}",
    "run": r"[1-9][0-9]{0,19}",
    "sha256": r"[0-9a-f]{64}",
}
# Paths that never reach Quadrant.exe. Anything else counts as the app, so a
# new file or folder stops a release until it is tested or listed here.
NOT_THE_APP = ["*.md", "docs/**", "assets/**", "tools/**", ".github/**", ".claude/**"]


def stop(message):
    # GitHub shows ::error:: lines on the run page.
    print(f"::error::{message}" if os.environ.get("GITHUB_ACTIONS") else f"Stop: {message}")
    sys.exit(1)


def git(*args):
    return subprocess.run(["git", *args], cwd=ROOT, capture_output=True, text=True, encoding="utf-8")


def read_record():
    if not RECORD.is_file():
        stop("No approved build. Add .github/approved-build.json once a build has passed testing.")
    try:
        record = json.loads(RECORD.read_text(encoding="utf-8"))
    except ValueError:
        record = None
    if not isinstance(record, dict):
        stop("Could not read .github/approved-build.json.")
    for name, pattern in FIELDS.items():
        value = record.get(name)
        if not isinstance(value, str) or not re.fullmatch(pattern, value):
            stop(f"The {name} in .github/approved-build.json is missing or not valid.")
    return record


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--tag", help="the tag being released")
    args = parser.parse_args()
    record = read_record()
    version, commit = record["version"], record["commit"]

    app = json.loads((ROOT / "src-tauri/tauri.conf.json").read_text(encoding="utf-8"))["version"]
    if app != version:
        stop(f"The app is version {app} but the approved build is {version}.")
    if args.tag is not None and args.tag != f"v{version}":
        stop(f"The tag must be v{version} to release the approved build.")

    if git("merge-base", "--is-ancestor", commit, "HEAD").returncode:
        stop(f"The approved build's commit {commit} is not part of this version's history.")
    # --no-renames, so moving an app file into a skipped folder still shows.
    skipped = [f":(exclude,glob){path}" for path in NOT_THE_APP]
    changed = git("diff", "--name-only", "--no-renames", commit, "HEAD", "--", ".", *skipped)
    if changed.returncode:
        stop("Could not compare this version with the approved build.")
    if changed.stdout.strip():
        files = ", ".join(changed.stdout.split("\n")[:10]).strip(", ")
        stop(f"The app has changed since the approved build, so it needs a new build and test. Changed: {files}")

    print(f"Approved build: version {version}, commit {commit}, run {record['run']}")
    print(f"SHA-256: {record['sha256']}")
    if output := os.environ.get("GITHUB_OUTPUT"):
        with open(output, "a", encoding="utf-8", newline="\n") as handle:
            for name in ("commit", "run", "sha256"):
                handle.write(f"{name}={record[name]}\n")


if __name__ == "__main__":
    main()
