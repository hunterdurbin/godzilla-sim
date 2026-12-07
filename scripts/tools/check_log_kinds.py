#!/usr/bin/env python3
"""Every GameLog token type has a kind.

The game log view gives each entry its kind's icon and accent colour
(hunterdurbin/godzilla-sim-issue-tracker#123 row 12) from one table,
`GameLog.KIND_BY_TYPE` in scripts/replay/game_log.gd. A type missing there
would render as a SYSTEM entry without anyone noticing.

Flags every `"type": "<t>"` returned by a GameLog constructor (a
`static func ... -> Dictionary:`) whose `<t>` is not a key of KIND_BY_TYPE.
No allow-list.

Usage: python3 scripts/tools/check_log_kinds.py
"""
import os
import re
import sys

from gd_ratchet import ROOT

GAME_LOG = "scripts/replay/game_log.gd"
FUNC_RE = re.compile(r"^static func (\w+)\([^)]*\)\s*->\s*(\w+)\s*:", re.M)
TYPE_RE = re.compile(r'"type"\s*:\s*"(\w+)"')
TABLE_RE = re.compile(r"const KIND_BY_TYPE\b[^{]*\{(.*?)^\}", re.M | re.S)
KEY_RE = re.compile(r'^\s*"(\w+)"\s*:', re.M)


def constructor_types(text):
    """(type, constructor) for each "type" literal in a Dictionary constructor."""
    funcs = list(FUNC_RE.finditer(text))
    for i, m in enumerate(funcs):
        if m.group(2) != "Dictionary":
            continue
        end = funcs[i + 1].start() if i + 1 < len(funcs) else len(text)
        for t in TYPE_RE.findall(text[m.end():end]):
            yield t, m.group(1)


def table_types(text):
    m = TABLE_RE.search(text)
    return set(KEY_RE.findall(m.group(1))) if m else set()


def violations(text):
    kinds = table_types(text)
    for t, func in constructor_types(text):
        if t not in kinds:
            yield "%s (GameLog.%s)" % (t, func)


def self_test():
    table = ('const KIND_BY_TYPE: Dictionary[String, Kind] = {\n'
             '\t"turn_start": Kind.TURN_PHASE,\n}\n')
    ok = ('static func turn_start(n: int) -> Dictionary:\n'
          '\treturn {"type": "turn_start", "turn": n}\n')
    missing = ('static func brand_new() -> Dictionary:\n'
               '\treturn {"type": "brand_new"}\n')
    not_a_constructor = ('static func render(token: Dictionary) -> String:\n'
                         '\treturn str({"type": "inline"})\n')
    cases = {
        table + ok: [],
        table + ok + missing: ["brand_new (GameLog.brand_new)"],
        table + not_a_constructor: [],
        ok: ["turn_start (GameLog.turn_start)"],  # no table at all
    }
    bad = [src for src, expect in cases.items() if list(violations(src)) != expect]
    for b in bad:
        print("SELF-TEST mismatch:\n" + b)
    return not bad


def main():
    if not self_test():
        return 1
    with open(os.path.join(ROOT, GAME_LOG), encoding="utf-8") as fh:
        text = fh.read()
    found = list(violations(text))
    for v in found:
        print("LOG TOKEN TYPE without a kind  " + v)
    if found:
        print("\nAdd the type to GameLog.KIND_BY_TYPE in %s." % GAME_LOG)
        return 1
    print("log kinds: OK (%d constructor types)" % len({t for t, _f in constructor_types(text)}))
    return 0


if __name__ == "__main__":
    sys.exit(main())
