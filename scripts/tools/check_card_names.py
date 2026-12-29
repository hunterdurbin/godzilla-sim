#!/usr/bin/env python3
"""The UI names a card through CardNames, never by its raw English name.

Two patterns fail (hunterdurbin/godzilla-sim-issue-tracker#320):
- the name's translation key, `CARD_%s_NAME`, in any script under scripts/ or
  scenes/ but scripts/localization/card_names.gd;
- under scenes/, a `name` read (`.get("name"` or `["name"]`) from a variable
  called a card, template, monster or strategy, unless its line passes it to
  `CardNames.of` as the fallback.
Not seen: engine text that already holds the name (CardNames.in_text /
in_label). Strict: no allow-list. Built-in self-test.

Usage: python3 scripts/tools/check_card_names.py
"""
import glob
import os
import re
import sys

import gd_ratchet

HELPER = "scripts/localization/card_names.gd"
KEY_RE = re.compile(r"CARD_%s_NAME")
RAW_RE = re.compile(r'\b\w*(?:card|template|placing|monster|strateg)\w*\s*(?:\.\s*get\(\s*"name"|\[\s*"name"\s*\])', re.I)


def problem(path, line):
    """Why `line` (comments stripped) of `path` fails, or None."""
    if path != HELPER and KEY_RE.search(line):
        return "builds the card-name key; use CardNames.of"
    if path.startswith("scenes/") and RAW_RE.search(line) and "CardNames.of(" not in line:
        return "reads a card's raw English name; use CardNames.of"
    return None


def self_test():
    cases = (
        ("scenes/a.gd", 'x = tr("CARD_%s_NAME" % id)', True),
        ("scripts/a.gd", 'x = tr("CARD_%s_NAME" % id)', True),
        (HELPER, 'const _KEY_FMT := "CARD_%s_NAME"', False),
        ("scenes/a.gd", 'x = tr("CARD_%s_DESC" % id)', False),
        ("scenes/a.gd", 'l.text = card.get("name", "?")', True),
        ("scenes/a.gd", 'l.text = _placing["name"]', True),
        ("scenes/a.gd", 'l.text = CardNames.of(id, card_data.get("name", ""))', False),
        ("scenes/a.gd", 'l.text = entry["name"]', False),
        ("scripts/effects/a.gd", 'if card.get("name", "") == "Rodan":', False),
    )
    ok = True
    for path, line, want in cases:
        if bool(problem(path, line)) != want:
            print("SELF-TEST mismatch: %s: %s" % (path, line))
            ok = False
    return ok


def main():
    if not self_test():
        return 1
    failed = False
    paths = [os.path.relpath(p, gd_ratchet.ROOT) for top in ("scripts", "scenes")
             for p in glob.glob(os.path.join(gd_ratchet.ROOT, top, "**", "*.gd"), recursive=True)]
    for path in sorted(paths):
        for number, line in enumerate(gd_ratchet.read_lines(path), 1):
            why = problem(path, line)
            if why:
                print("CARD NAME  %s:%d: %s" % (path, number, why))
                failed = True
    if failed:
        return 1
    print("check_card_names.py: OK (%d scripts)" % len(paths))
    return 0


if __name__ == "__main__":
    sys.exit(main())
