"""Tests for ci-run-tests.py. Run: python3 -m unittest discover -s ios/scripts

fixtures/test_reports.json holds real `xcresulttool get test-results tests` reports, trimmed to the
fields the script reads and to one unit test: CI runs 48947989968 (runner restart) and 51288982445
(unit test failure), and both passes of a local run with a UI test that failed once and one that
killed the test runner once.
"""

import contextlib
import copy
import importlib.util
import io
import json
import os
import tempfile
import unittest
from unittest import mock

HERE = os.path.dirname(os.path.abspath(__file__))

spec = importlib.util.spec_from_file_location("ci_run_tests", os.path.join(HERE, "ci-run-tests.py"))
ci = importlib.util.module_from_spec(spec)
spec.loader.exec_module(ci)

with open(os.path.join(HERE, "fixtures", "test_reports.json")) as f:
    REPORTS = json.load(f)

KILLER = "BabyTabsUITests/ThrowawayUITests/testKillsTheRunnerOnce"
FLAKY = "BabyTabsUITests/ThrowawayUITests/testFailsOnce"
CHARTS = "BabyTabsUITests/ChartsAndDevelopmentUITests/testWeightEditDeleteHistoryTabsAndLeapMark"


def case(report, test):
    return next(c for c in ci.nodes({"children": report["testNodes"]}, "Test Case")
                if c["nodeIdentifierURL"].endswith("/" + test))


class RunTests(unittest.TestCase):
    def run_main(self, *passes):
        """Run main() with one (exit code, report) per expected pass. Return (exit code, summary, commands)."""
        commands = []

        def call(command):
            commands.append(command)
            return passes[len(commands) - 1][0]

        def xcresulttool(command, stdout):
            report = passes[len(commands) - 1][1]
            return mock.Mock(returncode=0 if report else 1, stdout=json.dumps(report))

        with tempfile.TemporaryDirectory() as tmp:
            path = os.path.join(tmp, "summary.md")
            env = {"TEST_PLAN": "BabyTabsCI", "UDID": "SIM", "GITHUB_STEP_SUMMARY": path}
            with mock.patch.dict(os.environ, env), mock.patch.object(ci.shutil, "rmtree"), \
                    mock.patch.object(ci.subprocess, "call", call), \
                    mock.patch.object(ci.subprocess, "run", xcresulttool), \
                    contextlib.redirect_stdout(io.StringIO()):
                code = ci.main()
            with open(path) as f:
                summary = f.read()
        self.assertEqual(len(commands), len(passes))
        return code, summary, commands

    def test_interrupted_test_runs_again_and_the_run_is_green(self):
        code, summary, commands = self.run_main(
            (65, REPORTS["restart_first_pass"]), (0, REPORTS["restart_second_pass"]))
        self.assertEqual(code, 0)
        self.assertIn("`%s` was interrupted by a test-runner restart; it passed when run again" % KILLER, summary)
        self.assertIn("`%s` failed, then passed on its retry" % FLAKY, summary)
        skipped = [a for a in commands[1] if a.startswith("-skip-testing:")]
        self.assertIn("-skip-testing:BabyTabsTests", skipped)
        self.assertIn("-skip-testing:" + FLAKY, skipped)
        self.assertNotIn("-skip-testing:" + KILLER, skipped)

    def test_the_recorded_ci_restart_gets_a_second_pass(self):
        tests = ci.read_tests(REPORTS["restart_ci"])
        self.assertEqual([t for t, _, state in tests if state == "interrupted"], [CHARTS])
        skips = ci.second_pass_skips(tests)
        self.assertEqual(len(skips), 1 + 7)  # the unit tests and the seven UI tests that finished
        self.assertNotIn(CHARTS, skips)

    def test_interrupted_twice_is_red(self):
        report = copy.deepcopy(REPORTS["restart_first_pass"])
        code, summary, _ = self.run_main((65, report), (65, report))
        self.assertEqual(code, 65)
        self.assertIn("`%s` was interrupted by a test-runner restart; it **did not pass when run again**" % KILLER, summary)

    def test_a_second_pass_that_skips_the_test_is_red(self):
        report = copy.deepcopy(REPORTS["restart_second_pass"])
        case(report, KILLER)["nodeIdentifierURL"] += "Renamed"
        code, summary, _ = self.run_main((65, REPORTS["restart_first_pass"]), (0, report))
        self.assertEqual(code, 1)
        self.assertIn("**was not run again**", summary)

    def test_interrupted_during_the_retry_runs_again(self):
        report = copy.deepcopy(REPORTS["restart_first_pass"])
        flaky = case(report, FLAKY)
        flaky["result"] = flaky["children"][1]["result"] = "Failed"
        flaky["children"][1]["children"] = copy.deepcopy(case(report, KILLER)["children"])
        self.assertNotIn(FLAKY, ci.second_pass_skips(ci.read_tests(report)))

    def test_a_double_failure_is_red_even_when_the_interrupted_test_passes(self):
        report = copy.deepcopy(REPORTS["restart_first_pass"])
        flaky = case(report, FLAKY)
        flaky["result"] = flaky["children"][1]["result"] = "Failed"
        code, summary, commands = self.run_main((65, report), (0, REPORTS["restart_second_pass"]))
        self.assertEqual(code, 1)
        self.assertIn("`%s` **failed**" % FLAKY, summary)
        self.assertIn("-skip-testing:" + FLAKY, commands[1])

    def test_unit_test_failure_is_red_without_a_second_pass(self):
        code, summary, _ = self.run_main((65, REPORTS["unit_failure_ci"]))
        self.assertEqual(code, 65)
        self.assertIn("audioFlowsOnlyAfterATriggerOrOnListenNow()` **failed**", summary)

    def test_no_results_keeps_the_exit_code(self):
        self.assertEqual(self.run_main((64, None))[0], 64)

    def test_green_run(self):
        code, summary, _ = self.run_main((0, REPORTS["restart_second_pass"]))
        self.assertEqual(code, 0)
        self.assertIn("None.", summary)


if __name__ == "__main__":
    unittest.main()
