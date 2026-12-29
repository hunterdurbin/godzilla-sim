#!/usr/bin/env python3
"""The Nightly Sim's jobs and its coverage verdict
(hunterdurbin/godzilla-sim-issue-tracker#409; tests/sim/README.md § Nightly sweep).

  plan --repo <head checkout> --base <sha> [--games N]
      Prints `matrix=<JSON>` (the sweep job's matrix), `changed_pairs=<JSON>`
      and `sim_timeout=<seconds>` for $GITHUB_OUTPUT, notes on stderr. One
      sweep per tests/sim/pairs/*.txt file, plus "changed": the pairs
      `run_sim_diff.sh --pairs auto` would add for the change, less the ones a
      set file holds (the same run plays those with the same bots, games and
      seed). Each sweep is split into jobs of at most limits(games) pairs.
      Exit 1, saying why, when that makes more than MATRIX_LIMIT jobs.
  results --matrix <JSON> --reports <dir>
      Exit 1 when a job or a planned pair left no result in its
      sim-evidence-<leg>.json (run_sim_diff.sh --evidence), else 0.
  verdict --matrix <JSON> --changed <JSON> --reports <dir>
      Exit 1 as `results`; 2: a changed card was not exercised by any pair of
      "changed", wherever it ran; else 0.
"""
import argparse
import glob
import json
import math
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "..", "tests", "sim"))
import sim_plan  # noqa: E402

# At 20 games a pair (KAIJU + HARD, base and head) takes about 205 s on
# average, up to 360 s for two coverage decks: 16 pairs are 55 to 96 minutes of
# a job's 180. Time grows with the games, so limits() scales both numbers.
PAIRS_PER_JOB = 16
GAMES = 20
# Seconds one sim may run before it is stopped: 45 a game, at least 900.
TIMEOUT_PER_GAME = 45
MIN_TIMEOUT = 900
# Beyond this one sim may take longer than a job has.
MAX_GAMES = 200
# nightly-sim.yml's SIM_BUDGET; the seconds of it the imports may take; and the
# slowest a pair runs, per game (360 s at 20).
BUDGET = 9600
IMPORT_RESERVE = 300
PAIR_WORST_PER_GAME = 18
# GitHub refuses a matrix of more jobs than this, and then nothing is swept.
MATRIX_LIMIT = 256
# run_sim_diff.sh's pair when nothing names one (its DECK1 / DECK2).
DEFAULT_PAIR = "@tests/sim/decks/esd01_starter.deck|@tests/sim/decks/esd02_starter.deck"
CHANGED = "changed"


def set_legs(repo):
    """{leg: its pairs}, one per tests/sim/pairs/*.txt."""
    files = sorted(glob.glob(os.path.join(repo, "tests/sim/pairs/*.txt")))
    return {os.path.basename(f)[:-4]: sim_plan.read_pairs_file(repo, os.path.relpath(f, repo))
            for f in files}


def changed_pairs(repo, base):
    """(pairs, notes) of the change, as run_sim_diff.sh --tier full --pairs auto plans them."""
    pairs, notes = [], []
    for kind, *rest in sim_plan.plan_pairs(repo, base):
        if kind == "pair" and rest[0] not in pairs:
            pairs.append(rest[0])
        elif kind == "note":
            notes.append(rest[0])
    return pairs or [DEFAULT_PAIR], notes


def limits(games):
    """(pairs per job, SIM_TIMEOUT seconds) for `games` per sim. A job's last
    pair can still start inside SIM_BUDGET with all before it at their slowest."""
    if not 1 <= games <= MAX_GAMES:
        raise ValueError("games must be 1 to %d, got %d" % (MAX_GAMES, games))
    timeout = max(MIN_TIMEOUT, TIMEOUT_PER_GAME * games)
    fit = 1 + (BUDGET - IMPORT_RESERVE - timeout) // (PAIR_WORST_PER_GAME * games)
    return max(1, min(PAIRS_PER_JOB, PAIRS_PER_JOB * GAMES // games, fit)), timeout


def split(pairs, cap):
    """`pairs` in order, as equal-sized chunks of at most `cap` (one empty
    chunk for none)."""
    n = max(1, math.ceil(len(pairs) / cap))
    return [pairs[len(pairs) * i // n:len(pairs) * (i + 1) // n] for i in range(n)]


def matrix(legs, changed, cap=PAIRS_PER_JOB):
    """The sweep job's matrix rows: {leg (the artifact name), title (the job
    name), pairs (one per line)}. "changed" is always numbered, so
    nightly_accept_check.py can tell a part that is missing; with no pair of
    its own it is one part that sweeps nothing."""
    played = {p for pairs in legs.values() for p in pairs}
    rest = [p for p in changed if p not in played]
    rows = []
    for leg, pairs in [*legs.items(), (CHANGED, rest)]:
        parts = split(pairs, cap)
        for i, part in enumerate(parts, 1):
            numbered = leg == CHANGED or len(parts) > 1
            rows.append({"leg": "%s-%d" % (leg, i) if numbered else leg,
                         "title": "%s %d/%d" % (leg, i, len(parts)) if numbered else leg,
                         "pairs": "\n".join(part)})
    return rows


def results(rows, reports):
    """({leg: evidence}, [what left no result])."""
    evidence, missing = {}, []
    for row in rows:
        path = os.path.join(reports, "sim-evidence-%s.json" % row["leg"])
        try:
            with open(path, encoding="utf-8") as f:
                evidence[row["leg"]] = json.load(f)
        except (OSError, json.JSONDecodeError):
            missing.append("MISSING: Sweep (%s) left no result (%s)" % (row["title"], row["leg"]))
            continue
        for pair in row["pairs"].split("\n"):
            if pair and pair not in evidence[row["leg"]]["exercised"]:
                missing.append("MISSING: Sweep (%s) has no result for %s" % (row["title"], pair))
    return evidence, missing


def verdict(rows, changed, reports):
    """Prints what is wrong; returns the exit code (module doc)."""
    evidence, missing = results(rows, reports)
    if missing:
        print("\n".join(missing))
        return 1
    cards, exercised = [], set()
    for data in evidence.values():
        cards += [c for c in data["cards"] if c not in cards]
        for pair, ids in data["exercised"].items():
            if pair in changed:
                exercised.update(ids)
    unexercised = [c for c in cards if c not in exercised]
    if unexercised:
        print("UNEXERCISED on this tree: %s (identical results are no evidence for these)"
              % " ".join(unexercised))
        return 2
    print("All %d changed card(s) exercised; every planned pair has a result." % len(cards))
    return 0


def main(argv):
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    sub = ap.add_subparsers(dest="cmd", required=True)
    p = sub.add_parser("plan")
    p.add_argument("--repo", required=True)
    p.add_argument("--base", required=True)
    p.add_argument("--games", type=int, default=GAMES)
    r = sub.add_parser("results")
    v = sub.add_parser("verdict")
    v.add_argument("--changed", required=True)
    for q in (r, v):
        q.add_argument("--matrix", required=True)
        q.add_argument("--reports", required=True)
    args = ap.parse_args(argv)
    if args.cmd == "results":
        rows = json.loads(args.matrix)["include"]
        _evidence, missing = results(rows, args.reports)
        print("\n".join(missing) or "Every job and every planned pair left a result.")
        return 1 if missing else 0
    if args.cmd == "verdict":
        return verdict(json.loads(args.matrix)["include"], json.loads(args.changed), args.reports)
    try:
        cap, timeout = limits(args.games)
    except ValueError as e:
        print(e, file=sys.stderr)
        return 1
    changed, notes = changed_pairs(args.repo, args.base)
    rows = matrix(set_legs(args.repo), changed, cap)
    for note in notes:
        print("Pairs: " + note, file=sys.stderr)
    if len(rows) > MATRIX_LIMIT:
        print("This plan needs %d jobs and GitHub allows %d in a matrix, so nothing would be swept: dispatch"
              " with fewer games (%d games put at most %d pairs in a job)."
              % (len(rows), MATRIX_LIMIT, args.games, cap), file=sys.stderr)
        return 1
    for row in rows:
        print("Sweep (%s): %d pair(s)" % (row["title"], len([p for p in row["pairs"].split("\n") if p])), file=sys.stderr)
    print("matrix=" + json.dumps({"include": rows}))
    print("changed_pairs=" + json.dumps(changed))
    print("sim_timeout=%d" % timeout)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
