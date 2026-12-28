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
import json
import os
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
    expect("plan CLI failed", out.returncode == 0 and set(lines) == {"matrix", "changed_pairs"},
           out.stdout + out.stderr)
    if not FAILS:
        rows = json.loads(lines["matrix"])["include"]
        ran = {p for r in rows for p in r["pairs"].split("\n")}
        expect("plan CLI: a changed pair runs nowhere", set(json.loads(lines["changed_pairs"])) <= ran)


def verdict(rows, changed, evidence):
    """The verdict CLI over {leg: evidence} files."""
    with tempfile.TemporaryDirectory() as d:
        for leg, data in evidence.items():
            with open(os.path.join(d, "sim-evidence-%s.json" % leg), "w") as f:
                json.dump(data, f)
        return subprocess.run([sys.executable, SCRIPT, "verdict", "--matrix", json.dumps({"include": rows}),
                               "--changed", json.dumps(changed), "--reports", d],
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


def check_workflow():
    text = open(os.path.join(REPO, nightly_accept_check.WORKFLOW), encoding="utf-8").read()
    for needle in ("- name: " + nightly_accept_check.SIM_STEP,
                   "name: " + nightly_accept_check.COVERAGE_JOB,
                   "name: Sweep (${{ matrix.title }})",
                   "name: sim-report-${{ matrix.leg }}",
                   "needs: [plan, sweep, coverage]",
                   "needs.sweep.result == 'success' && needs.coverage.result == 'success'",
                   "--tier full --pairs-file", "--stream", "--evidence", "SIM_TIMEOUT:"):
        expect("nightly-sim.yml lacks", needle in text, repr(needle))


def main():
    check_plan()
    check_cli()
    check_verdict()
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
