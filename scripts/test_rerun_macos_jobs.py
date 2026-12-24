"""Tests for rerun-macos-jobs.py. Run: /usr/bin/python3 -m unittest discover -s scripts -v

fixtures/rerun_macos_jobs.json holds real GitHub API responses for this repo's runs, trimmed to the
fields the script reads. GitHub does not keep past PR state, so the tests supply the open PRs.
"""

import contextlib
import copy
import datetime
import importlib.util
import io
import json
import os
import re
import tempfile
import unittest
from unittest import mock

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = "waldemarsson/babytabs"

spec = importlib.util.spec_from_file_location("rerun_macos_jobs", os.path.join(HERE, "rerun-macos-jobs.py"))
rerun = importlib.util.module_from_spec(spec)
spec.loader.exec_module(rerun)

with open(os.path.join(HERE, "fixtures", "rerun_macos_jobs.json")) as f:
    RECORDED = json.load(f)


class FakeGitHub:
    """Answers the script's API calls from recorded cases and logs every write."""

    def __init__(self, *names, open_prs=None):
        self.cases = [copy.deepcopy(RECORDED[name]) for name in names]
        # By default every recorded PR run is the head of an open PR.
        self.open_prs = open_prs if open_prs is not None else {
            c["run"]["head_branch"]: c["run"]["head_sha"] for c in self.cases if c["run"]["event"] == "pull_request"
        }
        self.branches = {}
        self.workflow_state = "active"
        self.posts = []

    def __call__(self, path, method="GET"):
        if method == "POST":
            self.posts.append(path)
            return None
        match = re.match(r"repos/%s/actions/workflows/([a-z-]+\.yml)/runs\?" % REPO, path)
        if match:
            workflow = ".github/workflows/" + match.group(1)
            return {"workflow_runs": [c["run"] for c in self.cases if c["run"]["path"] == workflow]}
        if path == "repos/%s/actions/workflows/rerun-macos-jobs.yml" % REPO:
            return {"state": self.workflow_state}
        match = re.match(r"repos/%s/actions/runs/(\d+)/jobs\?filter=latest" % REPO, path)
        if match:
            return {"jobs": next(c["jobs"] for c in self.cases if c["run"]["id"] == int(match.group(1)))}
        match = re.match(r"repos/%s/check-runs/(\d+)/annotations$" % REPO, path)
        if match:
            return next(c["annotations"][match.group(1)] for c in self.cases if match.group(1) in c["annotations"])
        match = re.match(r"repos/%s/pulls\?state=open&head=waldemarsson%%3A(.+)$" % REPO, path)
        if match:
            sha = self.open_prs.get(match.group(1).replace("%2F", "/"))
            return [{"head": {"sha": sha}}] if sha else []
        match = re.match(r"repos/%s/git/matching-refs/heads/(.+)$" % REPO, path)
        if match:
            return [
                {"ref": "refs/heads/" + branch, "object": {"sha": sha}}
                for branch, sha in self.branches.items() if branch.startswith(match.group(1))
            ]
        raise AssertionError("unexpected API call: %s %s" % (method, path))


def finished_at(case):
    return max(rerun.parse_time(job["completed_at"]) for job in case["jobs"])


def sweep(github, minutes_later=24 * 60):
    now = max(finished_at(c) for c in github.cases) + datetime.timedelta(minutes=minutes_later)
    lines, errors, _ = rerun.sweep(REPO, now, github, set())
    return lines, errors


def full_run(event):
    """A never-acquired full-tier run. ios-full.yml has none recorded yet, so this edits a PR run."""
    github = FakeGitHub("never_acquired_1", open_prs={})
    github.cases[0]["run"].update(path=".github/workflows/ios-full.yml", event=event, head_branch="main")
    return github


class Simulation(FakeGitHub):
    """FakeGitHub with a clock. A rerun waits 15 minutes and then ends as `outcomes` says next."""

    def __init__(self, *names, outcomes=(), **kwargs):
        super().__init__(*names, **kwargs)
        self.outcomes = list(outcomes)
        self.start = self.now = min(finished_at(c) for c in self.cases)
        self.events = []
        self.reruns = []
        self.report = []

    def at(self, minutes, action):
        """Call action this many minutes after the first cancellation."""
        self.events.append((self.start + datetime.timedelta(minutes=minutes), action))

    def sleep(self, seconds):
        assert seconds > 0, seconds
        wake = self.now + datetime.timedelta(seconds=seconds)
        while True:
            due = [e for e in self.events if e[0] <= wake]
            if not due:
                break
            event = min(due, key=lambda e: e[0])
            self.events.remove(event)
            self.now = max(self.now, event[0])
            event[1]()
        self.now = wake

    def minutes(self):
        return (self.now - self.start).total_seconds() / 60

    def __call__(self, path, method="GET"):
        if method == "POST":
            job_id = int(re.match(r"repos/%s/actions/jobs/(\d+)/rerun$" % REPO, path).group(1))
            case = next(c for c in self.cases if any(j["id"] == job_id for j in c["jobs"]))
            assert case["run"]["status"] == "completed", "GitHub refuses to rerun a running run"
            self.reruns.append((case["run"]["run_number"], case["run"]["run_attempt"], self.minutes()))
            self.start_attempt(case, job_id)
        return super().__call__(path, method)

    def start_attempt(self, case, job_id):
        run = case["run"]
        run.update(status="queued", conclusion=None, run_attempt=run["run_attempt"] + 1)
        job = next(j for j in case["jobs"] if j["id"] == job_id)
        job.update(id=job_id + 1, conclusion=None, completed_at=None)
        outcome = self.outcomes.pop(0) if self.outcomes else "never acquired"

        def finish():
            if outcome == "got a runner":
                run["status"] = "in_progress"
                job["steps"] = [{"name": "Set up job", "conclusion": None}]
                return
            run.update(status="completed", conclusion="failure")
            job.update(conclusion="cancelled", completed_at=self.now.strftime("%Y-%m-%dT%H:%M:%SZ"))
            case["annotations"][str(job["id"])] = [{"message": rerun.NOT_ACQUIRED + " of type hosted"}]

        self.events.append((self.now + datetime.timedelta(minutes=15), finish))

    def watch(self, api=None):
        with contextlib.redirect_stdout(io.StringIO()):
            return rerun.watch(REPO, api or self, lambda: self.now, self.sleep, self.report.append)

    def attempts(self):
        return [attempt for _, attempt, _ in self.reruns]


class NeverAcquired(unittest.TestCase):
    def test_reruns_only_the_job_without_a_runner(self):
        for name, job_id in (
            ("never_acquired_1", 158626763430),
            ("never_acquired_2", 158637840721),
            ("never_acquired_other_pr", 158448613591),
        ):
            with self.subTest(name):
                github = FakeGitHub(name)
                lines, errors = sweep(github)
                self.assertEqual(github.posts, ["repos/%s/actions/jobs/%d/rerun" % (REPO, job_id)])
                self.assertEqual((len(lines), errors), (1, []))

    def test_pauses_grow_and_the_fifth_rerun_is_the_last(self):
        for attempt, pause in enumerate((5, 10, 20, 40, 80), start=1):
            with self.subTest(attempt=attempt):
                github = FakeGitHub("never_acquired_1")
                github.cases[0]["run"]["run_attempt"] = attempt
                lines, _ = sweep(github, minutes_later=pause - 1)
                self.assertEqual(github.posts, [])
                self.assertIn("rerun %d of 5 is due at" % attempt, lines[0])
                sweep(github, minutes_later=pause)
                self.assertEqual(len(github.posts), 1)

        github = FakeGitHub("never_acquired_1")
        github.cases[0]["run"]["run_attempt"] = 6
        lines, _ = sweep(github)
        self.assertEqual(github.posts, [])
        self.assertIn("**stop**", lines[0])
        self.assertIn("no runner after 5 reruns", lines[0])

    def test_full_run_on_main_even_after_a_push_that_started_no_run(self):
        github = full_run("push")
        github.branches = {"main": "f" * 40}
        sweep(github)
        self.assertEqual(len(github.posts), 1)

    def test_full_run_started_by_hand(self):
        github = full_run("workflow_dispatch")
        github.branches = {"main": github.cases[0]["run"]["head_sha"]}
        sweep(github)
        self.assertEqual(len(github.posts), 1)


class NeverRerun(unittest.TestCase):
    def assert_ignored(self, github):
        self.assertEqual(sweep(github), ([], []))
        self.assertEqual(github.posts, [])

    def test_recorded_runs_that_are_red_for_another_reason(self):
        # Each on its own, so only its jobs and annotations can give it away.
        for name in ("job_timeout", "test_failure", "superseded_waiting", "superseded_running", "cancelled_by_hand"):
            with self.subTest(name):
                self.assert_ignored(FakeGitHub(name))

    def test_never_acquired_run_with_a_newer_run_on_the_branch(self):
        github = FakeGitHub("never_acquired_1", "never_acquired_1")
        github.cases[0]["run"].update(id=1, run_number=github.cases[1]["run"]["run_number"] + 1, status="queued")
        sweep(github)
        self.assertEqual(github.posts, [])
        # The newer run is what stops it.
        del github.cases[0]
        sweep(github)
        self.assertEqual(len(github.posts), 1)

    def test_newer_run_on_another_branch_does_not_count(self):
        github = FakeGitHub("never_acquired_1", "never_acquired_other_pr")
        self.assertNotEqual(*(c["run"]["run_number"] for c in github.cases))
        sweep(github)
        self.assertEqual(len(github.posts), 2)

    def test_closed_pr(self):
        self.assert_ignored(FakeGitHub("never_acquired_1", open_prs={}))

    def test_pr_with_a_newer_commit(self):
        branch = RECORDED["never_acquired_1"]["run"]["head_branch"]
        self.assert_ignored(FakeGitHub("never_acquired_1", open_prs={branch: "f" * 40}))

    def test_full_run_by_hand_on_a_moved_or_deleted_branch(self):
        for branches in ({"main": "f" * 40}, {}):
            with self.subTest(branches):
                github = full_run("workflow_dispatch")
                # Another branch at the commit doesn't count.
                github.branches = {**branches, "main-2": github.cases[0]["run"]["head_sha"]}
                self.assert_ignored(github)

    def test_push_run_on_a_deleted_branch(self):
        self.assert_ignored(full_run("push"))

    def test_another_job_in_the_run_failed(self):
        github = FakeGitHub("never_acquired_1")
        github.cases[0]["jobs"][0]["conclusion"] = "failure"
        self.assert_ignored(github)

    def test_job_that_ran_steps_or_is_not_macos(self):
        for change in ({"steps": [{"name": "Set up job", "conclusion": "cancelled"}]}, {"labels": ["ubuntu-latest"]}):
            with self.subTest(change):
                github = FakeGitHub("never_acquired_1")
                github.cases[0]["jobs"][1].update(change)
                self.assert_ignored(github)

    def test_green_run(self):
        github = FakeGitHub("never_acquired_1")
        github.cases[0]["run"]["conclusion"] = "success"
        self.assert_ignored(github)


class Watch(unittest.TestCase):
    """The whole loop, with a fake clock."""

    def test_five_reruns_with_growing_pauses_from_one_start(self):
        github = Simulation("never_acquired_1")
        self.assertEqual(github.watch(), [])
        # Minutes since the first cancellation: each pause, plus 15 minutes per attempt.
        self.assertEqual(github.reruns, [(247, 1, 5), (247, 2, 30), (247, 3, 65), (247, 4, 120), (247, 5, 215)])
        self.assertIn("no runner after 5 reruns", github.report[-1])
        self.assertLessEqual(github.minutes(), 235)

    def test_ends_once_a_rerun_gets_a_runner(self):
        github = Simulation("never_acquired_1", outcomes=["never acquired", "got a runner"])
        github.watch()
        self.assertEqual(github.attempts(), [1, 2])
        self.assertLessEqual(github.minutes(), 50)

    def test_the_timer_firing_at_any_moment_never_repeats_a_rerun(self):
        # The workflow's concurrency group holds the second start back. This is without its help.
        github = Simulation("never_acquired_1")

        def timer():
            rerun.sweep(REPO, github.now, github, set())

        for minute in range(1, 240):
            github.at(minute, timer)
        github.watch()
        self.assertEqual(github.attempts(), [1, 2, 3, 4, 5])

    def test_a_start_that_waited_for_the_loop_finds_nothing_to_do(self):
        github = Simulation("never_acquired_1")
        github.watch()
        ended = github.now
        github.watch()
        self.assertEqual(github.attempts(), [1, 2, 3, 4, 5])
        self.assertEqual(github.now, ended)

    def test_takes_on_a_run_that_turns_red_during_a_wait(self):
        github = Simulation("never_acquired_1", "never_acquired_other_pr", outcomes=["never acquired"] * 2 + ["got a runner"] * 2)
        late = github.cases[1]
        # never_acquired_other_pr is the older recording; make it miss its runner at minute 32.
        github.start = github.now = finished_at(github.cases[0])
        late["run"].update(status="queued", conclusion=None)

        def miss():
            late["run"].update(status="completed", conclusion="failure")
            late["jobs"][1]["completed_at"] = github.now.strftime("%Y-%m-%dT%H:%M:%SZ")

        github.at(32, miss)
        github.watch()
        self.assertEqual([r for r in github.reruns if r[0] == 246], [(246, 1, 37)])

    def test_rechecks_the_run_after_the_pause(self):
        branch = RECORDED["never_acquired_1"]["run"]["head_branch"]

        def supersede(github):
            newer = copy.deepcopy(github.cases[0])
            newer["run"].update(id=1, run_number=248, conclusion="success")
            github.cases.insert(0, newer)

        for name, change in (
            ("closed PR", lambda github: github.open_prs.clear()),
            ("newer commit", lambda github: github.open_prs.update({branch: "f" * 40})),
            ("superseded", supersede),
        ):
            with self.subTest(name):
                github = Simulation("never_acquired_1")
                github.at(22, lambda: change(github))  # In the pause before the second rerun.
                self.assertEqual(github.watch(), [])
                self.assertEqual(github.attempts(), [1])

    def test_disabling_the_workflow_ends_a_wait(self):
        github = Simulation("never_acquired_1")
        github.at(22, lambda: setattr(github, "workflow_state", "disabled_manually"))
        self.assertEqual(github.watch(), [])
        self.assertEqual(github.attempts(), [1])
        self.assertIn("disabled", github.report[-1])
        self.assertLessEqual(github.minutes(), 30)

    def test_a_run_list_that_lags_behind_the_rerun(self):
        github = Simulation("never_acquired_1", outcomes=["got a runner"])
        before = copy.deepcopy(github.cases[0]["run"])

        def lagging(path, method="GET"):
            if "/workflows/ci.yml/runs" in path and github.minutes() < 12:
                return {"workflow_runs": [before]}
            return github(path, method)

        github.watch(lagging)
        self.assertEqual(github.attempts(), [1])
        self.assertGreaterEqual(github.minutes(), 20)

    def test_an_outage_during_a_wait(self):
        def broken_between(github, start, end):
            def api(path, method="GET"):
                if start <= github.minutes() < end:
                    raise RuntimeError("HTTP 502")
                return github(path, method)
            return api

        github = Simulation("never_acquired_1", outcomes=["got a runner"])
        self.assertEqual(github.watch(broken_between(github, 3, 33)), [])
        self.assertEqual(github.attempts(), [1])

        github = Simulation("never_acquired_1")
        self.assertEqual(github.watch(broken_between(github, 0, 10000)), ["HTTP 502"])
        self.assertLessEqual(github.minutes(), 60)

    def test_ends_before_the_job_limit(self):
        github = Simulation("never_acquired_1")
        github.cases[0]["run"].update(status="queued", conclusion=None)
        github.cases[0]["jobs"][1].update(conclusion=None)
        self.assertEqual(github.watch(), [])
        self.assertLess(github.minutes(), 345)
        self.assertIn("Out of time", github.report[-1])


class Workflow(unittest.TestCase):
    def test_is_triggered_by_the_workflows_the_script_handles(self):
        def read(name):
            with open(os.path.join(HERE, "..", ".github", "workflows", name)) as f:
                return f.read()

        names = [re.search(r"^name: (.+)$", read(name), re.M).group(1) for name in rerun.WORKFLOWS]
        text = read(rerun.THIS_WORKFLOW)
        self.assertEqual(json.loads(re.search(r"^    workflows: (\[.+\])$", text, re.M).group(1)), names)
        limit = int(re.search(r"timeout-minutes: (\d+)", text).group(1))
        self.assertLess(rerun.BUDGET, datetime.timedelta(minutes=limit))


class Main(unittest.TestCase):
    def run_main(self, github, api=None):
        class Clock(datetime.datetime):
            @classmethod
            def now(cls, tz=None):
                return github.now

        with tempfile.TemporaryDirectory() as tmp:
            path = os.path.join(tmp, "summary.md")
            env = {"GITHUB_REPOSITORY": REPO, "GITHUB_STEP_SUMMARY": path}
            out = io.StringIO()
            with mock.patch.dict(os.environ, env), mock.patch.object(rerun, "gh_api", api or github), \
                    mock.patch.object(rerun.time, "sleep", github.sleep), \
                    mock.patch.object(rerun.datetime, "datetime", Clock), contextlib.redirect_stdout(out):
                code = rerun.main()
            with open(path) as f:
                return code, f.read(), out.getvalue()

    def test_reruns_and_giving_up_are_in_the_job_summary(self):
        code, summary, _ = self.run_main(Simulation("never_acquired_1"))
        self.assertEqual(code, 0)
        for attempt in range(1, 6):
            self.assertEqual(summary.count("): rerun %d of 5\n" % attempt), 1)
        self.assertIn("no runner after 5 reruns; rerun it by hand", summary)
        self.assertIn("actions/runs/51345282567", summary)

    def test_an_api_error_fails_the_job_but_not_the_other_reruns(self):
        github = Simulation("never_acquired_1", "never_acquired_other_pr", outcomes=["got a runner"])

        def flaky(path, method="GET"):
            if "/actions/runs/51345282567/jobs" in path:
                raise RuntimeError("HTTP 502")
            return github(path, method)

        code, summary, out = self.run_main(github, flaky)
        self.assertEqual(code, 1)
        self.assertIn("::error::HTTP 502", out)
        self.assertIn("**rerun**", summary)
        self.assertEqual(github.posts, ["repos/%s/actions/jobs/158448613591/rerun" % REPO])


if __name__ == "__main__":
    unittest.main()
