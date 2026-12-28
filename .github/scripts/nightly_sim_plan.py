#!/usr/bin/env python3
"""The Nightly Sim's jobs and its coverage verdict
(hunterdurbin/godzilla-sim-issue-tracker#409; tests/sim/README.md § Nightly sweep).

  plan --repo <head checkout> --base <sha>
      Prints `matrix=<JSON>` (the sweep job's matrix) and
      `changed_pairs=<JSON>` for $GITHUB_OUTPUT, notes on stderr. One sweep
      per tests/sim/pairs/*.txt file, plus "changed": the pairs
      `run_sim_diff.sh --pairs auto` would add for the change, less the ones a
      set file holds (the same run plays those with the same bots, games and
      seed). Each sweep is split into jobs of at most PAIRS_PER_JOB pairs.
  verdict --matrix <JSON> --changed <JSON> --reports <dir>
      Reads every job's sim-evidence-<leg>.json (run_sim_diff.sh --evidence).
      Exit 1: a job or a pair has no result. Exit 2: a changed card was not
      exercised by any pair of "changed", wherever it ran. Else 0.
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

# About 205 s a pair (KAIJU + HARD, base and head) on average, up to 360 s for
# two coverage decks: 16 pairs are 55 to 96 minutes of a job's 180.
PAIRS_PER_JOB = 16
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


def split(pairs):
    """`pairs` in order, as equal-sized chunks of at most PAIRS_PER_JOB (one
    empty chunk for none)."""
    n = max(1, math.ceil(len(pairs) / PAIRS_PER_JOB))
    return [pairs[len(pairs) * i // n:len(pairs) * (i + 1) // n] for i in range(n)]


def matrix(legs, changed):
    """The sweep job's matrix rows: {leg (the artifact name), title (the job
    name), pairs (one per line)}. "changed" is always numbered, so
    nightly_accept_check.py can tell a part that is missing; with no pair of
    its own it is one part that sweeps nothing."""
    played = {p for pairs in legs.values() for p in pairs}
    rest = [p for p in changed if p not in played]
    rows = []
    for leg, pairs in [*legs.items(), (CHANGED, rest)]:
        parts = split(pairs)
        for i, part in enumerate(parts, 1):
            numbered = leg == CHANGED or len(parts) > 1
            rows.append({"leg": "%s-%d" % (leg, i) if numbered else leg,
                         "title": "%s %d/%d" % (leg, i, len(parts)) if numbered else leg,
                         "pairs": "\n".join(part)})
    return rows


def verdict(rows, changed, reports):
    """Prints what is wrong; returns the exit code (module doc)."""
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
    v = sub.add_parser("verdict")
    v.add_argument("--matrix", required=True)
    v.add_argument("--changed", required=True)
    v.add_argument("--reports", required=True)
    args = ap.parse_args(argv)
    if args.cmd == "verdict":
        return verdict(json.loads(args.matrix)["include"], json.loads(args.changed), args.reports)
    changed, notes = changed_pairs(args.repo, args.base)
    rows = matrix(set_legs(args.repo), changed)
    for note in notes:
        print("Pairs: " + note, file=sys.stderr)
    for row in rows:
        print("Sweep (%s): %d pair(s)" % (row["title"], len([p for p in row["pairs"].split("\n") if p])), file=sys.stderr)
    print("matrix=" + json.dumps({"include": rows}))
    print("changed_pairs=" + json.dumps(changed))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
