#!/usr/bin/env python3
"""A condition keyword on an automatic ability is declared; the engine checks it.

<Dominate> (12.10.1-12.10.2) and <Awakening N> (12.4.1-12.4.2) are continuous
abilities that make their ability active only while a condition on the
invading monsters' zones holds. On an automatic ability that decides whether
the ability triggers (10.3.3, 10.6.2); once in standby it resolves even if the
condition stops holding (10.6.7). The card declares the keyword in
TRIGGER_FILTERS on the ability's method -- `"dominate": true`,
`"awakening": N` (or `{"own_turn": N, "opponent_turn": M}` when one method
carries two <Awakening> abilities that differ by turn) -- and
EffectModule.has_trigger checks it when the trigger condition occurs (ADR 0004;
hunterdurbin/godzilla-sim-issue-tracker#76 and
hunterdurbin/godzilla-sim-issue-tracker#81).

Reads every card in scripts/cards/sets/card_set_*.gd and flags, per keyword:
  - a per-card script (scripts/effects/<set>/*.gd) calling the keyword's
    query (`is_dominate(`, `is_awakening(`) inside an automatic-ability
    method (`func on_*`, `phase_start_applies`,
    `can_play_from_discard_on_monster_played`): a re-check of a gate the engine
    already applied.
    For <Awakening> only in the scripts of cards with an automatic
    <Awakening> ability: `is_awakening(N)` is also the plain "your monster is
    in zone N or beyond" query, which other scripts use at resolution for a
    zone cap (EBP01-015, ESD03-005) or a modal choice (EBP02-071);
  - a card whose text has an automatic ability under the keyword (the
    keyword tag followed by a trigger keyword such as <Enter>, or by "When",
    "Whenever", "Each time" or "At the beginning/end of") whose per-card
    script does not declare it;
  - a per-card script declaring the keyword that no card with such an
    automatic ability uses;
  - for <Awakening>, a script whose declared thresholds differ from the N of
    its card's automatic <Awakening N> abilities;
  - a TRIGGER_FILTERS entry declaring a keyword on a key has_trigger is not
    asked with for an automatic ability (an `on_*` trigger or
    can_play_from_discard_on_monster_played). EffectModule._condition_keywords_pass reads the
    live turn, which only the per-turn "awakening" value uses; the one module
    that evaluates in a counter view (EffectQueries.in_counter_view) asks
    has_trigger of continuous-ability virtuals only, so a keyword there
    would be read in the wrong turn (hunterdurbin/godzilla-sim-issue-tracker#96).
Continuous abilities (modifiers, play-rank reductions, bot hooks) keep
reading `ctx.is_dominate()` / `is_awakening(N)` in their own virtuals and are
not flagged. Not covered: a helper called from an `on_*` method reading the
query, a condition written between the keyword and the trigger words, and a
declaration on the wrong automatic method of a script (thresholds are checked
per script). No allow-list. Built-in self-test.

Usage: python3 scripts/tools/check_card_condition_keyword_gate.py
"""
import glob
import os
import re
import sys

from gd_ratchet import SETS_DIR, card_scripts, cards_in, line_owners, read_lines, strip_comment

AUTOMATIC_FUNC_RE = re.compile(r"^(on_\w+|phase_start_applies|can_play_from_discard_on_monster_played)$")
TRIGGER_TAGS = ("<Enter>", "<When Invading>", "<When invading>", "<Crush>", "<Revenge>")
TRIGGER_WORDS_RE = re.compile(r"(At the (beginning|end) of|When|Whenever|Each time)\b")
# "When ... would ..." is a replacement effect (10.2.1.3), not an automatic ability.
REPLACEMENT_RE = re.compile(r"When\b[^,.]*\bwould\b")
LEADING_TAG_RE = re.compile(r"^<[^>]+>\s*")


class Keyword:
    def __init__(self, key, tag_re, query, example, scoped=False):
        self.key = key
        # The keyword tag in card text; group 1, when present, is its number.
        self.tag_re = re.compile(tag_re)
        self.query_re = re.compile(r"\b%s\s*\(" % query)
        self.query = query
        self.declares_re = re.compile(r'"%s"\s*:' % key)
        self.example = example
        # Re-checks are flagged only in scripts of cards with an automatic
        # ability under the keyword.
        self.scoped = scoped


DOMINATE = Keyword("dominate", r"<Dominate>", "is_dominate", '"dominate": true')
AWAKENING = Keyword("awakening", r"<Awakening ?(\d+)>", "is_awakening", '"awakening": N', scoped=True)
KEYWORDS = (DOMINATE, AWAKENING)
AWAKENING_DECLARED_RE = re.compile(r'"awakening"\s*:\s*(\{[^}]*\}|\d+)')
# The TRIGGER_FILTERS keys EffectModule.has_trigger is asked with for an
# automatic ability (phase_start_applies is called directly, never gated).
GATED_KEY_RE = re.compile(r"^(on_\w+|can_play_from_discard_on_monster_played)$")
# One TRIGGER_FILTERS entry: "method": {...}, one level of nesting inside.
FILTER_ENTRY_RE = re.compile(r'"(\w+)"\s*:\s*\{((?:[^{}]|\{[^{}]*\})*)\}')


def misplaced_declarations(path, lines):
    """TRIGGER_FILTERS entries declaring a condition keyword on a key that
    has_trigger is not asked with for an automatic ability."""
    code = [strip_comment(line) for line in lines]
    for start, line in enumerate(code):
        if not line.startswith("const TRIGGER_FILTERS"):
            continue
        # The dict runs to the brace that closes the one after "=".
        depth, end = 0, start
        for end in range(start, len(code)):
            depth += code[end].count("{") - code[end].count("}")
            if depth <= 0 and "{" in "".join(code[start:end + 1]):
                break
        for i in range(start, end + 1):
            text = code[i].split("=", 1)[1] if i == start else code[i]
            if i == start:
                text = text.strip()[1:]  # the outer brace
            for m in FILTER_ENTRY_RE.finditer(text):
                if any(kw.declares_re.search(m.group(2)) for kw in KEYWORDS) \
                        and not GATED_KEY_RE.match(m.group(1)):
                    yield "%s:%d  %s" % (path, i + 1, lines[i].strip())


def resolution_checks(keyword, path, lines):
    """The keyword's query inside an automatic-ability method body."""
    for i, (line, func) in enumerate(zip(lines, line_owners(lines)), 1):
        if func and AUTOMATIC_FUNC_RE.match(func) and keyword.query_re.search(line):
            yield "%s:%d  %s" % (path, i, line.strip())


def _heads_automatic(after):
    """Whether the text right after a keyword tag starts an automatic ability."""
    after = after.lstrip()
    # Skip non-trigger tags between (<Dominate> <Opponent's Turn> At ...).
    while not after.startswith(TRIGGER_TAGS) and LEADING_TAG_RE.match(after):
        after = LEADING_TAG_RE.sub("", after, count=1)
    if after.startswith(TRIGGER_TAGS):
        return True
    return bool(TRIGGER_WORDS_RE.match(after)) and not REPLACEMENT_RE.match(after)


def automatic_abilities(keyword, description):
    """The numbers (0 for an unnumbered keyword) of the keyword's tags in the
    text that head an automatic ability."""
    found = set()
    tags = list(keyword.tag_re.finditer(description))
    for i, m in enumerate(tags):
        end = tags[i + 1].start() if i + 1 < len(tags) else len(description)
        if _heads_automatic(description[m.end():end]):
            found.add(int(m.group(1)) if m.groups() else 0)
    return found


def declared_thresholds(lines):
    """The <Awakening> thresholds a script's TRIGGER_FILTERS declare."""
    found = set()
    for line in lines:
        for m in AWAKENING_DECLARED_RE.finditer(line):
            found.update(int(n) for n in re.findall(r"\d+", m.group(1)))
    return found


def gate_violations(keyword, cards, declares, thresholds=None):
    """cards: [(id, script, description)]; declares: {script: bool};
    thresholds: {script: set(int)} for a numbered keyword."""
    found = []
    gated = {}
    for card_id, script, desc in cards:
        if script is None:
            continue
        numbers = automatic_abilities(keyword, desc)
        if not numbers:
            continue
        gated.setdefault(script, set()).update(numbers)
        if script in declares and not declares[script]:
            found.append("%s (%s): automatic <%s> ability, but no TRIGGER_FILTERS %s"
                         % (card_id, script, keyword.key.capitalize(), keyword.example))
    for script, declared in sorted(declares.items()):
        if declared and script not in gated:
            found.append('%s: declares "%s" but no card using it has an automatic <%s> ability'
                         % (script, keyword.key, keyword.key.capitalize()))
        elif declared and thresholds is not None and thresholds.get(script, set()) != gated[script]:
            found.append('%s: declares "%s" %s, but its card text has %s'
                         % (script, keyword.key, sorted(thresholds.get(script, set())),
                            sorted(gated[script])))
    return found


def self_test():
    bad = []
    p = "scripts/effects/esd04/esd04_001.gd"
    cases = {
        (DOMINATE, "func on_phase_start(ctx, _p) -> void:\n\tif not ctx.is_dominate():\n\t\treturn"): True,
        (DOMINATE, "func on_enter(ctx) -> void:\n\tif ctx.is_dominate():\n\t\tawait ctx.mill(3)"): True,
        (DOMINATE, "func phase_start_applies(ctx, _p) -> bool:\n\treturn ctx.is_dominate()"): True,
        (DOMINATE, "func get_counter_power_modifier(ctx) -> int:\n\treturn 3000 if ctx.is_dominate() else 0"): False,
        (DOMINATE, "func bot_can_fulfill_on_enter(o, p) -> bool:\n\treturn o.monster_zone >= p.monster_zone"): False,
        (DOMINATE, "func on_enter(ctx) -> void:\n\tawait ctx.mill(3)\n\nfunc get_x(ctx) -> int:\n\treturn int(ctx.is_dominate())"): False,
        (AWAKENING, "func on_enter(ctx) -> void:\n\tif not ctx.is_awakening(6):\n\t\treturn"): True,
        (AWAKENING, "func bot_can_fulfill_on_enter(o, _p) -> bool:\n\treturn o.is_awakening(6)"): False,
        (AWAKENING, "func can_play_from_discard_on_monster_played(ctx) -> bool:\n\treturn ctx.is_awakening(4)"): True,
        (AWAKENING, "func get_counter_power_modifier(ctx) -> int:\n\treturn 3000 if ctx.is_awakening(4) else 0"): False,
        # #101: top-level code after an automatic-ability method is not in it.
        (DOMINATE, "func on_enter(ctx) -> void:\n\tpass\n\nvar gate := func(ctx): return ctx.is_dominate()"): False,
        (DOMINATE, "func get_x(ctx) -> int:\n\treturn 0\n\n@warning_ignore(\"x\") func on_enter(ctx) -> void:\n"
                   "\tif ctx.is_dominate():\n\t\treturn"): True,
        (DOMINATE, "func get_x(ctx) -> int:\n\treturn 0\n\n@warning_ignore(\"x\")\nfunc on_enter(ctx) -> void:\n"
                   "\tif ctx.is_dominate():\n\t\treturn"): True,
    }
    bad += [src for (kw, src), expect in cases.items()
            if bool(list(resolution_checks(kw, p, src.split("\n")))) != expect]
    texts = {
        (DOMINATE, "<Dominate> At the beginning of your end phase, draw 1."): {0},
        (DOMINATE, "<Opponent’s Turn> <Dominate> At the beginning of the counter phase, destroy."): {0},
        (DOMINATE, "<Dominate> <Enter> Send the top 3 cards."): {0},
        (DOMINATE, "<Dominate> Whenever you draw, gain Rage."): {0},
        (DOMINATE, "<Dominate> This card gains +3,000 counter power."): set(),
        (DOMINATE, "<Dominate> If your monster card invaded this turn, you may play this card."): set(),
        (DOMINATE, "<Enter> Draw 1.\\n<Dominate> This card gains +3000 counter power."): set(),
        (DOMINATE, "<Dominate> <Opponent’s Turn> At the beginning of the counter phase, draw 1."): {0},
        (DOMINATE, "<Dominate> When this card would be <Destroy>ed, discard 1 instead."): set(),
        (AWAKENING, "<Awakening6> <Enter> Draw 2 cards, then discard 2 cards."): {6},
        (AWAKENING, "<Awakening 8> At the beginning of your counter phase, discard."): {8},
        (AWAKENING, "<Awakening4> This card gains +3000 counter power."): set(),
        (AWAKENING, "<Awakening8> <Enter> Rage +1.\\n<Awakening8> This card gains +5000 counter power."): {8},
        (AWAKENING, "<Opponent’s Turn> <Awakening4> At the beginning of the counter phase, rage.\\n"
                    "<Awakening8> At the beginning of your counter phase, rage."): {4, 8},
        (AWAKENING, "・ <Awakening6> <Destroy> 2 of your opponent's rank 6 or lower battle cards."): set(),
        (AWAKENING, "<Your Turn> <Awakening4> When your monster card is played, play this."): {4},
    }
    bad += [t for (kw, t), expect in texts.items() if automatic_abilities(kw, t) != expect]
    if declared_thresholds(['\t"on_x": {"phase": 3, "awakening": {"own_turn": 8, "opponent_turn": 4}},']) != {4, 8}:
        bad.append("declared_thresholds: dict form")
    cards = [("A-1", "s/a.gd", "<Dominate> <Enter> Mill 3."),
             ("A-2", "s/b.gd", "<Dominate> This card gains +3000 counter power."),
             ("A-3", "s/c.gd", "<Dominate> When X, do Y.")]
    got = gate_violations(DOMINATE, cards, {"s/a.gd": False, "s/b.gd": True, "s/c.gd": True})
    if len(got) != 2 or "A-1" not in got[0] or "s/b.gd" not in got[1]:
        bad.append("gate_violations dominate: %r" % got)
    cards = [("B-1", "s/a.gd", "<Awakening6> <Enter> Draw 2."),
             ("B-2", "s/b.gd", "<Awakening4> <Enter> Draw 1."),
             ("B-3", "s/c.gd", "<Awakening8> At the beginning of your end phase, draw 1.")]
    got = gate_violations(AWAKENING, cards, {"s/a.gd": True, "s/b.gd": True, "s/c.gd": False},
                          {"s/a.gd": {6}, "s/b.gd": {6}})
    if len(got) != 2 or "B-3" not in got[0] or "s/b.gd" not in got[1]:
        bad.append("gate_violations awakening: %r" % got)
    filters = ["const TRIGGER_FILTERS = {",
               '\t"on_phase_start": {"phase": 3, "awakening": {"own_turn": 8, "opponent_turn": 4}},',
               '\t"get_counter_power_modifier": {"dominate": true},',
               '\t"can_monster_advance": {"own_turn": true},',
               '\t"can_play_from_discard_on_monster_played": {"awakening": 4},',
               '\t"phase_start_applies": {"dominate": true},',
               '\t"get_threat_level_modifier": {"dominate": true},  # Dominate {threat}',
               "}",
               'const OTHER = {',
               '\t"get_x": {"dominate": true},',
               "}",
               'const TRIGGER_FILTERS = {"get_y": {"awakening": 4}, "on_enter": {"awakening": 6}}',
               'const MORE = {',
               '\t"get_z": {"dominate": true},',
               "}"]
    got = [g.split("  ", 1)[0] for g in misplaced_declarations(p, filters)]
    if got != [p + ":3", p + ":6", p + ":7", p + ":12"]:
        bad.append("misplaced_declarations: %r" % got)
    for b in bad:
        print("SELF-TEST mismatch: %s" % (b,))
    return not bad


def main():
    if not self_test():
        return 1
    cards = []
    for set_file in sorted(glob.glob(os.path.join(SETS_DIR, "card_set_*.gd"))):
        with open(set_file, encoding="utf-8") as fh:
            cards.extend(cards_in(fh.read()))
    scripts = {path.replace(os.sep, "/"): read_lines(path) for path in card_scripts()}
    found = []
    for path, lines in scripts.items():
        found.extend("condition keyword on a method that is not an automatic ability's  %s" % v
                     for v in misplaced_declarations(path, lines))
    counts = []
    for keyword in KEYWORDS:
        gated = {script for _, script, desc in cards
                 if script and automatic_abilities(keyword, desc)}
        declares = {}
        for path, lines in scripts.items():
            if not keyword.scoped or path in gated:
                found.extend("%s() re-checked in an automatic ability  %s" % (keyword.query, v)
                             for v in resolution_checks(keyword, path, lines))
            declares[path] = any(keyword.declares_re.search(l) for l in lines)
        thresholds = None
        if keyword is AWAKENING:
            thresholds = {path: declared_thresholds(lines) for path, lines in scripts.items()}
        found.extend(gate_violations(keyword, cards, declares, thresholds))
        counts.append("%d declare <%s>" % (sum(1 for d in declares.values() if d), keyword.key.capitalize()))
    for v in found:
        print(v)
    if found:
        print("\nAn automatic <Dominate> / <Awakening N> ability declares TRIGGER_FILTERS"
              ' "dominate": true / "awakening": N on its method; EffectModule.has_trigger'
              " checks it when the ability triggers, and the script does not re-check"
              " is_dominate() / is_awakening() (12.10.1, 12.4.2, 10.6.7; ADR 0004,"
              " hunterdurbin/godzilla-sim-issue-tracker#76,"
              " hunterdurbin/godzilla-sim-issue-tracker#81).")
        return 1
    print("card condition-keyword gates: OK (%s; no automatic ability re-checks"
          " is_dominate() or is_awakening())" % ", ".join(counts))
    return 0


if __name__ == "__main__":
    sys.exit(main())
