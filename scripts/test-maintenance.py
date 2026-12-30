#!/usr/bin/env python3
"""Verify orchestration, failure propagation and temporary output handling."""

import argparse
from contextlib import ExitStack, redirect_stderr, redirect_stdout
import io
from pathlib import Path
import runpy
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch


main = runpy.run_path(str(Path(__file__).with_name("check-maintenance.py")))["main"]
entry = main.__globals__


class MaintenanceTests(unittest.TestCase):
    def setUp(self):
        redirects = ExitStack()
        self.addCleanup(redirects.close)
        redirects.enter_context(redirect_stdout(io.StringIO()))
        redirects.enter_context(redirect_stderr(io.StringIO()))

    def test_app_commands_preserve_both_ci_configurations(self):
        for target in ("standard", "monterey"):
            with self.subTest(target=target), patch.object(subprocess, "run") as run:
                entry["app_checks"](argparse.Namespace(target=target, swift_scratch_path=None))
                commands = [call.args[0] for call in run.call_args_list]
                self.assertEqual(len(commands), 6)
                self.assertEqual(commands[0][1], "scripts/check-localizations.py")
                self.assertEqual(commands[1], ("node", "--test", "scripts/check-installer.mjs"))
                self.assertEqual(commands[2][0], "clang")
                self.assertEqual(commands[3], (commands[2][-1],))
                self.assertFalse(Path(commands[3][0]).parent.exists())
                flags = ("-Xswiftc", "-DEZNTFS_MONTEREY") if target == "monterey" else ()
                self.assertEqual(commands[4], ("swift", "test", *flags))
                self.assertEqual(commands[5], ("swift", "build", "-c", "release", *flags))
                self.assertTrue(all(call.kwargs["check"] for call in run.call_args_list))

    def test_website_checks_use_one_output_and_propagate_failure(self):
        with tempfile.TemporaryDirectory() as folder, patch.object(subprocess, "run") as run:
            output = Path(folder) / "site output"
            entry["website_checks"](output)
            generate, verify, browser = run.call_args_list
            self.assertEqual(generate.args[0][2:], ("--output", str(output)))
            self.assertEqual(verify.args[0][2:], ("--output", str(output), "--check"))
            self.assertEqual(browser.kwargs["env"]["EZNTFS_WEBSITE_TEST_DIR"], str(output))
            run.reset_mock()
            run.side_effect = subprocess.CalledProcessError(1, ["generator"])
            with self.assertRaises(subprocess.CalledProcessError):
                entry["website_checks"](output)
            self.assertEqual(run.call_count, 1)

    def test_all_scope_orders_checks_and_cleans_temporary_site(self):
        events = []
        def website(output):
            self.assertTrue(output.is_dir())
            events.append(output)

        with patch.dict(entry, docs_checks=lambda: events.append("docs"),
                        app_checks=lambda args: events.append("app"), website_checks=website), \
                patch.object(sys, "argv", ["check-maintenance.py", "all"]):
            self.assertEqual(main(), 0)
        self.assertEqual(events[:2], ["docs", "app"])
        self.assertEqual(len(events), 3)
        self.assertFalse(events[2].exists())

    def test_failed_docs_stop_all_before_app_or_website_checks(self):
        def fail():
            raise subprocess.CalledProcessError(1, ["docs"])

        with patch.dict(entry, docs_checks=fail, app_checks=lambda args: self.fail("app should not run"),
                        website_checks=lambda output: self.fail("website should not run")), \
                patch.object(sys, "argv", ["check-maintenance.py", "all"]):
            self.assertEqual(main(), 1)

    def test_website_failure_returns_nonzero_and_cleans_temporary_site(self):
        outputs = []
        def fail(output):
            outputs.append(output)
            raise subprocess.CalledProcessError(1, ["npm", "test"])

        with patch.dict(entry, docs_checks=lambda: None, website_checks=fail), \
                patch.object(sys, "argv", ["check-maintenance.py", "website"]):
            self.assertEqual(main(), 1)
        self.assertEqual(len(outputs), 1)
        self.assertFalse(outputs[0].exists())


if __name__ == "__main__":
    unittest.main()
