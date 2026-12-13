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


class CaptureTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.raw = Path(temp.name) / "raw"
        self.raw.mkdir()
        self.capture = make_screenshots.Capture("unused", self.raw)

    @mock.patch.object(make_screenshots.time, "sleep")
    @mock.patch.object(make_screenshots, "subprocess")
    def test_output_names(self, processes, sleep):
        self.capture.shot("servers-metric-next30")
        self.capture.rec_start("add-server")
        self.assertEqual(processes.run.call_args.args[0][-1],
                         str(self.raw / "servers-metric-next30.png"))
        self.assertEqual(processes.Popen.call_args.args[0][-1],
                         str(self.raw / "add-server.mp4"))

    @mock.patch.object(make_screenshots, "subprocess")
    def test_rejects_paths_and_links_before_capture(self, processes):
        outside = self.raw.parent / "outside"
        for capture, suffix in ((self.capture.shot, ".png"),
                                (self.capture.rec_start, ".mp4")):
            sentinel = outside.with_suffix(suffix)
            sentinel.write_text("keep")
            link = self.raw / f"linked{suffix}"
            link.symlink_to(sentinel)
            (self.raw / f"dangling{suffix}").symlink_to(self.raw.parent / "missing")
            for name in ("", "..", "a" * 252, "./shot", "a/b", r"a\b", "../outside", str(outside),
                         "shot.png", "bad\n", "-option", "linked", "dangling"):
                with self.subTest(name=name, suffix=suffix), self.assertRaisesRegex(
                        ValueError, "capture"):
                    capture(name)
            self.assertTrue(link.is_symlink())
            self.assertEqual(sentinel.read_text(), "keep")
            self.assertFalse((self.raw.parent / "missing").exists())
        processes.run.assert_not_called()
        processes.Popen.assert_not_called()

    @mock.patch.object(make_screenshots, "subprocess")
    def test_linked_output_directory(self, processes):
        with mock.patch.object(make_screenshots, "ROOT", self.raw):
            (self.raw / "build").symlink_to(self.raw.parent, target_is_directory=True)
            capture = make_screenshots.Capture("unused", self.raw / "build/shots/raw")
            with self.assertRaisesRegex(ValueError, "capture directory"):
                capture.prepare_directory()
            with self.assertRaisesRegex(ValueError, "capture directory"):
                capture.shot("servers")
            self.assertFalse((self.raw.parent / "shots").exists())
            processes.run.assert_not_called()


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

    def _assert_tour_rejected(self, tours, expected_error, *flags):
        pubspec = make_screenshots.ROOT / "pubspec.yaml"
        lock = make_screenshots.ROOT / "pubspec.lock"
        before = pubspec.read_bytes(), lock.read_bytes()
        result = subprocess.run(
            [sys.executable, str(make_screenshots.ROOT / "tool/make_screenshots.py"),
             "--udid", "unused", "--only", tours, *flags],
            text=True, capture_output=True, check=False)
        self.assertEqual((pubspec.read_bytes(), lock.read_bytes()), before)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn(expected_error, result.stderr)

    def test_conditional_tour_requires_its_fixture_mode(self):
        for name, flag in (("servers-partial", "--partial"),
                           ("costs-incomplete", "--incomplete")):
            with self.subTest(tour=name):
                self._assert_tour_rejected(f"servers,{name}", f"requires {flag}")

    def test_mixed_unknown_tour_fails_before_mutation(self):
        self._assert_tour_rejected(
            "servers, costs-incomplet", "unknown screenshot tours: costs-incomplet", "--incomplete")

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
