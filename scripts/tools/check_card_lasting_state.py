#!/usr/bin/env python3
"""Per-card effect scripts keep no lasting-modifier state of their own.

An "until end of turn" / "this turn" / "for the rest of the turn" modifier
is the engine's: the card script calls EffectHandler.apply_lasting_modifier,
and LastingModifier stores it on the card, applies it, logs it and ends it
(hunterdurbin/godzilla-sim-issue-tracker#129; CLAUDE.md "Card scripts
express intent; the engine enforces rules"). A script that keeps the value
itself leaks it (one effect instance serves every copy of the card for both
players), never logs it -- its ability reads "(no effect)" -- and has to
expire it by hand.

Flags, under scripts/effects/<set>/ (the per-card directories):
  member  -- a script-level `var` (state on the shared effect instance);
  stamp   -- a card-dict write on a line that reads `turn_number` (per-copy
             state stamped with the turn, expired by hand).
ALLOWED keeps the exceptions, keyed `<file>::<kind>`, each with its reason.
The check also fails on an ALLOWED entry that no longer occurs, so the list
only shrinks.

Usage: python3 scripts/tools/check_card_lasting_state.py
"""
import re
import sys

import gd_ratchet

MEMBER_RE = re.compile(r"^(?:static\s+)?var\s+\w+")
STAMP_RE = re.compile(r"\]\s*=[^=].*\bturn_number\b")
# "<file>::<kind>" -> why the card script keeps the state itself.
ALLOWED = {
    "scripts/effects/epr/epr_016.gd::stamp":
        "arms a delayed trigger, not a modifier: \"If you do, <Destroy> this card"
        " at the beginning of the end phase\" is armed by this copy's own"
        " counter-phase ability that turn; ability_applies gates on the stamp,"
        " which is per copy on the card dict",
}


def kinds_in(path, lines):
    """(key, location) per flagged line of `lines` (comments stripped)."""
    for i, line in enumerate(lines, 1):
        if MEMBER_RE.match(line):
            yield "%s::member" % path, "%s:%d" % (path, i)
        elif STAMP_RE.search(line):
            yield "%s::stamp" % path, "%s:%d" % (path, i)


def self_test():
    cases = {
        "var _bonus_cp: int = 0": ["f.gd::member"],
        "static var _seen := {}": ["f.gd::member"],
        "\tvar local := 1": [],
        "\tctx.card_data[KEY] = ctx.game_state.turn_number": ["f.gd::stamp"],
        "\tif int(ctx.card_data.get(KEY, -1)) == ctx.game_state.turn_number:": [],
        "\tctx.card_data[LINK_KEY] = str(token.get(\"id\", \"\"))": [],
        "const KEY := \"x\"": [],
    }
    bad = []
    for src, expect in cases.items():
        got = [k for k, _loc in kinds_in("f.gd", [gd_ratchet.strip_comment(src)])]
        if got != expect:
            bad.append("%r -> %r (want %r)" % (src, got, expect))
    for b in bad:
        print("SELF-TEST mismatch: " + b)
    return not bad


def main():
    if not self_test():
        return 1
    found = {}
    for path in gd_ratchet.card_scripts():
        for key, loc in kinds_in(path, gd_ratchet.read_lines(path)):
            found.setdefault(key, []).append(loc)
    new = sorted(k for k in found if k not in ALLOWED)
    stale = sorted(k for k in ALLOWED if k not in found)
    for key in new:
        print("CARD SCRIPT LASTING STATE  %s  (%s)" % (key, ", ".join(found[key])))
    for key in stale:
        print("STALE ALLOWED entry        %s  (remove it from check_card_lasting_state.py)" % key)
    if new:
        print("\nA lasting modifier is EffectHandler.apply_lasting_modifier (scripts/effects/"
              "PRIMITIVES.md); other per-copy state goes on the card dict without a turn stamp"
              " the script expires itself. An exception goes in ALLOWED with its reason.")
    if new or stale:
        return 1
    print("check_card_lasting_state.py: OK (%d allowed)" % len(ALLOWED))
    return 0


if __name__ == "__main__":
    sys.exit(main())
