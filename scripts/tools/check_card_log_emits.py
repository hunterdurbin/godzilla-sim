#!/usr/bin/env python3
"""Per-card effect scripts write no game-log lines.

Every game event is logged at the engine level -- EffectHandler primitives,
TurnManager, the phase and action resolvers -- never in a card script
(hunterdurbin/godzilla-sim-issue-tracker#123 row 20; CLAUDE.md "Card scripts
express intent; the engine enforces rules"). A card script that emits its
own line duplicates what a primitive already logs, or logs an event other
cards doing the same thing leave unlogged: add the line to the primitive.

Flags every `log_message.emit(` under scripts/effects/<set>/ (the per-card
directories; the modules in scripts/effects/*.gd are the engine). ALLOWED
below keeps the lines that carry card-specific information no primitive
knows, keyed `<file>::<GameLog constructor>`, each with its reason. The
check also fails on an ALLOWED entry that no longer occurs, so the list only
shrinks.

Usage: python3 scripts/tools/check_card_log_emits.py
"""
import re
import sys

import gd_ratchet

EMIT_RE = re.compile(r"\blog_message\s*\.\s*emit\s*\(\s*(?:GameLog\s*\.\s*(\w+))?")
# "<file>::<GameLog constructor>" -> why the card script writes it itself.
ALLOWED = {
    "scripts/effects/ebp04/ebp04_089.gd::inherited_life_milestone":
        "Inherited Life's Rage-card count reaching 15 / 22 / 30 is the card's own"
        " bookkeeping (cards under it); no primitive knows the milestone, and the"
        " line says which payoff the destroys / discards / win that follow are",
}


def keys_in(path, lines):
    """(key, location) per log_message.emit in `lines` (comments stripped;
    the constructor may sit on the next line)."""
    text = "\n".join(gd_ratchet.strip_comment(l) for l in lines)
    for m in EMIT_RE.finditer(text):
        line_no = text.count("\n", 0, m.start()) + 1
        yield "%s::%s" % (path, m.group(1) or "?"), "%s:%d" % (path, line_no)


def self_test():
    cases = {
        "\tctx.effect_handler.log_message.emit(GameLog.foo(1))": ["f.gd::foo"],
        "\tctx.effect_handler.log_message.emit(\n\t\tGameLog.bar(1, 2))": ["f.gd::bar"],
        "\th.log_message.emit(token)": ["f.gd::?"],
        "\tx()  # log_message.emit(GameLog.foo())": [],
        "\tctx.effect_handler.gain_rage(0, 1)": [],
    }
    bad = []
    for src, expect in cases.items():
        got = [k for k, _loc in keys_in("f.gd", src.split("\n"))]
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
        for key, loc in keys_in(path, gd_ratchet.read_lines(path)):
            found.setdefault(key, []).append(loc)
    new = sorted(k for k in found if k not in ALLOWED)
    stale = sorted(k for k in ALLOWED if k not in found)
    for key in new:
        print("CARD SCRIPT LOG LINE  %s  (%s)" % (key, ", ".join(found[key])))
    for key in stale:
        print("STALE ALLOWED entry   %s  (remove it from check_card_log_emits.py)" % key)
    if new:
        print("\nLog the event in the engine primitive the card calls (scripts/effects/README.md"
              " § Per-card scripts); a card-specific line no primitive knows goes in ALLOWED"
              " with its reason.")
    if new or stale:
        return 1
    print("check_card_log_emits.py: OK (%d allowed)" % len(ALLOWED))
    return 0


if __name__ == "__main__":
    sys.exit(main())
