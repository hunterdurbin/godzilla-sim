#!/usr/bin/env python3
"""A card whose text has "Then," performs rule actions there (5.20.1.1).

Rule 5.20.1.1: while resolving an effect that contains the text "Then,",
rule actions (11) are performed once when "Then," is reached. A card script
expresses that with `ctx.effect_handler.reach_then()` at that point
(hunterdurbin/godzilla-sim-issue-tracker#73).

Reads every card in scripts/cards/sets/card_set_*.gd and flags:
  - a card whose description contains "Then," and whose effect_script calls
    `reach_then(` fewer times than the text says "Then,";
  - a card whose description contains "Then," and whose effect_script names
    no per-card script under scripts/effects/<set>/;
  - an effect script calling `reach_then(` that no card with "Then," in its
    description uses (5.20 applies to that text only).
A card with "Then," and no effect script yet is skipped: its script must call
`reach_then()` when written, and this check then holds it to that.

Usage: python3 scripts/tools/check_card_then_rule.py
"""
import os
import re
import sys

from gd_ratchet import ROOT, card_scripts, read_lines, strip_comment

SETS_DIR = os.path.join(ROOT, "scripts", "cards", "sets")
ID_RE = re.compile(r'^\s*"id"\s*:\s*"([^"]+)"', re.M)
SCRIPT_RE = re.compile(r'"effect_script"\s*:\s*"res://([^"]+)"')
DESC_RE = re.compile(r'"description"\s*:\s*"((?:[^"\\]|\\.)*)"')
CALL_RE = re.compile(r"\breach_then\s*\(")
THEN = "Then,"


def cards_in(text):
    """(id, effect_script path or None, description) per card entry: an entry
    runs from its "id" line to the next one."""
    starts = [m for m in ID_RE.finditer(text)]
    for i, m in enumerate(starts):
        end = starts[i + 1].start() if i + 1 < len(starts) else len(text)
        chunk = text[m.start():end]
        script = SCRIPT_RE.search(chunk)
        desc = DESC_RE.search(chunk)
        yield (m.group(1), script.group(1) if script else None,
               desc.group(1) if desc else "")


def count_reach_then(lines):
    """reach_then( calls in comment-stripped lines (read_lines strips them)."""
    return sum(len(CALL_RE.findall(l)) for l in lines)


def violations(cards, script_calls):
    """cards: [(id, script, description)]; script_calls: {script: call count}."""
    then_scripts = set()
    found = []
    for card_id, script, desc in cards:
        if THEN not in desc or script is None:
            continue
        then_scripts.add(script)
        if script not in script_calls:
            found.append('%s (%s): text has "Then," but its effect_script is not a per-card script'
                         % (card_id, script))
        elif script_calls[script] < desc.count(THEN):
            found.append('%s (%s): text says "Then," %d time(s), the script calls reach_then() %d'
                         % (card_id, script, desc.count(THEN), script_calls[script]))
    for script, calls in sorted(script_calls.items()):
        if calls and script not in then_scripts:
            found.append('%s: calls reach_then() but no card using it has "Then," in its text'
                         % script)
    return found


def self_test():
    text = ('\t{\n\t\t"id": "A-001",\n\t\t"effect_script": "res://s/a.gd",\n'
            '\t\t"description": "Do X. Then, do Y."\n\t},\n'
            '\t{\n\t\t"id": "A-002",\n\t\t"description": "Do X. Then, do \\"Y\\"."\n\t},\n'
            '\t{\n\t\t"id": "A-003",\n\t\t"description": "Do X.",\n'
            '\t\t"effect_script": "res://s/c.gd"\n\t},\n')
    cards = list(cards_in(text))
    ok = cards == [("A-001", "s/a.gd", "Do X. Then, do Y."),
                   ("A-002", None, 'Do X. Then, do \\"Y\\".'),
                   ("A-003", "s/c.gd", "Do X.")]
    cases = [
        ({"s/a.gd": 1, "s/c.gd": 0}, 0),
        ({"s/a.gd": 0, "s/c.gd": 0}, 1),
        ({"s/a.gd": 1, "s/c.gd": 1}, 1),
        ({"s/c.gd": 0}, 1),
    ]
    for calls, expect in cases:
        if len(violations(cards, calls)) != expect:
            ok = False
            print("SELF-TEST mismatch: %r" % calls)
    two = [("B-001", "s/b.gd", "X. Then, Y. Then, Z.")]
    if len(violations(two, {"s/b.gd": 1})) != 1 or violations(two, {"s/b.gd": 2}):
        ok = False
        print("SELF-TEST mismatch: two \"Then,\" clauses")
    if count_reach_then([strip_comment("\tctx.effect_handler.reach_then()")]) != 1 \
            or count_reach_then([strip_comment("\t# ctx.effect_handler.reach_then()")]) != 0:
        ok = False
        print("SELF-TEST mismatch: comment handling")
    if not ok:
        print("SELF-TEST failed")
    return ok


def main():
    if not self_test():
        return 1
    cards = []
    for fname in sorted(os.listdir(SETS_DIR)):
        if fname.startswith("card_set_") and fname.endswith(".gd"):
            with open(os.path.join(SETS_DIR, fname), encoding="utf-8") as f:
                cards.extend(cards_in(f.read()))
    script_calls = {}
    for path in card_scripts():
        # card_scripts() yields repo-relative paths already.
        script_calls[path.replace(os.sep, "/")] = count_reach_then(read_lines(path))
    found = violations(cards, script_calls)
    for v in found:
        print(v)
    if found:
        print('\nRule 5.20.1.1: an effect with "Then," performs rule actions when it'
              " reaches that text — call ctx.effect_handler.reach_then() there, and"
              " only there (scripts/effects/README.md).")
        return 1
    n = sum(1 for _, s, d in cards if THEN in d and s is not None)
    print('card "Then," rule: OK (%d scripted cards with "Then," call reach_then)' % n)
    return 0


if __name__ == "__main__":
    sys.exit(main())
