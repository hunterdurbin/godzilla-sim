#!/usr/bin/env python3
"""Guard: no `as Array[...]` / `as Dictionary[...]` cast trails a ternary's
`else` branch.

In GDScript `as` binds looser than the conditional expression, so

    return a if c else [x] as Array[T]

parses as `(a if c else [x]) as Array[T]`: the cast applies to the whole
ternary, the `[x]` branch stays an untyped Array, and returning it from a
`-> Array[T]` function (or assigning it to a typed var) raises "Trying to
return an array of type Array where expected return type is Array[T]"
(hunterdurbin/godzilla-sim-issue-tracker#293). The same holds for a typed
Dictionary. A plain `[x] as Array[T]` / `{} as Dictionary[K, V]` is typed
and fine; only the cast after a ternary `else` is flagged.

Flags, in scripts/ scenes/ tests/: an `as Array[` or `as Dictionary[` that
follows a ternary `else` at the same bracket depth, before a `,`, a `;` or a
closing bracket ends that operand. Fix: parenthesize the branch
(`a if c else ([x] as Array[T])`) or hoist a typed local. No allow-list.

Limits: strings and comments are blanked first
(`gd_ratchet.blank_strings_and_comments`); a statement continued over lines
inside brackets or after a trailing `\\` is joined and checked as one
(`gd_ratchet.indexed_statements`). A block `else:` is not a ternary and is
skipped. The cast is found textually, so a nested ternary, a lambda body
or a match arm on the same line is judged the same way (still the same
precedence trap).

Usage: python3 scripts/tools/check_ternary_typed_cast.py
"""
import os
import re
import sys

from gd_ratchet import ROOT, blank_strings_and_comments, indexed_statements

SCAN = ("scripts", "scenes", "tests")
SKIP_FILES = {"scripts/effects/trigger_map.gd"}  # generated

ELSE_RE = re.compile(r"\belse\b(?!\s*:)")
CAST_RE = re.compile(r"\bas\s+(Array|Dictionary)\[")


def gd_files():
    for d in SCAN:
        for dirpath, _, files in os.walk(os.path.join(ROOT, d)):
            for f in sorted(files):
                if f.endswith(".gd"):
                    path = os.path.relpath(os.path.join(dirpath, f), ROOT)
                    if path not in SKIP_FILES:
                        yield path


def cast_after_else(stmt):
    """Whether a typed cast follows a ternary `else` in the same operand."""
    for m in ELSE_RE.finditer(stmt):
        depth = 0
        i = m.end()
        while i < len(stmt):
            ch = stmt[i]
            if ch in "([{":
                depth += 1
            elif ch in ")]}":
                depth -= 1
                if depth < 0:
                    break
            elif ch in ",;" and depth == 0:
                break
            elif depth == 0 and CAST_RE.match(stmt, i):
                return True
            i += 1
    return False


def violations(path, text):
    source = text.split("\n")
    lines = blank_strings_and_comments(text).split("\n")
    for i, stmt in indexed_statements(lines):
        if cast_after_else(stmt):
            yield "%s:%d  %s" % (path, i + 1, source[i].strip())


def self_test():
    cases = {
        # The trap: the cast applies to the whole ternary.
        "\treturn f(t) if not t.is_empty() else [] as Array[Dictionary]": True,
        "\tvar a: Array[int] = b if c else [1, 2] as Array[int]": True,
        "\tg(x, y if c else [] as Array[String])": True,
        "\treturn (f(t) if c\n\t\telse [] as Array[Dictionary])": True,  # wrapped in brackets
        "\treturn d if c else {} as Dictionary[String, int]": True,
        "\treturn a if c else b if d else [] as Array[int]": True,  # nested ternary
        "\tvar f := func() -> Array[int]: return a if c else [] as Array[int]": True,  # lambda body
        "\t\t1: return a if c else [] as Array[int]": True,  # match arm
        # Fine: a plain literal cast is typed.
        "\treturn [] as Array[Dictionary]": False,
        "\tvar z := [1] as Array[int]": False,
        # Fine: the cast is inside the else branch's own brackets.
        "\treturn f(t) if c else ([] as Array[Dictionary])": False,
        "\treturn d if c else ({} as Dictionary[String, int])": False,
        "\treturn f(t) if c else g([] as Array[int])": False,
        # Fine: the cast belongs to the next argument / statement.
        "\tg(a if c else b, [] as Array[int])": False,
        "\tvar a = x if c else y; var z := [] as Array[int]": False,
        # Fine: a block else, and text in strings / comments.
        "\telse:\n\t\treturn [] as Array[int]": False,
        '\tprint("a if c else [] as Array[int]")': False,
        "\treturn x  # a if c else [] as Array[int]": False,
        # Fine: an identifier that merely ends in `as`.
        "\treturn a if c else alias Array[int]": False,
    }
    bad = []
    for src, expect in cases.items():
        if bool(list(violations("x", src))) != expect:
            bad.append(src)
    for b in bad:
        print("SELF-TEST mismatch: " + repr(b))
    return not bad


def main():
    if not self_test():
        return 1
    found = []
    count = 0
    for path in gd_files():
        count += 1
        with open(os.path.join(ROOT, path), encoding="utf-8") as fh:
            found.extend(violations(path, fh.read()))
    for v in found:
        print("TYPED CAST after ternary else  " + v)
    if found:
        print("\n`as` binds looser than `if/else`: the cast types the whole ternary,"
              " not the literal, so that branch stays untyped. Parenthesize it"
              " (`a if c else ([x] as Array[T])`) or hoist a typed local.")
        return 1
    print("ternary typed casts: OK (%d files)" % count)
    return 0


if __name__ == "__main__":
    sys.exit(main())
