#!/usr/bin/env python3
"""No `1 - <player id>` seat arithmetic in scripts/effects/.

`1 - pid` names "the other player" only at a Head-to-head table. At an All
Together table (three or more seats) it reads a wrong seat, or a negative
index that wraps to the last one. The effects engine names opponents through
GameState instead: get_opponents(pid) for every opponent (the `*opponent*`
hooks and watchers apply to every one:
hunterdurbin/godzilla-sim-issue-tracker#211 row 13), opponent_pool for "your
opponent", previous_player / next_player for a seat by position.

Flags, in every scripts/effects/**/*.gd file (comments stripped), a `1 - x`
whose x is a player id and that does not continue an arithmetic
expression. A player id is a name (its last dotted part) that is `id`, ends
in `_id`, is a one-letter prefix and `id` (`lid`, `oid`, `pid`), or ends in
`pid` or `player`; `valid`, `width` or `grid` are not. A line
that is documented Head-to-head-only code carries the marker comment
`# Head-to-head only` and is skipped. Built-in pattern self-test.

Usage: python3 scripts/tools/check_effects_seat_arithmetic.py
"""
import os
import re
import sys

from gd_ratchet import EFFECTS_DIR, ROOT, strip_comment

MARKER = "# Head-to-head only"
# `1 - x`, not after an operand or operator (so `size - 1 - i` is not one).
SEAT_RE = re.compile(r"(?<![\w.)\]+\-*/%])\s*\b1\s*-\s*([A-Za-z_][\w.]*)")
# A player id: `id`, `*_id`, a one-letter prefix + `id` (`lid`, `oid`), or
# `*pid` / `*player`; matched against the name's end (`a.b.player_id`).
PLAYER_RE = re.compile(r"((?:^|[._])[A-Za-z]?id|pid|player)$")


def is_seat_arithmetic(code):
    for m in SEAT_RE.finditer(code):
        start = m.start()
        before = code[:start].rstrip()
        if before and before[-1] in "+-*/%":
            continue
        if PLAYER_RE.search(m.group(1)):
            return True
    return False


def violations(path, lines):
    for i, line in enumerate(lines, 1):
        if MARKER in line:
            continue
        if is_seat_arithmetic(strip_comment(line)):
            yield "%s:%d  %s" % (path, i, line.strip())


def effects_files():
    for dirpath, _dirs, files in os.walk(EFFECTS_DIR):
        for f in sorted(files):
            if f.endswith(".gd"):
                yield os.path.relpath(os.path.join(dirpath, f), ROOT)


def self_test():
    p = "scripts/effects/x.gd"
    cases = {
        "\tvar opponent_id: int = 1 - player_id": True,
        "\treturn q.in_counter_view(1 - pid, query)": True,
        "\tvar o := players[1-pid]": True,
        "\tx(1 - ctx.owner.player_id)": True,
        "\tf(a, 1 - destroyed_player_id)": True,
        "\tvar oid: int = 1 - lid": True,
        "\tvar other := 1 - id": True,
        "\tvar other := 1 - self.oid": True,
        "\tvar r := 1 - valid": False,
        "\tvar r := 1 - width": False,
        "\tvar r := 1 - grid": False,
        "\tindices.append(hand_size - 1 - i)": False,
        "\tvar n := count + 1 - player_id": False,
        "\tvar r := 1 - ratio": False,
        "\t# 1 - player_id in a comment": False,
        "\tvar o := players[1 - pid]  # Head-to-head only": False,
        "\tvar o := players[game_state.previous_player(pid)]": False,
    }
    bad = [src for src, expect in cases.items() if bool(list(violations(p, [src]))) != expect]
    for b in bad:
        print("SELF-TEST mismatch: " + b)
    return not bad


def main():
    if not self_test():
        return 1
    found = []
    count = 0
    for path in effects_files():
        count += 1
        with open(os.path.join(ROOT, path), encoding="utf-8") as fh:
            found.extend(violations(path, [line.rstrip("\n") for line in fh]))
    for v in found:
        print("SEAT ARITHMETIC  " + v)
    if found:
        print("\n`1 - pid` is the other player only at Head-to-head. Use"
              " GameState.get_opponents / opponent_pool / previous_player"
              " (hunterdurbin/godzilla-sim-issue-tracker#211 row 13), or mark"
              " documented Head-to-head-only code with `%s`." % MARKER)
        return 1
    print("effects seat arithmetic: OK (%d files, no `1 - <player id>`)" % count)
    return 0


if __name__ == "__main__":
    sys.exit(main())
