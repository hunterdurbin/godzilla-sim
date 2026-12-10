#!/usr/bin/env python3
"""<Base> has one source of truth: the card template's `is_base` flag.

A strategy card has <Base> (12.9) when its template says `"is_base": true`.
Card scripts and the bot read it through `CardUtils.is_base(card)`; the engine
(7.2.3 start-phase discard, 12.9.2 invasion destroy) asks
`EffectQueries.is_base_strategy`, whose `CardEffect.is_base_strategy(card_data)`
default reads that same flag
(hunterdurbin/godzilla-sim-issue-tracker#103). A per-script override would be
a second source the template and the bot never see, and a direct read of the
flag skips the shared query.

Flags, in the per-card scripts (scripts/effects/<set>/*.gd):
- a `func is_base_strategy(` override not in ALLOWED (an inner class's too);
- an `"is_base"` / `'is_base'` string (a `.get("is_base", …)` or
  `["is_base"]` read or write) or an `.is_base` member access other than
  `CardUtils.is_base`.

ALLOWED maps a card script to the reason its <Base> depends on a condition,
so it keeps its own override; a stale entry (no override there) fails too.

Usage: python3 scripts/tools/check_card_base_source.py
"""
import re
import sys

from gd_ratchet import card_scripts, read_lines

OVERRIDE_RE = re.compile(r"^\s*func\s+is_base_strategy\s*\(")
FLAG_STRING_RE = re.compile(r"""["']is_base["']""")
MEMBER_RE = re.compile(r"(?<!\bCardUtils)\s*\.\s*is_base\b(?!_)")

# <card script>: <why its <Base> depends on a condition>. Empty: every <Base>
# card is unconditional (EBP03-070/075/076/080, EBP04-076/082/086).
ALLOWED = {}


def violations(path, lines, allowed=None):
    allowed = ALLOWED if allowed is None else allowed
    for i, line in enumerate(lines, 1):
        if OVERRIDE_RE.search(line) and path not in allowed:
            yield "%s:%d  overrides is_base_strategy  %s" % (path, i, line.strip())
        if FLAG_STRING_RE.search(line):
            yield "%s:%d  reads the is_base flag directly  %s" % (path, i, line.strip())
        if MEMBER_RE.search(line):
            yield "%s:%d  reads .is_base directly  %s" % (path, i, line.strip())


def stale(paths_with_override, allowed=None):
    allowed = ALLOWED if allowed is None else allowed
    return sorted(p for p in allowed if p not in paths_with_override)


def self_test():
    p = "scripts/effects/ebp03/ebp03_070.gd"
    cases = {
        "func is_base_strategy(_card_data: Dictionary) -> bool:\n\treturn true": True,
        "func is_base_strategy() -> bool:\n\treturn true": True,
        "\tif card.get(\"is_base\", false):": True,
        "\treturn CardUtils.is_strategy(c) and c.get('is_base', false)": True,
        "\tcard[\"is_base\"] = true": True,
        "\tif card.is_base:": True,
        "\tif ctx.owner.get_zone_top_card(i).is_base:": True,
        "\tif zones[0] . is_base:": True,
        "class Inner:\n\textends CardEffect\n\tfunc is_base_strategy(_c: Dictionary) -> bool:\n\t\treturn true": True,
        "\tif not ctx.owner.has_strategy_in_play_matching(CardUtils.is_base):": False,
        "\treturn CardUtils.is_strategy(c) and CardUtils.is_base(c)": False,
        "\tvar b := handler.queries.is_base_strategy(card)": False,
        "\t# a <Base> card": False,
        "\tvar is_base_card := true": False,
    }
    bad = [src for src, expect in cases.items()
           if bool(list(violations(p, src.split("\n"), {}))) != expect]
    allow = {p: "conditional <Base> (self-test)"}
    if list(violations(p, ["func is_base_strategy(card_data: Dictionary) -> bool:"], allow)):
        bad.append("an allow-listed override was flagged")
    if stale({p}, allow) or stale(set(), allow) != [p]:
        bad.append("stale allow-list detection")
    for b in bad:
        print("SELF-TEST mismatch: " + b)
    return not bad


def main():
    if not self_test():
        return 1
    found = []
    overrides = set()
    scripts = 0
    for path in card_scripts():
        scripts += 1
        lines = read_lines(path)
        if any(OVERRIDE_RE.search(line) for line in lines):
            overrides.add(path)
        found.extend(violations(path, lines))
    for v in found:
        print("card <Base> source  " + v)
    for p in stale(overrides):
        print("card <Base> source  stale ALLOWED entry (no override): " + p)
    if found or stale(overrides):
        print("\n<Base> is the template's `is_base` flag: read it with"
              " CardUtils.is_base(card); CardEffect.is_base_strategy derives"
              " from it, so a card script does not override it. A <Base> that"
              " depends on a condition goes in ALLOWED with its reason"
              " (hunterdurbin/godzilla-sim-issue-tracker#103).")
        return 1
    print("card <Base> source: OK (%d card scripts read <Base> through"
          " CardUtils.is_base; %d allow-listed override(s))" % (scripts, len(ALLOWED)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
