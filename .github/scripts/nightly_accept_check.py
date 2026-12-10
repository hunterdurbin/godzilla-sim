#!/usr/bin/env python3
"""The Nightly Sim's `tested_run` gate (hunterdurbin/godzilla-sim-issue-tracker#149).

Accepting a traced red night moves the sim-nightly tag to the head that red
run swept, never further: commits past it were never compared. The operator
names the red run by id; this prints that run's head sha when the run really
swept a range ending there, else exits 1 with the reason on stderr.

Usage (in a checkout with history, as git resolves the shas):
    nightly_accept_check.py <tested_run> <run.json> <jobs.json> <main> <tag>
  run.json   GET repos/{repo}/actions/runs/<tested_run>
  jobs.json  GET repos/{repo}/actions/runs/<tested_run>/jobs?per_page=100
  main       the default-branch head this accept runs on
  tag        the current sim-nightly commit ('' = no tag)

Accepted only when all hold:
  - it is a completed run of .github/workflows/nightly-sim.yml that failed;
  - at least one sweep leg (a job named "Sweep (...)") ran, and none ended
    cancelled or skipped: such a leg compared none or part of the range. A
    leg that failed or timed out ran; tracing explains it. When the whole
    matrix is skipped the API lists one job, "Sweep (${{ matrix.leg }})",
    skipped: no leg ran;
  - its head_sha is on the default branch (an ancestor of, or equal to,
    main) and strictly descends from the tag (or there is no tag).
The run's head_sha is the head it swept because the plan job checks out
github.sha. Games per pair is not checked (the API does not expose dispatch
inputs): a reduced-games sweep is the operator's call.
"""
import json
import subprocess
import sys

USAGE = "usage: nightly_accept_check.py <tested_run> <run.json> <jobs.json> <main> <tag>"

WORKFLOW = ".github/workflows/nightly-sim.yml"
RAN = {"success", "failure", "timed_out"}


def is_ancestor(a, b):
    """Is commit a an ancestor of (or equal to) b? False when git can't tell."""
    return subprocess.run(["git", "merge-base", "--is-ancestor", a, b],
                          capture_output=True).returncode == 0


def check(tested_run, run, jobs, main, tag):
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
    if not any(j.get("conclusion") in RAN for j in legs):
        raise ValueError("no sweep leg ran (an accept or a failed plan): nothing was compared")
    for j in legs:
        if j.get("conclusion") not in RAN:
            raise ValueError("%s %s: that leg did not compare the whole range"
                             % (j.get("name"), j.get("conclusion")))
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
    if len(argv) != 6:
        print(USAGE, file=sys.stderr)
        return 2
    tested_run, run_path, jobs_path, head_main, tag = argv[1:]
    try:
        with open(run_path) as f:
            run = json.load(f)
        with open(jobs_path) as f:
            jobs = json.load(f)
        print(check(tested_run, run, jobs, head_main, tag))
    except (OSError, json.JSONDecodeError) as e:
        print("cannot read the run: %s" % e, file=sys.stderr)
        return 1
    except ValueError as e:
        print(e, file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
