#!/usr/bin/env python3
"""Run a test plan in CI and rerun the UI tests a test-runner restart cut short.

`-retry-tests-on-failure` runs a failed test once more. But when the test runner itself dies,
xcodebuild restarts it with the next test and leaves the interrupted one failed for good (runs
48947989968, 48981876322). This runs the UI tests without a result in a second pass. The job summary
names every test that needed another try.

Usage: TEST_PLAN=<plan> UDID=<simulator> ios/scripts/ci-run-tests.py, after ci-build-for-testing.sh.
Tests (stdlib only): python3 -m unittest discover -s ios/scripts
"""

import json
import os
import shutil
import subprocess
import sys

RESULTS = "ios-tests"
UNIT_TARGET = "BabyTabsTests"


def nodes(root, node_type):
    if root.get("nodeType") == node_type:
        yield root
    for child in root.get("children", []):
        yield from nodes(child, node_type)


def read_tests(report):
    """Every test case in an xcresult test report, in order, as (id, is_ui, state).

    state: "passed", "retried" (passed on the retry), "interrupted" (the runner died during it) or
    "failed". id is what -only-testing and -skip-testing take.
    """
    tests = []
    root = {"children": report["testNodes"]}
    for bundle_type, is_ui in (("Unit test bundle", False), ("UI test bundle", True)):
        for bundle in nodes(root, bundle_type):
            for case in nodes(bundle, "Test Case"):
                # The URL has the target's name: test://com.apple.xcode/<project>/<target>/<class>/<test>
                test_id = case["nodeIdentifierURL"].split("/", 4)[4]
                tests.append((test_id, is_ui, state_of(case)))
    return tests


def state_of(case):
    runs = list(nodes(case, "Repetition"))
    if case["result"] != "Failed":
        return "retried" if any(run["result"] == "Failed" for run in runs) else "passed"
    # A test that fails is always run again, so one failed run means the runner died during it.
    last = runs[-1] if runs else case
    crashed = any(m["name"].startswith("Test crashed with") for m in nodes(last, "Failure Message"))
    return "interrupted" if len(runs) < 2 or crashed else "failed"


def second_pass_skips(tests):
    """What to skip when running interrupted UI tests again, or None if there are none.

    Skipping what finished, rather than picking what was interrupted, also runs the tests that
    never started because the runner kept dying.
    """
    if not any(is_ui and state == "interrupted" for _, is_ui, state in tests):
        return None
    return [UNIT_TARGET] + [test for test, is_ui, state in tests if is_ui and state != "interrupted"]


def is_rescued(first, second):
    """Whether every test passed in one of the passes."""
    passed = {test for test, _, state in first + second if state in ("passed", "retried")}
    return all(test in passed for test, _, _ in first)


def summary(plan, first, second):
    after = {test: state for test, _, state in second}
    lines = []
    for test, _, state in first:
        if state == "retried":
            lines.append("- `%s` failed, then passed on its retry" % test)
        elif state == "failed":
            lines.append("- `%s` **failed**" % test)
        elif state == "interrupted":
            again = {
                "passed": "passed when run again",
                "retried": "failed once, then passed when run again",
                None: "**was not run again**",
            }.get(after.get(test), "**did not pass when run again**")
            lines.append("- `%s` was interrupted by a test-runner restart; it %s" % (test, again))
    for test, _, state in second:
        if state != "passed" and test not in {t for t, _, _ in first}:
            lines.append("- `%s` only ran after a test-runner restart: %s" % (test, state))
    return "### Tests that needed another try (%s)\n\n%s\n" % (plan, "\n".join(lines) or "None.")


def run_pass(plan, udid, bundle, skips=()):
    """Run the plan. Return xcodebuild's exit code and its tests (none if it wrote no results)."""
    # Serial: a parallel clone's work makes the UI tests' app launch time out.
    code = subprocess.call(
        ["xcodebuild", "test-without-building", "-project", "ios/BabyTabs.xcodeproj", "-scheme", "BabyTabs",
         "-testPlan", plan, "-destination", "platform=iOS Simulator,id=" + udid,
         "-parallel-testing-enabled", "NO", "-retry-tests-on-failure", "-test-iterations", "2",
         "-resultBundlePath", bundle] + ["-skip-testing:" + test for test in skips])
    report = subprocess.run(
        ["xcrun", "xcresulttool", "get", "test-results", "tests", "--path", bundle], stdout=subprocess.PIPE)
    return code, read_tests(json.loads(report.stdout)) if report.returncode == 0 else []


def main():
    plan, udid = os.environ["TEST_PLAN"], os.environ["UDID"]
    shutil.rmtree(RESULTS, ignore_errors=True)
    code, first = run_pass(plan, udid, RESULTS + "/tests.xcresult")
    second = []
    skips = second_pass_skips(first) if code else None
    if skips is not None:
        print("::warning::The test runner restarted; running the UI tests it cut short again.", flush=True)
        code, second = run_pass(plan, udid, RESULTS + "/interrupted.xcresult", skips)
        if code == 0 and not is_rescued(first, second):
            code = 1
    text = summary(plan, first, second)
    print(text, flush=True)
    if os.environ.get("GITHUB_STEP_SUMMARY"):
        with open(os.environ["GITHUB_STEP_SUMMARY"], "a") as f:
            f.write(text)
    return code


if __name__ == "__main__":
    sys.exit(main())
