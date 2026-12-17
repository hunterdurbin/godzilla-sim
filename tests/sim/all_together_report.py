#!/usr/bin/env python3
"""The All Together sim report (hunterdurbin/godzilla-sim-issue-tracker#218):
reads a runner log (tests/sim/all_together_sim_runner.gd) and prints, per
game, the winner seat, win type, turns, and the script errors / hang that
fell in it, then the most common error sources.

An error is a Godot `SCRIPT ERROR:` or `ERROR:` line (push_error, engine
errors), counted in the game whose [SimATGame] start line precedes it; its
source is the `at:` line that follows. A game that printed [SimATGame] but
no [SimATResult] (the run stopped or wedged mid-game) is reported as
`hang`. Warnings are not errors.

Usage: all_together_report.py <log> [--expected-games N]
Exit 0 when every expected game finished without error or hang, else 1.
"""
import argparse
import collections
import re
import sys

KV = re.compile(r"(\w+)=(\S+)")
ERR = re.compile(r"^(SCRIPT ERROR|ERROR):\s*(.*)")
AT = re.compile(r"^\s+at:\s*(.*)")
FRAME = re.compile(r"^\s+\[(\d)\] (.*)")


def _new_game(start=None):
    return {"start": start or {}, "result": None, "errors": []}


def parse(lines):
    """-> (games, fatal): games = {n: {start, result, errors: [[msg, at]]}};
    game 0 holds the errors before the first game."""
    games = collections.OrderedDict()
    fatal = []
    cur = 0
    pending = None  # the error entry awaiting its `at:` line
    frames = None  # the push_error entry awaiting its first GDScript frames
    for raw in lines:
        line = raw.rstrip("\n")
        m = AT.match(line)
        if m and pending is not None:
            pending[1] = m.group(1)
            # push_error's own `at:` is the engine: name the GDScript caller.
            frames = pending if pending[1].startswith("push_error") else None
            if frames is not None:
                frames[1] = ""
            pending = None
            continue
        if frames is not None and "GDScript backtrace" in line:
            continue
        m = FRAME.match(line)
        if m and frames is not None:
            frames[1] += (" < " if frames[1] else "") + re.sub(
                r"\(res://(?:.*/)?([^/]+)\)", r"(\1)", m.group(2))
            if m.group(1) == "2":
                frames = None
            continue
        pending = None
        frames = None
        if line.startswith("[SimFatal]"):
            fatal.append(line[len("[SimFatal]"):].strip())
        elif line.startswith("[SimATGame]"):
            kv = dict(KV.findall(line))
            cur = int(kv["game"])
            games[cur] = _new_game(kv)
        elif line.startswith("[SimATResult]"):
            kv = dict(KV.findall(line))
            games.setdefault(int(kv["game"]), _new_game())["result"] = kv
        else:
            m = ERR.match(line)
            if m:
                entry = [m.group(2).strip(), ""]
                games.setdefault(cur, _new_game())["errors"].append(entry)
                pending = entry
    return games, fatal


def report(games, fatal, expected, out):
    """Writes the report; returns the exit code."""
    for f in fatal:
        out.write("FATAL: %s\n" % f)
    out.write("game  winner  win_type      turns  first  errors  notes\n")
    bad = bool(fatal)
    sources = collections.Counter()
    total_errors = 0
    for n, g in games.items():
        total_errors += len(g["errors"])
        for msg, at in g["errors"]:
            sources[(msg, at)] += 1
        if n == 0:
            continue
        r = g["result"]
        errs = len(g["errors"])
        if r is None:
            out.write("%-5d %-7s %-13s %-6s p%-5s %-7d no result: run ended mid-game\n"
                      % (n, "none", "hang", "-", g["start"].get("first", "?").lstrip("p"), errs))
            bad = True
            continue
        if r["win_type"] in ("hang", "turn-limit"):
            bad = True
        out.write("%-5d %-7s %-13s %-6s %-6s %-7d %s\n"
                  % (n, r["winner"], r["win_type"], r["turns"], r["first"], errs, r.get("reason", "")))
    if 0 in games:
        out.write("(%d error(s) before the first game)\n" % len(games[0]["errors"]))
    done = [g["result"] for n, g in games.items() if n and g["result"]]
    if expected is not None and len(done) < expected:
        out.write("INCOMPLETE: %d of %d games finished\n" % (len(done), expected))
        bad = True
    if total_errors:
        bad = True
    wins = collections.Counter(r["winner"] for r in done)
    types = collections.Counter(r["win_type"] for r in done)
    out.write("games finished: %d | winners: %s | win types: %s | errors: %d\n" % (
        len(done), dict(sorted(wins.items())), dict(sorted(types.items())), total_errors))
    if sources:
        out.write("Top error sources:\n")
        for (msg, at), c in sources.most_common(8):
            out.write("  %4d x %s%s\n" % (c, msg[:70], "  [%s]" % at if at else ""))
    return 1 if bad else 0


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("log")
    ap.add_argument("--expected-games", type=int)
    a = ap.parse_args()
    with open(a.log, errors="replace") as f:
        games, fatal = parse(f)
    return report(games, fatal, a.expected_games, sys.stdout)


if __name__ == "__main__":
    sys.exit(main())
