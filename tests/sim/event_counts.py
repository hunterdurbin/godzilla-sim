#!/usr/bin/env python3
"""Compare the [SimEvents] rule-event counts of a base and a head sim log,
plus the [SimEffects] ability counts and the [SimPassives] passive counts.

Usage: event_counts.py <base.log> <head.log> <table_out>

Writes every event to <table_out> as `name  base -> head` (sorted; "-" for
a name that side's tree does not have), then prints to stdout:
  `name base -> head (+d)`     a count that moved (both trees have the name),
                               with its delta
  `(added) name head`          only head's tree has it (a new signal / token)
  `(removed) name base`        only base's tree has it
Exit status: 0 = no count moved (added / removed names are informational);
1 = some count moved other than a log token type's; 2 = no comparison: a
log without a [SimEvents] line (a run that died early, or a harness that
predates it) or one that does not parse; 3 = only `log:*` counts moved
(run_sim_diff.sh's log-only verdict when nothing else differs).

An event is a GameEvents signal emission (`monster_countered`) or a log
token type (`log:burst_played`); each tree seeds every name it can emit at
0 (tests/sim/bot_simulation_runner.gd `_event_counts`). Use the table to
show a path ran: identical [SimResult] lines with `log:burst_played` at 0
say nothing about a Burst change.

Each card's [SimEffects] count (how many times its abilities started
resolving) joins as `ability:<card_id>`, a missing card counting 0. An
engine rule change that alters how often abilities trigger (Q381 per-point
Rage triggers) moves these counts even when no card script changed; when
they stay put, the run never reached the rule. A side whose [SimEffects]
line is missing or `unavailable` contributes no ability counts.

Likewise each card's [SimPassives] count (how many times one of its passive
effects was applied and changed an outcome: a counter term, a play's rank
modifier, a protection / replacement / block) joins as `passive:<card_id>`,
compared only when both sides report one (a base older than the signal
prints `unavailable`).
"""
import sys


# Per-card count lines -> the name prefix they join the table under.
PER_CARD = {"[SimEffects]": "ability:", "[SimPassives]": "passive:"}
# Log token types: a count that moves only among these is a log-only diff.
LOG_PREFIX = "log:"


def counts(path):
    """(events, {prefix: per-card counts or None when unavailable})."""
    events, per_card = None, {prefix: None for prefix in PER_CARD.values()}
    with open(path, encoding="utf-8", errors="replace") as log:
        for line in log:
            if line.startswith("[SimEvents]"):
                events = {k: int(v) for k, v in (p.rsplit("=", 1) for p in line.split()[1:])}
                continue
            tag = line.split(" ", 1)[0].strip()
            if tag in PER_CARD:
                parts = line.split()[1:]
                if parts != ["unavailable"]:
                    prefix = PER_CARD[tag]
                    per_card[prefix] = {prefix + k: int(v) for k, v in (p.rsplit("=", 1) for p in parts)}
    return events, per_card


def main():
    if len(sys.argv) != 4:
        print(__doc__, file=sys.stderr)
        return 2
    try:
        (base, base_cards), (head, head_cards) = counts(sys.argv[1]), counts(sys.argv[2])
    except (OSError, ValueError) as err:
        print("event_counts.py: %s" % err, file=sys.stderr)
        return 2
    missing = [side for side, c in (("base", base), ("head", head)) if c is None]
    if missing:
        print("event_counts.py: no [SimEvents] line in %s log" % " and ".join(missing), file=sys.stderr)
        return 2

    # Per-card counts have no seeded names: a card absent on one side
    # counted 0 there. Compared only when both sides report the line.
    for prefix in PER_CARD.values():
        base_c, head_c = base_cards[prefix], head_cards[prefix]
        if base_c is None or head_c is None:
            continue
        for name in set(base_c) | set(head_c):
            base[name] = base_c.get(name, 0)
            head[name] = head_c.get(name, 0)

    def fmt(side, name):
        return str(side[name]) if name in side else "-"

    names = sorted(set(base) | set(head))
    with open(sys.argv[3], "w", encoding="utf-8") as table:
        for name in names:
            table.write("%-40s %6s -> %s\n" % (name, fmt(base, name), fmt(head, name)))
    moved = set()
    for name in names:
        if name not in base:
            print("(added) %s %d" % (name, head[name]))
        elif name not in head:
            print("(removed) %s %d" % (name, base[name]))
        elif base[name] != head[name]:
            print("%s %d -> %d (%+d)" % (name, base[name], head[name], head[name] - base[name]))
            moved.add(name)
    if not moved:
        return 0
    return 3 if all(name.startswith(LOG_PREFIX) for name in moved) else 1


if __name__ == "__main__":
    sys.exit(main())
