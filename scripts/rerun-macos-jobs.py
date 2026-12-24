#!/usr/bin/env python3
"""Rerun macOS jobs that GitHub cancelled because it had no runner for them.

GitHub cancels such a job after about 15 minutes with zero steps and the annotation in
NOT_ACQUIRED. .github/workflows/rerun-macos-jobs.yml starts this when a CI run ends red. It then
sweeps all recent runs until none is waiting for a rerun or for a runner, because a rerun may not
trigger that workflow again. Nothing is stored: the run attempt number says how many reruns there
have been. See docs/architecture.md § CI and release.

Needs `gh` with GH_TOKEN (actions: write, checks: read, pull-requests: read) and GITHUB_REPOSITORY.
Stdlib only; the tests run under stock macOS /usr/bin/python3 (3.9).
"""

import collections
import datetime
import json
import os
import subprocess
import sys
import time
import urllib.parse

THIS_WORKFLOW = "rerun-macos-jobs.yml"
WORKFLOWS = ("ci.yml", "ios-full.yml")
MACOS_LABEL = "xcode-27"
NOT_ACQUIRED = "The job was not acquired by Runner"
# Minutes to wait after attempt 1, 2, ... before rerunning. The length is the rerun limit.
PAUSES = (5, 10, 20, 40, 80)
# Five reruns with their pauses and 15-minute waits fit in half a day.
LOOKBACK = datetime.timedelta(days=2)
# Longest sleep between sweeps. Not above the first pause, or a run that turns red meanwhile is rerun
# late. A sweep costs up to three requests per red run, and GITHUB_TOKEN gets 1000 an hour.
POLL = datetime.timedelta(minutes=5)
# Ends before the workflow's timeout-minutes. Five reruns took under 5 hours at the slowest seen.
BUDGET = datetime.timedelta(minutes=345)
# Sweeps in a row that may fail before giving up, when no run is known to be waiting: an hour.
MAX_FAILED_SWEEPS = 12

# action: "rerun", "wait" (for the pause), "watch" (for a runner), "stop" or "skip".
Decision = collections.namedtuple("Decision", "action detail job due")
Decision.__new__.__defaults__ = (None, None)


def gh_api(path, method="GET"):
    try:
        result = subprocess.run(
            ["gh", "api", "--method", method, path],
            stdout=subprocess.PIPE, stderr=subprocess.PIPE, universal_newlines=True, timeout=60,
        )
    except subprocess.TimeoutExpired:
        raise RuntimeError("%s %s: no answer in 60 s" % (method, path))
    if result.returncode != 0:
        raise RuntimeError("%s %s: %s" % (method, path, result.stderr.strip()))
    return json.loads(result.stdout) if result.stdout.strip() else None


def parse_time(value):
    return datetime.datetime.strptime(value, "%Y-%m-%dT%H:%M:%SZ").replace(tzinfo=datetime.timezone.utc)


def branch_of(run):
    return (run["head_repository"] or {}).get("full_name"), run["head_branch"]


def is_superseded(run, runs):
    """The newer run tests the newer commit. Rerunning an old PR run would even cancel it."""
    return any(r["run_number"] > run["run_number"] and branch_of(r) == branch_of(run) for r in runs)


def is_head_of_open_pr(repo, run, api):
    # run["pull_requests"] is empty for closed PRs and forks, so look the PR up by branch.
    if not run["head_repository"]:
        return False
    head = "%s:%s" % (run["head_repository"]["owner"]["login"], run["head_branch"])
    pulls = api("repos/%s/pulls?state=open&head=%s" % (repo, urllib.parse.quote(head, safe="")))
    return any(pull["head"]["sha"] == run["head_sha"] for pull in pulls)


def is_outdated(repo, run, api):
    if run["event"] == "pull_request":
        return not is_head_of_open_pr(repo, run, api)
    # matching-refs, because a deleted branch gives [] and not a 404.
    ref = "heads/" + run["head_branch"]
    refs = api("repos/%s/git/matching-refs/%s" % (repo, urllib.parse.quote(ref)))
    shas = [r["object"]["sha"] for r in refs if r["ref"] == "refs/" + ref]
    if run["event"] == "push":
        # main may have moved on without a newer run, by a push that can't affect the UI. This run
        # is then still the newest test of what main has.
        return not shas
    return run["head_sha"] not in shas


def was_never_acquired(repo, job, api):
    if job["conclusion"] != "cancelled" or job["steps"] or MACOS_LABEL not in job["labels"]:
        return False
    # Superseded and hand-cancelled jobs can have zero steps too; only the annotation differs.
    annotations = api("repos/%s/check-runs/%d/annotations" % (repo, job["id"]))
    return any(NOT_ACQUIRED in (a["message"] or "") for a in annotations)


def decide(repo, run, runs, now, api):
    active = run["status"] != "completed"
    if not active and run["conclusion"] not in ("cancelled", "failure"):
        return Decision("skip", "not red")
    if is_superseded(run, runs):
        return Decision("skip", "superseded by a newer run")

    attempt = run["run_attempt"]
    jobs = api("repos/%s/actions/runs/%d/jobs?filter=latest&per_page=100" % (repo, run["id"]))["jobs"]
    if active:
        if any(MACOS_LABEL in j["labels"] and j["steps"] for j in jobs):
            return Decision("skip", "got a runner")
        return Decision("watch", "attempt %d is waiting for a runner" % attempt)
    unfinished = [j for j in jobs if j["conclusion"] not in ("success", "skipped", "neutral")]
    if not unfinished or not all(was_never_acquired(repo, j, api) for j in unfinished):
        return Decision("skip", "a job failed, timed out or was cancelled for another reason")
    if is_outdated(repo, run, api):
        return Decision("skip", "the PR is closed, or the branch is gone or has a newer commit")

    if attempt > len(PAUSES):
        return Decision("stop", "no runner after %d reruns; rerun it by hand" % (attempt - 1))
    due = max(parse_time(j["completed_at"]) for j in unfinished) + datetime.timedelta(minutes=PAUSES[attempt - 1])
    if now < due:
        return Decision("wait", "rerun %d of %d is due at %s UTC" % (attempt, len(PAUSES), due.strftime("%H:%M")), due=due)
    # Each run has one macOS job.
    return Decision("rerun", "rerun %d of %d" % (attempt, len(PAUSES)), job=unfinished[0])


def sweep(repo, now, api, rerun_attempts):
    """Handle every recent run. Return (summary lines, error messages, when to look at waiting runs again).

    rerun_attempts holds the (run id, attempt) pairs this process has rerun; the sweep adds to it.
    """
    lines, errors, wakes = [], [], []
    since = (now - LOOKBACK).strftime("%Y-%m-%dT%H:%M:%SZ")
    for workflow in WORKFLOWS:
        try:
            # Newest first, so a busy period drops the oldest runs, never the superseding ones.
            runs = api(
                "repos/%s/actions/workflows/%s/runs?per_page=100&created=%s"
                % (repo, workflow, urllib.parse.quote(">=" + since))
            )["workflow_runs"]
        except RuntimeError as error:
            errors.append(str(error))
            continue
        for run in runs:
            key = (run["id"], run["run_attempt"])
            if key in rerun_attempts and run["status"] == "completed":
                # GitHub's list doesn't show the rerun yet.
                wakes.append(now + POLL)
                continue
            try:
                action, detail, job, due = decide(repo, run, runs, now, api)
                if action == "rerun":
                    api("repos/%s/actions/jobs/%d/rerun" % (repo, job["id"]), method="POST")
                    rerun_attempts.add(key)
            except RuntimeError as error:
                errors.append(str(error))
                continue
            if action in ("rerun", "wait", "watch"):
                wakes.append(due or now + POLL)
            if action != "skip":
                # No branch or workflow name: PR authors choose them and this is rendered Markdown.
                lines.append("- **%s** [%s #%d](%s): %s" % (action, workflow, run["run_number"], run["html_url"], detail))
    return lines, errors, wakes


def is_switched_off(repo, api):
    # Disabling a workflow doesn't stop a job that is already running, so the job has to look.
    return api("repos/%s/actions/workflows/%s" % (repo, THIS_WORKFLOW))["state"] != "active"


def watch(repo, api, clock, sleep, report):
    """Sweep until no run is waiting for a rerun or for a runner. Return the last sweep's errors."""
    deadline = clock() + BUDGET
    reported, rerun_attempts, failed_sweeps = set(), set(), 0
    while True:
        now = clock()
        try:
            if is_switched_off(repo, api):
                report("Stopped: this workflow is disabled.")
                return []
            lines, errors, wakes = sweep(repo, now, api, rerun_attempts)
        except RuntimeError as error:
            lines, errors, wakes = [], [str(error)], []
        for line in lines:
            if line not in reported:
                reported.add(line)
                report(line)
        for error in errors:
            print("::warning::%s" % error.replace("\n", " "), flush=True)

        failed_sweeps = failed_sweeps + 1 if errors else 0
        if not wakes and (not errors or failed_sweeps >= MAX_FAILED_SWEEPS):
            if not reported:
                report("Nothing to rerun.")
            return errors
        wake = min(wakes + [now + POLL])
        if wake >= deadline:
            report("Out of time; the next start of this workflow continues.")
            return errors
        sleep((wake - now).total_seconds())


def main():
    def report(line):
        print(line, flush=True)
        if os.environ.get("GITHUB_STEP_SUMMARY"):
            with open(os.environ["GITHUB_STEP_SUMMARY"], "a") as f:
                f.write(line + "\n")

    report("### macOS jobs without a runner\n")
    errors = watch(
        os.environ["GITHUB_REPOSITORY"], gh_api,
        lambda: datetime.datetime.now(datetime.timezone.utc), time.sleep, report,
    )
    for error in errors:
        print("::error::%s" % error.replace("\n", " "))
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
