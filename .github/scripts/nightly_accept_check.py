#!/usr/bin/env python3
"""The Nightly Sim's `tested_run` gate (hunterdurbin/godzilla-sim-issue-tracker#149).

Accepting a traced red night moves the sim-nightly tag to the head that red
run swept, never further: commits past it were never compared. The operator
names the red run by id; this prints that run's head sha when the run really
swept a range ending there, else exits 1 with the reason on stderr.

Usage (in a checkout with history, as git resolves the shas):
    nightly_accept_check.py <tested_run> <run.json> <jobs.json> <main> <tag> <default_branch>
  run.json   GET repos/{repo}/actions/runs/<tested_run>
  jobs.json  GET repos/{repo}/actions/runs/<tested_run>/jobs?per_page=100, every
             page: a list of them (`gh api --paginate --slurp`), or the one object
  main       the default-branch head this accept runs on
  tag        the current sim-nightly commit ('' = no tag)
  default_branch  its name (main)

Accepted only when all hold:
  - it is a completed run of .github/workflows/nightly-sim.yml that failed;
  - every sweep job is there: "changed" is split into jobs named
    "Sweep (changed k/N)" (a run from before that has one "Sweep (changed)"),
    and a split sweep has all its N parts, the jobs listing is whole, and in
    the "Coverage (changed)" job of a split run the step "Every planned pair has
    a result" succeeded and the step that judges the coverage ran to its end
    (a red verdict is fine);
  - every sweep leg (a job named "Sweep (...)") ran its sim to the end: the
    job ended success or failure AND its "Sim diff (KAIJU + HARD)" step did
    too. A leg that failed before that step (checkout, apt-get, import)
    compared nothing, and one cancelled or timed out mid-sim compared only
    part of the range. When the whole matrix is skipped the API lists one
    job, "Sweep (${{ matrix.leg }})", skipped: no leg ran. A sim that ran
    and failed is fine; tracing explains it;
  - it ran on the default branch, and its head_sha is on it (an ancestor
    of, or equal to, main) and strictly descends from the tag (or there is
    no tag).
The run's head_sha is the head it swept because the plan job checks out
github.sha. Games per pair is not checked (the API does not expose dispatch
inputs): a reduced-games sweep is the operator's call.
"""
import json
import re
import subprocess
import sys

USAGE = ("usage: nightly_accept_check.py <tested_run> <run.json> <jobs.json> <main> <tag>"
         " <default_branch>")

WORKFLOW = ".github/workflows/nightly-sim.yml"
# A job or step that ran to its end (a timed-out one was stopped partway).
FINISHED = {"success", "failure"}
# The sweep job's step that runs the sim (nightly-sim.yml; renaming it there
# needs this too).
SIM_STEP = "Sim diff (KAIJU + HARD)"
# The job that judges card coverage over all the parts of a split run, and its
# two steps (renaming them in nightly-sim.yml needs this too): the first fails
# when a job or a planned pair left no result, the second is the verdict.
COVERAGE_JOB = "Coverage (changed)"
RESULTS_STEP = "Every planned pair has a result"
JUDGE_STEP = "Judge the changed cards' coverage"
# A part of a split sweep: nightly_sim_plan.py's titles.
PART = re.compile(r"^Sweep \((.+) (\d+)/(\d+)\)$")


def step_state(job, name):
    """The conclusion of the job's step `name` ("missing" when not listed)."""
    return next((st.get("conclusion") for st in job.get("steps") or [] if st.get("name") == name),
                "missing")


def sim_finished(job):
    """Did this sweep leg run its sim step to the end?"""
    return job.get("conclusion") in FINISHED and step_state(job, SIM_STEP) in FINISHED


def merge_pages(jobs):
    """One listing from a list of the API's pages (one page is kept as it is)."""
    if not isinstance(jobs, list):
        return jobs
    return {"total_count": max((p.get("total_count", 0) for p in jobs), default=0),
            "jobs": [j for p in jobs for j in p.get("jobs", [])]}


def check_parts(jobs):
    """Raise ValueError unless every sweep job of the run is listed."""
    listed = jobs.get("jobs", [])
    if jobs.get("total_count", 0) > len(listed):
        raise ValueError("only %d of its %d jobs are listed" % (len(listed), jobs["total_count"]))
    names = [j.get("name", "") for j in listed]
    parts = {}
    for m in filter(None, map(PART.match, names)):
        parts.setdefault(m.group(1), {})[int(m.group(2))] = int(m.group(3))
    for leg, seen in parts.items():
        total = max(seen.values())
        for k in range(1, total + 1):
            if k not in seen:
                raise ValueError("Sweep (%s %d/%d) is missing: part of the range was not compared"
                                 % (leg, k, total))
    if "changed" not in parts:
        if "Sweep (changed)" not in names:
            raise ValueError("no changed sweep listed: the changed cards were not compared")
        return
    job = next((j for j in listed if j.get("name") == COVERAGE_JOB), None)
    if job is None or job.get("conclusion") not in FINISHED:
        raise ValueError("%s %s: the changed cards' coverage was not judged"
                         % (COVERAGE_JOB, job.get("conclusion") if job else "missing"))
    state = step_state(job, RESULTS_STEP)
    if state != "success":
        raise ValueError("%s, step %r %s: a job or pair left no result, so part of the range was"
                         " not compared" % (COVERAGE_JOB, RESULTS_STEP, state))
    state = step_state(job, JUDGE_STEP)
    if state not in FINISHED:
        raise ValueError("%s, step %r %s: the changed cards' coverage was not judged"
                         % (COVERAGE_JOB, JUDGE_STEP, state))


def is_ancestor(a, b):
    """Is commit a an ancestor of (or equal to) b? False when git can't tell."""
    return subprocess.run(["git", "merge-base", "--is-ancestor", a, b],
                          capture_output=True).returncode == 0


def check(tested_run, run, jobs, main, tag, default_branch):
    """The accepted head sha, or raise ValueError(reason)."""
    if not tested_run.isascii() or not tested_run.isdigit():
        raise ValueError("not a run id (digits only)")
    if str(run.get("id")) != tested_run:
        raise ValueError("the run JSON is run %s" % run.get("id"))
    if run.get("path") != WORKFLOW:
        raise ValueError("not a Nightly Sim run (%s)" % run.get("path"))
    if run.get("status") != "completed":
        raise ValueError("run not completed (%s)" % run.get("status"))
    if run.get("conclusion") != "failure":
        raise ValueError("not a failed run (%s): a green night moves the tag itself"
                         % run.get("conclusion"))
    legs = [j for j in jobs.get("jobs", []) if j.get("name", "").startswith("Sweep (")]
    if all(j.get("conclusion") == "skipped" for j in legs):
        raise ValueError("no sweep leg ran (an accept or a failed plan): nothing was compared")
    check_parts(jobs)
    for j in legs:
        if j.get("conclusion") not in FINISHED:
            raise ValueError("%s %s: that leg did not compare the whole range"
                             % (j.get("name"), j.get("conclusion")))
        if not sim_finished(j):
            raise ValueError("%s never finished its sim (it failed before or during %r):"
                             " that leg compared none or part of the range" % (j.get("name"), SIM_STEP))
    if run.get("head_branch") != default_branch:
        raise ValueError("it ran on %s, not %s" % (run.get("head_branch"), default_branch))
    head = run.get("head_sha") or ""
    if not is_ancestor(head, main):
        raise ValueError("its head %s is not on the default branch (head %s)" % (head, main))
    if tag:
        if head == tag:
            raise ValueError("sim-nightly is already at its head %s" % head)
        if not is_ancestor(tag, head):
            raise ValueError("its head %s does not descend from sim-nightly (%s)" % (head, tag))
    return head


def main(argv):
    if len(argv) != 7:
        print(USAGE, file=sys.stderr)
        return 2
    tested_run, run_path, jobs_path, head_main, tag, default_branch = argv[1:]
    try:
        with open(run_path) as f:
            run = json.load(f)
        with open(jobs_path) as f:
            jobs = merge_pages(json.load(f))
        print(check(tested_run, run, jobs, head_main, tag, default_branch))
    except (OSError, json.JSONDecodeError) as e:
        print("cannot read the run: %s" % e, file=sys.stderr)
        return 1
    except ValueError as e:
        print(e, file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
