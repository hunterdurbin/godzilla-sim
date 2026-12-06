#!/usr/bin/env python3
"""A <Dominate> automatic ability declares its gate; the engine checks it.

Rules 12.10.1-12.10.2: <Dominate> is a continuous ability that makes its
ability active only while your invading monster is in the same zone as, or
ahead of, the opponent's. On an automatic ability that decides whether the
ability triggers (10.6.2); once in standby it resolves even if Dominate stops
holding (10.6.7). The card declares it as TRIGGER_FILTERS
`"<method>": {..., "dominate": true}` and EffectModule.has_trigger checks
it when the trigger condition occurs (ADR 0004,
hunterdurbin/godzilla-sim-issue-tracker#76).

Reads every card in scripts/cards/sets/card_set_*.gd and flags:
  - a per-card script (scripts/effects/<set>/*.gd) calling `is_dominate(`
    inside an automatic-ability method (`func on_*`, `phase_start_applies`):
    a resolution-time re-check of the gate;
  - a card whose text has an automatic <Dominate> ability ("<Dominate>"
    followed by a trigger keyword such as <Enter>, or by "When", "Whenever",
    "Each time" or "At the beginning/end of") whose per-card script does not
    declare `"dominate": true`;
  - a per-card script declaring `"dominate"` that no card with an automatic
    <Dominate> ability uses.
Continuous <Dominate> abilities (modifiers, play-rank reductions) keep
reading `ctx.is_dominate()` in their query virtuals and are not flagged. Not
covered: a helper called from an `on_*` method reading `is_dominate()`, a
condition written between <Dominate> and the trigger words, and a declaration
on the wrong method of a script (the declaration is checked per script).
No allow-list. Built-in self-test.

Usage: python3 scripts/tools/check_card_dominate_gate.py
"""
import glob
import os
import re
import sys

from gd_ratchet import SETS_DIR, card_scripts, cards_in, read_lines

FUNC_RE = re.compile(r"^(?:static\s+)?func\s+(\w+)")
AUTOMATIC_FUNC_RE = re.compile(r"^(on_\w+|phase_start_applies)$")
IS_DOMINATE_RE = re.compile(r"\bis_dominate\s*\(")
DECLARES_RE = re.compile(r'"dominate"\s*:')
DOMINATE = "<Dominate>"
TRIGGER_TAGS = ("<Enter>", "<When Invading>", "<When invading>", "<Crush>", "<Revenge>")
TRIGGER_WORDS_RE = re.compile(r"(At the (beginning|end) of|When|Whenever|Each time)\b")
# "When ... would ..." is a replacement effect (10.2.1.3), not an automatic ability.
REPLACEMENT_RE = re.compile(r"When\b[^,.]*\bwould\b")
LEADING_TAG_RE = re.compile(r"^<[^>]+>\s*")


def resolution_checks(path, lines):
    """`is_dominate(` inside an automatic-ability method body."""
    func = None
    for i, line in enumerate(lines, 1):
        m = FUNC_RE.match(line)
        if m:
            func = m.group(1)
        if func and AUTOMATIC_FUNC_RE.match(func) and IS_DOMINATE_RE.search(line):
            yield "%s:%d  %s" % (path, i, line.strip())


def has_automatic_dominate(description):
    """Whether any <Dominate> in the text heads an automatic ability."""
    for part in description.split(DOMINATE)[1:]:
        after = part.lstrip()
        # Skip non-trigger tags between (<Dominate> <Opponent's Turn> At ...).
        while not after.startswith(TRIGGER_TAGS) and LEADING_TAG_RE.match(after):
            after = LEADING_TAG_RE.sub("", after, count=1)
        if after.startswith(TRIGGER_TAGS):
            return True
        if TRIGGER_WORDS_RE.match(after) and not REPLACEMENT_RE.match(after):
            return True
    return False


def gate_violations(cards, declares):
    """cards: [(id, script, description)]; declares: {script: bool}."""
    found = []
    gated = set()
    for card_id, script, desc in cards:
        if script is None or not has_automatic_dominate(desc):
            continue
        gated.add(script)
        if script in declares and not declares[script]:
            found.append('%s (%s): automatic <Dominate> ability, but no TRIGGER_FILTERS "dominate": true'
                         % (card_id, script))
    for script, declared in sorted(declares.items()):
        if declared and script not in gated:
            found.append('%s: declares "dominate" but no card using it has an automatic <Dominate> ability'
                         % script)
    return found


def self_test():
    bad = []
    p = "scripts/effects/esd04/esd04_001.gd"
    cases = {
        "func on_phase_start(ctx, _p) -> void:\n\tif not ctx.is_dominate():\n\t\treturn": True,
        "func on_enter(ctx) -> void:\n\tif ctx.is_dominate():\n\t\tawait ctx.mill(3)": True,
        "func phase_start_applies(ctx, _p) -> bool:\n\treturn ctx.is_dominate()": True,
        "func get_counter_power_modifier(ctx) -> int:\n\treturn 3000 if ctx.is_dominate() else 0": False,
        "func bot_can_fulfill_on_enter(o, p) -> bool:\n\treturn o.monster_zone >= p.monster_zone": False,
        "func on_enter(ctx) -> void:\n\tawait ctx.mill(3)\n\nfunc get_x(ctx) -> int:\n\treturn int(ctx.is_dominate())": False,
    }
    bad += [src for src, expect in cases.items()
            if bool(list(resolution_checks(p, src.split("\n")))) != expect]
    texts = {
        "<Dominate> At the beginning of your end phase, draw 1.": True,
        "<Opponent’s Turn> <Dominate> At the beginning of the counter phase, destroy.": True,
        "<Dominate> <Enter> Send the top 3 cards.": True,
        "<Dominate> Whenever you draw, gain Rage.": True,
        "<Dominate> This card gains +3,000 counter power.": False,
        "<Dominate> If your monster card invaded this turn, you may play this card.": False,
        "<Enter> Draw 1.\\n<Dominate> This card gains +3000 counter power.": False,
        "<Dominate> <Opponent’s Turn> At the beginning of the counter phase, draw 1.": True,
        "<Dominate> When this card would be <Destroy>ed, discard 1 instead.": False,
    }
    bad += [t for t, expect in texts.items() if has_automatic_dominate(t) != expect]
    cards = [("A-1", "s/a.gd", "<Dominate> <Enter> Mill 3."),
             ("A-2", "s/b.gd", "<Dominate> This card gains +3000 counter power."),
             ("A-3", "s/c.gd", "<Dominate> When X, do Y.")]
    got = gate_violations(cards, {"s/a.gd": False, "s/b.gd": True, "s/c.gd": True})
    if len(got) != 2 or "A-1" not in got[0] or "s/b.gd" not in got[1]:
        bad.append("gate_violations: %r" % got)
    for b in bad:
        print("SELF-TEST mismatch: " + b)
    return not bad


def main():
    if not self_test():
        return 1
    found = []
    declares = {}
    for path in card_scripts():
        lines = read_lines(path)
        found.extend("is_dominate() re-checked in an automatic ability  " + v
                     for v in resolution_checks(path, lines))
        declares[path.replace(os.sep, "/")] = any(DECLARES_RE.search(l) for l in lines)
    cards = []
    for set_file in sorted(glob.glob(os.path.join(SETS_DIR, "card_set_*.gd"))):
        with open(set_file, encoding="utf-8") as fh:
            cards.extend(cards_in(fh.read()))
    found.extend(gate_violations(cards, declares))
    for v in found:
        print(v)
    if found:
        print('\nAn automatic <Dominate> ability declares TRIGGER_FILTERS "dominate": true'
              " on its method; EffectModule.has_trigger checks it when the ability"
              " triggers, and the script does not re-check is_dominate() (12.10.1,"
              " 10.6.7; ADR 0004, hunterdurbin/godzilla-sim-issue-tracker#76).")
        return 1
    gated = sum(1 for d in declares.values() if d)
    print("card <Dominate> gates: OK (%d scripts declare it; no automatic ability"
          " re-checks is_dominate())" % gated)
    return 0


if __name__ == "__main__":
    sys.exit(main())
