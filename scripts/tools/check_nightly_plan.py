#!/usr/bin/env python3
"""Self-test of .github/scripts/nightly_sim_plan.py, which splits the Nightly
Sim's sweeps into jobs and judges their card coverage
(hunterdurbin/godzilla-sim-issue-tracker#409), and of the lines in
nightly-sim.yml that depend on it.

It shows that no pair is lost: every pair of tests/sim/pairs/*.txt and every
pair the "changed" sweep needs is in some job, "changed" repeats none of the
others', and no job holds more than PAIRS_PER_JOB pairs however many there
are (~1 s, no Godot).
"""
import contextlib
import io
import json
import os
import re
import subprocess
import sys
import tempfile

REPO = os.path.realpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
sys.path.insert(0, os.path.join(REPO, ".github/scripts"))
sys.path.insert(0, os.path.join(REPO, "tests/sim"))
import nightly_accept_check  # noqa: E402
import nightly_sim_plan  # noqa: E402
import sim_plan  # noqa: E402

SCRIPT = os.path.join(REPO, ".github/scripts/nightly_sim_plan.py")
FAILS = []


def expect(name, good, detail=""):
    if not good:
        FAILS.append("%s %s" % (name, detail))


def set_legs():
    pairs_dir = os.path.join(REPO, "tests/sim/pairs")
    return {f[:-4]: sim_plan.read_pairs_file(REPO, "tests/sim/pairs/" + f)
            for f in sorted(os.listdir(pairs_dir)) if f.endswith(".txt")}


def row_pairs(rows, changed):
    """Pairs of the changed rows (changed=True) or of the others, in order."""
    return [p for r in rows if r["leg"].startswith("changed") == changed
            for p in r["pairs"].split("\n") if p]


def check_matrix(name, legs, changed):
    rows = nightly_sim_plan.matrix(legs, changed)
    cap = nightly_sim_plan.PAIRS_PER_JOB
    every_set = [p for pairs in legs.values() for p in pairs]
    ran = row_pairs(rows, False) + row_pairs(rows, True)
    expect(name + ": a pair is compared nowhere", set(every_set + changed) <= set(ran),
           sorted(set(every_set + changed) - set(ran)))
    expect(name + ": a set sweep changed", row_pairs(rows, False) == every_set)
    expect(name + ": changed is not exactly what no set sweep plays",
           sorted(row_pairs(rows, True)) == sorted(set(changed) - set(every_set)))
    expect(name + ": a job over the cap",
           all(len([p for p in r["pairs"].split("\n") if p]) <= cap for r in rows))
    expect(name + ": a repeated artifact name", len({r["leg"] for r in rows}) == len(rows))
    expect(name + ": an artifact name with '/' or ' '",
           not any(c in r["leg"] for r in rows for c in "/ "))
    parts = [r["title"] for r in rows if r["leg"].startswith("changed")]
    expect(name + ": changed parts not numbered 1..N",
           parts == ["changed %d/%d" % (i + 1, len(parts)) for i in range(len(parts))] and parts, parts)
    return rows


def check_plan():
    legs = set_legs()
    every_set = [p for pairs in legs.values() for p in pairs]
    # What a shared-engine change adds to "changed" (the real planner's rule),
    # plus the changed cards' own pairs.
    engine = [p[1] for p in sim_plan.set_pairs(REPO, False, ["scripts/core/game_state.gd"], [])
              if p[0] == "pair"]
    expect("engine change: not every set pair", set(engine) == set(every_set))
    cards = ["@tests/sim/decks/card%d.deck|@tests/sim/decks/esd02_starter.deck" % i for i in range(28)]
    check_matrix("engine change + 28 card pairs", legs, engine + cards)
    cap = nightly_sim_plan.PAIRS_PER_JOB
    many = ["@a%d.deck|@b.deck" % i for i in range(10 * cap + 1)]
    rows = check_matrix("growth", legs, many)
    expect("growth: the job count does not follow the pair count",
           len([r for r in rows if r["leg"].startswith("changed")]) == 11)
    grown = dict(legs, ebp05=many)
    rows = check_matrix("a grown set file", grown, cards)
    expect("a grown set file is not split", sum(r["title"].startswith("ebp05 ") for r in rows) == 11)
    rows = check_matrix("nothing left", legs, engine)
    expect("nothing left: not one empty part",
           [(r["title"], r["pairs"]) for r in rows if r["leg"].startswith("changed")]
           == [("changed 1/1", "")])
    expect("one-part set leg renamed", any(r["leg"] == r["title"] == "control" for r in rows))


def check_cli():
    out = subprocess.run([sys.executable, SCRIPT, "plan", "--repo", REPO, "--base", "HEAD"],
                         capture_output=True, text=True)
    lines = dict(l.split("=", 1) for l in out.stdout.splitlines() if "=" in l)
    expect("plan CLI failed", out.returncode == 0 and set(lines) == {"matrix", "changed_pairs", "sim_timeout"},
           out.stdout + out.stderr)
    if not FAILS:
        rows = json.loads(lines["matrix"])["include"]
        ran = {p for r in rows for p in r["pairs"].split("\n")}
        expect("plan CLI: a changed pair runs nowhere", set(json.loads(lines["changed_pairs"])) <= ran)


def verdict(rows, changed, evidence):
    """The verdict CLI over {leg: evidence} files."""
    with tempfile.TemporaryDirectory() as d:
        cmd = ["results"] if changed is None else ["verdict", "--changed", json.dumps(changed)]
        for leg, data in evidence.items():
            with open(os.path.join(d, "sim-evidence-%s.json" % leg), "w") as f:
                json.dump(data, f)
        return subprocess.run([sys.executable, SCRIPT, *cmd, "--matrix", json.dumps({"include": rows}),
                               "--reports", d],
                              capture_output=True, text=True)


def check_verdict():
    rows = nightly_sim_plan.matrix({"control": ["a|b"], "ebp05": ["c|d"]}, ["a|b", "e|f", "g|h"])
    changed = ["a|b", "e|f", "g|h"]
    part = [r for r in rows if r["leg"] == "changed-1"][0]
    expect("verdict rows", part["pairs"] == "e|f\ng|h", part)

    def ev(cards, exercised):
        return {"cards": cards, "exercised": exercised}

    good = {"control": ev(["C1", "C2"], {"a|b": ["C1"]}), "ebp05": ev(["C1", "C2"], {"c|d": []}),
            "changed-1": ev(["C1", "C2"], {"e|f": ["C2"], "g|h": []})}
    # C1 runs only in control's a|b, a pair "changed" planned and left to it.
    res = verdict(rows, changed, good)
    expect("verdict: exercised in a dropped pair", res.returncode == 0, res.stdout + res.stderr)
    # c|d is no pair of "changed": what only it exercised does not count.
    res = verdict(rows, changed, dict(good, control=ev(["C1", "C2"], {"a|b": []}),
                                      ebp05=ev(["C1", "C2"], {"c|d": ["C1"]})))
    expect("verdict: unexercised", res.returncode == 2 and "UNEXERCISED" in res.stdout and "C1" in res.stdout,
           res.stdout + res.stderr)
    for leg in ("changed-1", "ebp05"):
        res = verdict(rows, changed, {k: v for k, v in good.items() if k != leg})
        expect("verdict: missing part " + leg, res.returncode == 1 and "MISSING" in res.stdout
               and leg in res.stdout, res.stdout + res.stderr)
    res = verdict(rows, changed, dict(good, **{"changed-1": ev(["C1"], {"e|f": []})}))
    expect("verdict: a pair without a result", res.returncode == 1 and "g|h" in res.stdout,
           res.stdout + res.stderr)
    nothing = nightly_sim_plan.matrix({"control": ["a|b"]}, ["a|b"])
    res = verdict(nothing, ["a|b"], {"control": ev([], {"a|b": []}), "changed-1": ev([], {})})
    expect("verdict: nothing left", res.returncode == 0 and "MISSING" not in res.stdout,
           res.stdout + res.stderr)


def step_script(step):
    """The `run: |` block of the workflow step named `step`, dedented."""
    text = open(os.path.join(REPO, nightly_accept_check.WORKFLOW), encoding="utf-8").read()
    block = text.split("- name: %s\n" % step, 1)[1].split("run: |\n", 1)[1]
    lines, indent = [], None
    for line in block.split("\n"):
        if line.strip():
            indent = indent or len(line) - len(line.lstrip())
            if len(line) - len(line.lstrip()) < indent:
                break
        lines.append(line[indent or 0:])
    return "\n".join(lines)


def check_plan_step():
    """A planner that crashes still shows what it said, and the step fails
    with its code (the runner's `bash -e`)."""
    with tempfile.TemporaryDirectory() as d:
        stub = os.path.join(d, "python3")
        with open(stub, "w") as f:
            f.write("#!/bin/sh\necho 'planner blew up' >&2\nexit 7\n")
        os.chmod(stub, 0o755)
        env = dict(os.environ, PATH=d + os.pathsep + os.environ["PATH"], RUNNER_TEMP=d, BASE="x",
                   GAMES="20", GITHUB_OUTPUT=os.path.join(d, "out"),
                   GITHUB_STEP_SUMMARY=os.path.join(d, "summary"))
        res = subprocess.run(["bash", "-e", "-c", step_script("Plan the sweep jobs")],
                             capture_output=True, text=True, env=env, cwd=d)
        expect("plan step: exit code lost", res.returncode == 7, res.returncode)
        expect("plan step: the log lacks the error", "planner blew up" in res.stdout, res.stdout)
        summary = os.path.join(d, "summary")
        expect("plan step: the summary lacks the error",
               os.path.exists(summary) and "planner blew up" in open(summary).read())


def check_games():
    limits = nightly_sim_plan.limits
    for games, want in ((1, (16, 900)), (20, (16, 900)), (40, (8, 1800)), (100, (3, 4500)), (200, (1, 9000))):
        expect("limits(%d)" % games, limits(games) == want, limits(games))
    # A healthy night never skips a pair: with pairs one after another (the
    # runner's cores), each at its slowest (360 s per 20 games), the last one
    # can still start, SIM_TIMEOUT and the imports included, inside SIM_BUDGET.
    text = open(os.path.join(REPO, nightly_accept_check.WORKFLOW), encoding="utf-8").read()
    budget = int(re.search(r'SIM_BUDGET: "(\d+)"', text).group(1))
    late = []
    for games in range(1, nightly_sim_plan.MAX_GAMES + 1):
        cap, timeout = limits(games)
        if cap < 1 or 300 + (cap - 1) * 18 * games + timeout > budget:
            late.append(games)
    expect("limits: the last pair of a full job cannot start", not late, "games %s" % late[:8])
    expect("SIM_BUDGET differs from the planner's", budget == getattr(nightly_sim_plan, "BUDGET", budget))
    for games in (0, 201):
        try:
            limits(games)
            expect("limits(%d) accepted" % games, False)
        except ValueError:
            pass
    out = subprocess.run([sys.executable, SCRIPT, "plan", "--repo", REPO, "--base", "HEAD", "--games", "100"],
                         capture_output=True, text=True)
    lines = dict(l.split("=", 1) for l in out.stdout.splitlines() if "=" in l)
    expect("plan --games 100", lines.get("sim_timeout") == "4500" and "matrix" in lines
           and all(len(r["pairs"].split("\n")) <= 3 for r in json.loads(lines["matrix"])["include"]),
           out.stdout[:300] + out.stderr[-300:])


def check_results():
    """The results step: every job and every planned pair left one."""
    rows = nightly_sim_plan.matrix({"control": ["a|b"]}, ["a|b", "e|f"])
    good = {"control": {"cards": ["C1"], "exercised": {"a|b": []}},
            "changed-1": {"cards": ["C1"], "exercised": {"e|f": []}}}
    for name, evidence, code in (("all there", good, 0),
                                 ("a job missing", {"control": good["control"]}, 1),
                                 ("a pair missing", dict(good, control={"cards": [], "exercised": {}}), 1)):
        res = verdict(rows, None, evidence)
        expect("results: " + name, res.returncode == code and ("MISSING" in res.stdout) == bool(code),
               res.stdout + res.stderr)


def check_matrix_limit():
    """GitHub refuses a matrix of more than 256 jobs: the planner refuses the
    plan first and says what to do. 200 games = one pair a job."""
    set_pairs = sum(len(p) for p in set_legs().values())
    real = nightly_sim_plan.changed_pairs
    try:
        for extra, code in ((256 - set_pairs, 0), (257 - set_pairs, 1)):
            pairs = ["@a%d.deck|@b.deck" % i for i in range(extra)]
            nightly_sim_plan.changed_pairs = lambda repo, base: (pairs, [])
            out, err = io.StringIO(), io.StringIO()
            with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
                got = nightly_sim_plan.main(["plan", "--repo", REPO, "--base", "HEAD", "--games", "200"])
            expect("plan of %d jobs: exit" % (set_pairs + extra), got == code, got)
            if code:
                expect("too large a plan prints a matrix", "matrix=" not in out.getvalue())
                expect("too large a plan is not explained",
                       all(w in err.getvalue() for w in ("257 jobs", "256", "fewer games")), err.getvalue()[-300:])
    finally:
        nightly_sim_plan.changed_pairs = real


def check_workflow():
    text = open(os.path.join(REPO, nightly_accept_check.WORKFLOW), encoding="utf-8").read()
    for needle in ("- name: " + nightly_accept_check.SIM_STEP,
                   "name: " + nightly_accept_check.COVERAGE_JOB,
                   "name: Sweep (${{ matrix.title }})",
                   "name: sim-report-${{ matrix.leg }}",
                   "needs: [plan, sweep, coverage]",
                   "needs.sweep.result == 'success' && needs.coverage.result == 'success'",
                   "--tier full --pairs-file", "--stream", "--evidence",
                   "- name: " + nightly_accept_check.RESULTS_STEP, "- name: " + nightly_accept_check.JUDGE_STEP,
                   '--games "$GAMES"', 'gh api --paginate --slurp "$api/jobs?per_page=100"', "SIM_TIMEOUT: ${{ needs.plan.outputs.sim_timeout }}"):
        expect("nightly-sim.yml lacks", needle in text, repr(needle))
    # The sweep stops starting pairs early enough to report inside its job's limit.
    budget = re.search(r'SIM_BUDGET: "(\d+)"', text)
    limit = re.search(r"# sweep limit\n\s+timeout-minutes: (\d+)", text)
    expect("no SIM_BUDGET 20 minutes inside the sweep's limit",
           budget and limit and int(budget.group(1)) <= int(limit.group(1)) * 60 - 1200)
    # ... and the longest sim the planner allows can still start within it.
    expect("a 200-game sim cannot start within SIM_BUDGET",
           budget and nightly_sim_plan.limits(200)[1] <= int(budget.group(1)) - 600)


def main():
    check_plan()
    check_cli()
    check_verdict()
    check_results()
    check_games()
    check_plan_step()
    check_matrix_limit()
    check_workflow()
    if FAILS:
        print("check_nightly_plan: %d case(s) failed:" % len(FAILS))
        for f in FAILS:
            print("  " + f)
        return 1
    print("check_nightly_plan: all cases pass")
    return 0


if __name__ == "__main__":
    sys.exit(main())
