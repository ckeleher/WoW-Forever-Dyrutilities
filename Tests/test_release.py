#!/usr/bin/env python3
"""Tests for Tools/release.py, against a throwaway git repository.

Standard library only; run_tests.py runs these.
"""
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
import zipfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(os.path.dirname(HERE), "Tools"))

import release  # noqa: E402


class ReleaseTests(unittest.TestCase):
    def setUp(self):
        self.repo = tempfile.mkdtemp(prefix="dyru_release_")
        self.addCleanup(shutil.rmtree, self.repo, ignore_errors=True)
        self.git("init", "-q")
        self.write_toc("0.1.0")
        self.write("Core/Core.lua", "-- core\n")
        self.write("LICENSE", "MIT\n")
        self.write("CHANGELOG.md", "# Changes\n\n## 0.1.0\n\n- First.\n")
        self.write("Documents/SPEC.md", "spec\n")

    def git(self, *args):
        subprocess.run(("git", "-C", self.repo, "-c", "user.name=t", "-c",
                        "user.email=t@example.invalid", "-c", "core.autocrlf=false",
                        "-c", "commit.gpgsign=false", "-c", "tag.gpgsign=false") + args,
                       check=True, capture_output=True)

    def write(self, name, text):
        path = os.path.join(self.repo, *name.split("/"))
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w", encoding="utf-8", newline="") as handle:
            handle.write(text)

    def write_toc(self, version, files=("Core\\Core.lua",)):
        self.write(release.TOC_NAME, "## Interface: 16001\n## Version: %s\n# comment\n\n%s\n"
                   % (version, "\n".join(files)))

    def tag(self, name):
        self.git("add", "-A")
        self.git("commit", "-q", "-m", name)
        self.git("tag", name)

    def test_zip_holds_only_the_addon(self):
        path = release.build(self.repo, os.path.join(self.repo, "dist"))
        self.assertEqual(os.path.basename(path), "Dyrutilities-0.1.0.zip")
        with zipfile.ZipFile(path) as archive:
            self.assertEqual(sorted(archive.namelist()),
                             ["Dyrutilities/Core/Core.lua", "Dyrutilities/Dyrutilities.toc",
                              "Dyrutilities/LICENSE"])

    def test_first_release(self):
        self.assertEqual(release.check(self.repo)[:2], (True, "0.1.0"))

    def test_docs_only_change_releases_nothing(self):
        self.tag("v0.1.0")
        self.write("Documents/SPEC.md", "changed\n")
        self.assertFalse(release.check(self.repo)[0])

    def test_line_endings_are_not_a_change(self):
        self.tag("v0.1.0")
        self.write("Core/Core.lua", "-- core\r\n")
        self.assertFalse(release.check(self.repo)[0])

    def test_addon_change_needs_a_higher_version(self):
        self.tag("v0.1.0")
        self.write("Core/Core.lua", "-- changed\n")
        with self.assertRaisesRegex(release.ReleaseError, "Core/Core.lua"):
            release.check(self.repo)

    def test_addon_change_needs_notes(self):
        self.tag("v0.1.0")
        self.write_toc("0.1.1")
        with self.assertRaisesRegex(release.ReleaseError, "## 0.1.1"):
            release.check(self.repo)
        self.write("CHANGELOG.md", "## 0.1.1 (today)\n\n- Fix.\n\n## 0.1.0\n\n- First.\n")
        self.assertEqual(release.check(self.repo)[:2], (True, "0.1.1"))
        self.assertEqual(release.release_notes(self.repo, "0.1.1"), "- Fix.")

    def test_versions_compare_as_numbers(self):
        self.write_toc("0.9.0")
        self.tag("v0.9.0")
        self.write_toc("0.10.0")
        self.tag("v0.10.0")
        self.assertEqual(release.latest_release(self.repo), "0.10.0")

    def test_missing_or_miscased_file_fails(self):
        for entry in ("Core\\Gone.lua", "core\\Core.lua"):
            self.write_toc("0.1.0", (entry,))
            with self.assertRaises(release.ReleaseError):
                release.build(self.repo, os.path.join(self.repo, "dist"))

    def test_bad_version_and_xml_are_refused(self):
        self.write_toc("0.1")
        with self.assertRaises(release.ReleaseError):
            release.check(self.repo)
        self.write_toc("0.1.0", ("UI\\Frames.xml",))
        with self.assertRaisesRegex(release.ReleaseError, "XML"):
            release.check(self.repo)


def run():
    """Run the suite and return the number of failures."""
    suite = unittest.defaultTestLoader.loadTestsFromTestCase(ReleaseTests)
    result = unittest.TextTestRunner(stream=sys.stdout, verbosity=0).run(suite)
    return len(result.failures) + len(result.errors)


if __name__ == "__main__":
    sys.exit(1 if run() else 0)
