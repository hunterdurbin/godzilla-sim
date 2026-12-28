#!/usr/bin/env python3
"""The engine writes prompt texts, never finished sentences.

A prompt's player may sit at another machine and read another language, so
the engine passes `STR_` keys, with their values packed by `PromptText.of`,
and the screen that shows one translates it (`PromptText.shown`,
scripts/localization/prompt_text.gd;
hunterdurbin/godzilla-sim-issue-tracker#403). Under scripts/effects/ and
scripts/core/ this fails on:
- a translation: `tr(`, `atr(`, `Loc.t(`, `TranslationServer`, `PromptText.shown(`;
- a `STR_` key literal formatted or joined with other text (`%`, `+`,
  `.format(`, `.replace(`);
- a phase step's label (`_await_confirmation(`, `confirm_step(`) that is a
  literal but no key;
- in a card script (scripts/effects/<set>/), a literal of several words,
  unless it is compared (`==`, `!=`) or a `const`: a card's name.
Not seen: a key kept in a variable and formatted there, and a sentence an
engine module (scripts/effects/*.gd, scripts/core/) writes out. Strict: no
allow-list. Built-in self-test.

Usage: python3 scripts/tools/check_prompt_texts.py
"""
import glob
import os
import re
import sys

import gd_ratchet

LITERAL = r'"(?:[^"\\]|\\.)*"'
TRANSLATES_RE = re.compile(r"(?<![\w.])a?tr\(|\bLoc\.t\(|\bTranslationServer\b|\bPromptText\.shown\(")
KEY = r'&?"STR_[A-Z0-9_]*"\)?'
FINISHES_RE = re.compile(KEY + r"\s*(?:%|\+|\.format\(|\.replace\()|\+\s*" + KEY)
STEP_RE = re.compile(r'\b(?:_await_confirmation|confirm_step)\([^"]*"(?!STR_)')
WORDS_RE = re.compile(r"(?P<compared>[=!]=\s*)?(?P<text>%s)" % LITERAL)


def problem(path, line):
    """Why `line` (comments stripped) of `path` fails, or None."""
    code = re.sub(LITERAL, lambda m: m[0] if m[0].startswith('"STR_') else '""', line)
    if TRANSLATES_RE.search(code):
        return "translates; pass the STR_ key (PromptText)"
    if FINISHES_RE.search(code):
        return "builds a finished text from a STR_ key; use PromptText.of"
    if STEP_RE.search(line):
        return "names a phase step without a STR_ key"
    if path.count("/") == 3 and path.startswith("scripts/effects/") and not line.startswith("const "):
        for m in WORDS_RE.finditer(line):
            if re.search(r"\w\S* +\S", m["text"][1:-1]) and not m["compared"]:
                return "writes text out; add a STR_ key"
    return None


def self_test():
    card = "scripts/effects/ebp01/a.gd"
    engine = "scripts/effects/card_mover.gd"
    core = "scripts/core/turn_manager.gd"
    cases = (
        (card, '\t\ttr("STR_A"))', True),
        (card, '\t\t"STR_A")', False),
        (core, 'x = Loc.t("STR_A")', True),
        (core, 'x = TranslationServer.translate(key)', True),
        (engine, 'x = PromptText.shown(prompt)', True),
        (engine, 'var s := str(1) + get_tr(2)', False),
        (engine, 'x = "STR_A_FMT" % 6', True),
        (engine, 'x = "STR_A" + " " + other', True),
        (engine, 'x = other + "STR_A"', True),
        (engine, 'x = PromptText.of("STR_A_FMT", [n % 2, a + b])', False),
        (core, 'await _await_confirmation("Next Turn", "auto")', True),
        (core, 'await _await_confirmation("STR_A", "auto")', False),
        (core, 'await player_input.confirm_step(pid, "Go", s)', True),
        (card, 'await h.select_zone(0, "Pick a zone")', True),
        (card, 'if card.get("name", "") == "Heat Ray":', False),
        (card, 'const TOWER := "Godzilla Tower"', False),
        (card, 'return "" if a else "x"', False),
        (engine, 'push_error("no such zone")', False),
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
    paths = [os.path.relpath(p, gd_ratchet.ROOT) for top in ("effects", "core")
             for p in glob.glob(os.path.join(gd_ratchet.ROOT, "scripts", top, "**", "*.gd"), recursive=True)]
    for path in sorted(paths):
        for number, line in enumerate(gd_ratchet.read_lines(path), 1):
            why = problem(path, line)
            if why:
                print("%s:%d: %s: %s" % (path, number, why, line.strip()))
                failed = True
    print("prompt texts: %s" % ("FAIL" if failed else "OK (%d files)" % len(paths)))
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
