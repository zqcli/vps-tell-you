"""Focused safety checks for the screenshot host harness.

Run with the SSH fixture's Python: python -m unittest tool.test_make_screenshots
"""

import contextlib
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

from tool import make_screenshots


class ScreenshotHarnessTest(unittest.TestCase):
    def test_demo_ssh_uses_and_cleans_only_its_own_directory(self):
        with tempfile.TemporaryDirectory(prefix="screenshot-test-") as parent:
            sentinel = Path(parent) / "unrelated.txt"
            sentinel.write_text("do not change")
            roots = []
            with mock.patch.object(make_screenshots.tempfile, "tempdir", parent), \
                    mock.patch.object(make_screenshots, "SSH_PORT", 0):
                for fail in (False, True):
                    with self.subTest(early_error=fail):
                        try:
                            with make_screenshots.demo_ssh(sys.executable) as process:
                                root = Path(process.args[-1])
                                roots.append(root)
                                self.assertEqual(root.parent.resolve(), Path(parent).resolve())
                                self.assertTrue((root / "notes.txt").is_file())
                                self.assertIsNone(process.poll())
                                self.assertEqual(sentinel.read_text(), "do not change")
                                if fail:
                                    raise ValueError("early exit")
                        except ValueError as error:
                            self.assertTrue(fail)
                            self.assertEqual(str(error), "early exit")
                        self.assertIsNotNone(process.poll())
                        self.assertFalse(root.exists())
                        self.assertEqual(sentinel.read_text(), "do not change")
            self.assertNotEqual(roots[0], roots[1])

    def test_conditional_tour_requires_its_fixture_mode(self):
        pubspec = make_screenshots.ROOT / "pubspec.yaml"
        lock = make_screenshots.ROOT / "pubspec.lock"
        before = pubspec.read_bytes(), lock.read_bytes()
        for name, flag in (("servers-partial", "--partial"),
                           ("costs-incomplete", "--incomplete")):
            with self.subTest(tour=name):
                result = subprocess.run(
                    [sys.executable, str(make_screenshots.ROOT / "tool/make_screenshots.py"),
                     "--udid", "unused", "--only", f"servers,{name}"],
                    text=True, capture_output=True, check=False)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn(f"requires {flag}", result.stderr)
        self.assertEqual((pubspec.read_bytes(), lock.read_bytes()), before)

    def test_mixed_unknown_tour_fails_before_mutation(self):
        pubspec = make_screenshots.ROOT / "pubspec.yaml"
        lock = make_screenshots.ROOT / "pubspec.lock"
        before = pubspec.read_bytes(), lock.read_bytes()
        result = subprocess.run(
            [sys.executable, str(make_screenshots.ROOT / "tool/make_screenshots.py"),
             "--udid", "unused", "--only", "servers, costs-incomplet", "--incomplete"],
            text=True, capture_output=True, check=False)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("unknown screenshot tours: costs-incomplet", result.stderr)
        self.assertEqual((pubspec.read_bytes(), lock.read_bytes()), before)

    def test_conditional_tour_accepts_matching_mode(self):
        for name, flag, normalized in (
            ("servers-partial", "--partial", "servers-partial"),
            ("servers, costs-incomplete", "--incomplete", "servers,costs-incomplete"),
        ):
            with self.subTest(tour=name), \
                    mock.patch.object(sys, "argv", ["make_screenshots.py", "--udid", "unused",
                                                   "--only", name, flag]), \
                    mock.patch.object(make_screenshots, "integration_test_dependency",
                                      return_value=contextlib.nullcontext()), \
                    mock.patch.object(make_screenshots, "run") as run:
                make_screenshots.main()
                run.assert_called_once()
                self.assertEqual(run.call_args.args[0].only, normalized)


if __name__ == "__main__":
    unittest.main()
