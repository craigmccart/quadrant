"""Tests for check-release.py. Uses throwaway Git repositories only.

Run with: python tools/test_check_release.py
"""
import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).with_name("check-release.py")
VERSION = "3.0.0-beta.1"


class CheckRelease(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        self.git("init", "-q", "-b", "master")
        self.write("src-tauri/tauri.conf.json", json.dumps({"version": VERSION}))
        self.write("crates/core/src/lib.rs", "// one\n")
        self.write("ui/index.html", "one\n")
        self.write("Cargo.lock", "one\n")
        self.write("README.md", "one\n")
        self.write("tools/check-release.py", SCRIPT.read_text(encoding="utf-8"))
        self.built = self.commit("Tested build")
        self.approve()

    def git(self, *args):
        base = ["git", "-c", "user.name=Test", "-c", "user.email=test@example.invalid",
                "-c", "commit.gpgsign=false", "-c", "core.autocrlf=false"]
        return subprocess.check_output([*base, *args], cwd=self.root, text=True).strip()

    def write(self, name, text):
        path = self.root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding="utf-8")

    def commit(self, message):
        self.git("add", "-A")
        self.git("commit", "-q", "-m", message)
        return self.git("rev-parse", "HEAD")

    def approve(self, **changes):
        record = {"version": VERSION, "commit": self.built, "run": "12345", "sha256": "a" * 64}
        record.update(changes)
        record = {k: v for k, v in record.items() if v is not None}
        self.write(".github/approved-build.json", json.dumps(record))
        self.commit("Approve")

    def check(self, *args, ok):
        env = {k: v for k, v in os.environ.items() if k != "GITHUB_OUTPUT"}
        self.output = self.root.parent / f"{self.root.name}-output"
        self.addCleanup(self.output.unlink, missing_ok=True)
        env["GITHUB_OUTPUT"] = str(self.output)
        done = subprocess.run([sys.executable, "tools/check-release.py", *args],
                              cwd=self.root, env=env, capture_output=True, text=True)
        self.assertEqual(done.returncode == 0, ok, done.stdout + done.stderr)
        self.assertNotIn("Traceback", done.stderr)
        if not ok:
            self.assertFalse(self.output.exists(), "a failed check must not pass values on")
        return done.stdout + done.stderr

    def test_matching_build_passes_and_hands_on_its_values(self):
        self.check("--tag", f"v{VERSION}", ok=True)
        self.assertEqual(
            self.output.read_text(encoding="utf-8").splitlines(),
            [f"commit={self.built}", "run=12345", f"sha256={'a' * 64}"],
        )

    def test_passes_without_a_tag_for_a_check_before_tagging(self):
        self.check(ok=True)

    def test_documentation_changes_are_allowed(self):
        self.write("README.md", "two\n")
        self.write("docs/case-study.md", "two\n")
        self.write("tools/sandbox/RELEASE.md", "two\n")
        self.commit("Docs")
        self.check("--tag", f"v{VERSION}", ok=True)

    def test_app_changes_are_refused(self):
        for name in ("crates/core/src/lib.rs", "ui/index.html", "Cargo.lock", "ui/js/notes.md",
                     "src-tauri/new.rs", "build.rs"):
            with self.subTest(name):
                start = self.git("rev-parse", "HEAD")
                self.write(name, "two\n")
                self.commit("Change the app")
                self.assertIn(name, self.check("--tag", f"v{VERSION}", ok=False))
                self.git("reset", "-q", "--hard", start)

    def test_moving_an_app_file_into_docs_is_refused(self):
        (self.root / "docs").mkdir()
        shutil.move(self.root / "ui/index.html", self.root / "docs/index.html")
        self.commit("Move")
        self.assertIn("ui/index.html", self.check(ok=False))

    def test_wrong_tag_is_refused(self):
        for tag in ("v3.0.0", "3.0.0-beta.1", "V3.0.0-beta.1", ""):
            with self.subTest(tag):
                self.check("--tag", tag, ok=False)

    def test_version_mismatch_is_refused(self):
        self.approve(version="3.0.0-beta.2")
        self.check("--tag", "v3.0.0-beta.2", ok=False)

    def test_commit_from_another_branch_is_refused(self):
        self.git("switch", "-q", "--orphan", "other")
        self.write("other.txt", "other\n")
        other = self.commit("Unrelated")
        self.git("switch", "-q", "master")
        self.approve(commit=other)
        self.assertIn("not part of", self.check(ok=False))

    def test_unknown_commit_is_refused(self):
        self.approve(commit="b" * 40)
        self.check(ok=False)

    def test_missing_or_broken_record_is_refused(self):
        path = self.root / ".github/approved-build.json"
        path.unlink()
        self.assertIn("No approved build", self.check(ok=False))
        for text in ("", "{", "[]", "null", '"text"'):
            with self.subTest(text):
                path.write_text(text, encoding="utf-8")
                self.check(ok=False)

    def test_bad_values_are_refused(self):
        bad = {
            "commit": (None, "", "HEAD", "master", "A" * 40, "b" * 39, "--all", f"{'b' * 40}\n"),
            "run": (None, "", 12345, "12a", "1\nrun=2", "../1", "-1"),
            "sha256": (None, "", "g" * 64, "a" * 63, "A" * 64, f"{'a' * 64}\nrun=2"),
            "version": (None, "", 3),
        }
        for key, values in bad.items():
            for value in values:
                with self.subTest(key=key, value=value):
                    self.approve(**{key: value})
                    self.check(ok=False)


if __name__ == "__main__":
    unittest.main()
