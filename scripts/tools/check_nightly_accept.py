#!/usr/bin/env python3
"""Self-test of .github/scripts/nightly_accept_check.py, the Nightly Sim's
`tested_run` gate (hunterdurbin/godzilla-sim-issue-tracker#149).

Accepting a traced red night moves the sim-nightly tag to the head that red
run swept. The gate takes the run id the operator dispatched with, the run's
and its jobs' API JSON, the default-branch head and the current tag, and
prints the run's head sha only when that head was actually compared: a
completed, failed Nightly Sim run whose every sweep leg ran (none cancelled
or skipped), with its head on the default branch and strictly past the tag.
Anything else exits 1 with the reason.

Each case runs the real gate in a scratch git repo with a linear history
c1..c4 (the tag at c2, main at c4). The two real runs' JSON (trimmed to the
fields the gate reads) are a failed accept dispatch, whose sweep never ran,
and the green bootstrap run (~1 s).
"""
import json
import os
import shutil
import subprocess
import sys
import tempfile

REPO = os.path.realpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
GATE = os.path.join(REPO, ".github/scripts/nightly_accept_check.py")
WORKFLOW = ".github/workflows/nightly-sim.yml"
FAILS = []

# Run 48459417962: an accept dispatch that failed in plan; sweep and move skipped.
REAL_FAILED_ACCEPT = (
    {"id": 48459417962, "path": WORKFLOW, "name": "Nightly Sim", "status": "completed",
     "head_branch": "ticket/147-nightly-accept", "conclusion": "failure", "head_sha": "32f9dd5bb4e31bb5aaf465805c2c307b875c9858"},
    {"total_count": 3, "jobs": [
        {"name": "Plan (base ref)", "status": "completed", "conclusion": "failure"},
        {"name": "Sweep (${{ matrix.leg }})", "status": "completed", "conclusion": "skipped"},
        {"name": "Move sim-nightly", "status": "completed", "conclusion": "skipped"}]},
)
# Run 48445588058: the green bootstrap that recorded the tag.
REAL_GREEN_BOOTSTRAP = (
    {"id": 48445588058, "path": WORKFLOW, "name": "Nightly Sim", "status": "completed",
     "head_branch": "main", "conclusion": "success", "head_sha": "9fd99d8806b021cabfba27fae1898f8101f8ced1"},
    {"total_count": 3, "jobs": [
        {"name": "Plan (base ref)", "status": "completed", "conclusion": "success"},
        {"name": "Move sim-nightly", "status": "completed", "conclusion": "success"},
        {"name": "Sweep (${{ matrix.leg }})", "status": "completed", "conclusion": "skipped"}]},
)

RUN_ID = 7  # the synthetic red run's id
LEGS = ["control", "ebp05", "awakening", "coverage_followup", "changed"]
# A run since "changed" is split into jobs (#409), and one from before it.
PARTS = ["control", "ebp05", "awakening", "coverage_followup", "changed 1/2", "changed 2/2"]


# A leg job's conclusion -> its sim step's, as GitHub reports them: a job
# that timed out or was cancelled mid-sim leaves that step cancelled.
SIM_STEP_FOR = {"success": "success", "failure": "failure", "timed_out": "cancelled",
                "cancelled": "cancelled", "skipped": None}


def leg_job(leg, conclusion, sim_step="default"):
    """A Sweep job's JSON. sim_step: the sim step's conclusion (None = no such
    step listed); "default" derives it from the job's (SIM_STEP_FOR)."""
    if sim_step == "default":
        sim_step = SIM_STEP_FOR[conclusion]
    steps = [{"name": "Install python3, rsync", "conclusion": "success"}]
    if sim_step is not None:
        steps.append({"name": "Sim diff (KAIJU + HARD)", "conclusion": sim_step})
    return {"name": "Sweep (%s)" % leg, "status": "completed", "conclusion": conclusion,
            "steps": steps if conclusion != "skipped" else []}


def coverage_job(conclusion, results="success", judge=None):
    """The Coverage job's JSON. results / judge: the conclusions of its two
    steps (judge None = as the job's; a step after a failed one is skipped)."""
    if judge is None:
        judge = conclusion if results == "success" else "skipped"
    return {"name": "Coverage (changed)", "status": "completed", "conclusion": conclusion,
            "steps": [] if conclusion == "skipped" else [
                {"name": "Every planned pair has a result", "conclusion": results},
                {"name": "Judge the changed cards' coverage", "conclusion": judge}]}


def red_run(head, leg_conclusions=None, sim_steps=None, legs=None, coverage="success", job=None, **over):
    """A red sweep run's (run, jobs) JSON on main: every leg ran its sim,
    `changed` failed. sim_steps: leg -> its sim step's conclusion (None = the
    job failed before that step)."""
    concl = {leg: "success" for leg in legs or LEGS}
    concl["changed 1/2" if legs else "changed"] = "failure"
    concl.update(leg_conclusions or {})
    run = {"id": RUN_ID, "path": WORKFLOW, "name": "Nightly Sim", "status": "completed",
           "head_branch": "main", "conclusion": "failure", "head_sha": head}
    run.update(over)
    sim_steps = sim_steps or {}
    jobs = [{"name": "Plan (base ref)", "status": "completed", "conclusion": "success"}]
    jobs += [leg_job(leg, c, sim_steps.get(leg, "default")) for leg, c in concl.items()]
    if legs and (job or coverage):
        jobs.append(job or coverage_job(coverage))
    jobs.append({"name": "Move sim-nightly", "status": "completed", "conclusion": "skipped"})
    return run, {"total_count": len(jobs), "jobs": jobs}


# A pre-commit hook's GIT_DIR / GIT_INDEX_FILE would point every git call at the
# real repo (init, config and the c1..c4 commits would land there): no GIT_*
# at all, and no global or system config.
ENV = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
ENV["GIT_CONFIG_GLOBAL"] = os.devnull
ENV["GIT_CONFIG_NOSYSTEM"] = "1"


def git(cwd, *args):
    return subprocess.run(["git", *args], cwd=cwd, check=True, capture_output=True,
                          text=True, env=ENV).stdout.strip()


def make_repo(root):
    """A linear history c1..c4; returns their shas."""
    git(root, "init", "-q")
    git(root, "config", "user.email", "t@example.invalid")
    git(root, "config", "user.name", "t")
    # Not the developer's global signing or hooks: they'd fail or prompt here.
    git(root, "config", "commit.gpgsign", "false")
    git(root, "config", "core.hooksPath", os.devnull)
    shas = []
    for i in range(1, 5):
        git(root, "commit", "-q", "--allow-empty", "-m", "c%d" % i)
        shas.append(git(root, "rev-parse", "HEAD"))
    return shas


def gate(root, tested_run, pair, main, tag):
    run, jobs = pair
    with open(os.path.join(root, "run.json"), "w") as f:
        json.dump(run, f)
    with open(os.path.join(root, "jobs.json"), "w") as f:
        json.dump(jobs, f)
    return subprocess.run([sys.executable, GATE, str(tested_run), "run.json", "jobs.json", main, tag,
                           "main"],
                          cwd=root, capture_output=True, text=True, env=ENV)


def expect(name, res, ok, needle):
    """ok: accepted (stdout = needle, the head). Else refused, stderr naming needle."""
    if ok:
        good = res.returncode == 0 and res.stdout.strip() == needle
    else:
        good = res.returncode == 1 and needle in res.stderr and not res.stdout.strip()
    if not good:
        FAILS.append("%s: exit %d, stdout %r, stderr %r (wanted %s %r)"
                     % (name, res.returncode, res.stdout, res.stderr,
                        "accept" if ok else "refuse", needle))


def main():
    root = tempfile.mkdtemp(prefix="nightly_accept_")
    try:
        c1, c2, c3, c4 = make_repo(root)
        tag, head = c2, c4
        expect("real green bootstrap", gate(root, 48445588058, REAL_GREEN_BOOTSTRAP, head, tag),
               False, "not a failed run")
        expect("real failed accept (no sweep ran)",
               gate(root, 48459417962, REAL_FAILED_ACCEPT, head, tag), False, "no sweep leg ran")
        expect("red run at c3", gate(root, RUN_ID, red_run(c3), head, tag), True, c3)
        expect("red run at main", gate(root, RUN_ID, red_run(c4), head, tag), True, c4)
        expect("red run, no tag yet", gate(root, RUN_ID, red_run(c3), head, ""), True, c3)
        expect("timed-out leg (the sim stopped partway)",
               gate(root, RUN_ID, red_run(c3, {"control": "timed_out"}), head, tag), False,
               "Sweep (control) timed_out")
        expect("leg failed before its sim (e.g. apt-get)",
               gate(root, RUN_ID, red_run(c3, sim_steps={"ebp05": None}), head, tag), False,
               "Sweep (ebp05) never finished its sim")
        expect("leg failed, its sim step cancelled",
               gate(root, RUN_ID, red_run(c3, sim_steps={"changed": "cancelled"}), head, tag),
               False, "Sweep (changed) never finished its sim")
        expect("every leg failed before its sim",
               gate(root, RUN_ID, red_run(c3, {leg: "failure" for leg in LEGS},
                                          {leg: None for leg in LEGS}), head, tag),
               False, "never finished its sim")
        expect("run on another branch",
               gate(root, RUN_ID, red_run(c3, head_branch="ticket/x"), head, tag), False,
               "ran on ticket/x, not main")
        expect("cancelled leg", gate(root, RUN_ID, red_run(c3, {"ebp05": "cancelled"}), head, tag),
               False, "Sweep (ebp05) cancelled")
        expect("skipped leg", gate(root, RUN_ID, red_run(c3, {"awakening": "skipped"}), head, tag),
               False, "Sweep (awakening) skipped")
        def split_run(**kw):
            return red_run(c3, legs=PARTS, **kw)

        def without(pair, name):
            run, jobs = pair
            kept = [j for j in jobs["jobs"] if j["name"] != name]
            return run, {"total_count": len(kept), "jobs": kept}

        expect("split run, every part", gate(root, RUN_ID, split_run(), head, tag), True, c3)
        expect("split run, coverage red",
               gate(root, RUN_ID, split_run(coverage="failure"), head, tag), True, c3)
        expect("split run, a missing part",
               gate(root, RUN_ID, without(split_run(), "Sweep (changed 2/2)"), head, tag), False,
               "Sweep (changed 2/2) is missing")
        expect("split run, no changed part at all",
               gate(root, RUN_ID, without(without(split_run(), "Sweep (changed 2/2)"),
                                          "Sweep (changed 1/2)"), head, tag), False,
               "no changed sweep")
        expect("split run, a cancelled part",
               gate(root, RUN_ID, split_run(leg_conclusions={"changed 2/2": "cancelled"}), head, tag),
               False, "Sweep (changed 2/2) cancelled")
        expect("split run, a skipped part",
               gate(root, RUN_ID, split_run(leg_conclusions={"changed 2/2": "skipped"}), head, tag),
               False, "Sweep (changed 2/2) skipped")
        for state in ("cancelled", "skipped", None):
            expect("split run, coverage %s" % state,
                   gate(root, RUN_ID, split_run(coverage=state), head, tag), False, "Coverage (changed)")
        expect("split run, coverage failed before its steps",
               gate(root, RUN_ID, split_run(job=coverage_job("failure", "skipped", "skipped")), head, tag),
               False, "Every planned pair has a result")
        expect("split run, a planned pair without a result",
               gate(root, RUN_ID, split_run(job=coverage_job("failure", "failure")), head, tag),
               False, "Every planned pair has a result")
        for state in ("cancelled", "skipped"):
            expect("split run, the judge step %s" % state,
                   gate(root, RUN_ID, split_run(job=coverage_job("failure", "success", state)), head, tag),
                   False, "Judge the changed cards' coverage")
        run, jobs = split_run()
        expect("jobs listed only in part",
               gate(root, RUN_ID, (run, dict(jobs, total_count=200)), head, tag), False, "of its 200 jobs")
        # `gh api --paginate --slurp`: a list of pages, past 100 jobs.
        run, jobs = split_run()
        half = len(jobs["jobs"]) // 2
        pages = [dict(jobs, jobs=jobs["jobs"][:half]), dict(jobs, jobs=jobs["jobs"][half:])]
        expect("jobs listed on two pages", gate(root, RUN_ID, (run, pages), head, tag), True, c3)
        expect("a page not fetched", gate(root, RUN_ID, (run, pages[:1]), head, tag), False,
               "of its %d jobs" % len(jobs["jobs"]))
        expect("other workflow",
               gate(root, RUN_ID, red_run(c3, path=".github/workflows/tests.yml"), head, tag),
               False, "not a Nightly Sim run")
        expect("still running", gate(root, RUN_ID, red_run(c3, status="in_progress", conclusion=None),
                                     head, tag), False, "not completed")
        expect("cancelled run", gate(root, RUN_ID, red_run(c3, conclusion="cancelled"), head, tag),
               False, "not a failed run")
        expect("head at the tag", gate(root, RUN_ID, red_run(c2), head, tag), False, "already at")
        expect("head behind the tag", gate(root, RUN_ID, red_run(c1), head, tag), False,
               "does not descend from sim-nightly")
        expect("head not on main", gate(root, RUN_ID, red_run(c4), c3, tag), False,
               "not on the default branch")
        expect("head unknown here", gate(root, RUN_ID, red_run("ab" * 20), head, tag), False,
               "not on the default branch")
        expect("run id not numeric", gate(root, "12a", red_run(c3), head, tag), False,
               "not a run id")
        expect("run id differs from the JSON", gate(root, RUN_ID + 1, red_run(c3), head, tag), False,
               "is run %d" % RUN_ID)
    finally:
        shutil.rmtree(root, ignore_errors=True)
    if FAILS:
        print("check_nightly_accept: %d case(s) failed:" % len(FAILS))
        for f in FAILS:
            print("  " + f)
        return 1
    print("check_nightly_accept: all cases pass")
    return 0


if __name__ == "__main__":
    sys.exit(main())
