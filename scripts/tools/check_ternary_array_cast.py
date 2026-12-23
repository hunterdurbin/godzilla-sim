#!/usr/bin/env python3
"""Guard: no `as Array[...]` cast trails a ternary's `else` branch.

In GDScript `as` binds looser than the conditional expression, so

    return a if c else [x] as Array[T]

parses as `(a if c else [x]) as Array[T]`: the cast applies to the whole
ternary, the `[x]` branch stays an untyped Array, and returning it from a
`-> Array[T]` function (or assigning it to a typed var) raises "Trying to
return an array of type Array where expected return type is Array[T]"
(hunterdurbin/godzilla-sim-issue-tracker#293). A plain `[x] as Array[T]`
is typed and fine; only the cast after a ternary `else` is flagged.

Flags, in scripts/ scenes/ tests/: an `as Array[` that follows a ternary
`else` at the same bracket depth, before a `,` or a closing bracket ends
that operand. Fix: parenthesize the branch (`a if c else ([x] as Array[T])`)
or hoist a typed local. No allowlist.

Limits: strings and comments are blanked first; a statement continued over
lines inside brackets or after a trailing `\\` is joined and checked as one
(`gd_ratchet._continued`). A block `else:` is not a ternary and is skipped.
The cast is found textually, so `else` and `as` hidden behind a lambda body
on the same line are judged the same way (still the same precedence trap).

Usage: python3 scripts/tools/check_ternary_array_cast.py
"""
import os
import re
import sys

from gd_ratchet import ROOT, _continued

SCAN = ("scripts", "scenes", "tests")
SKIP_FILES = {"scripts/effects/trigger_map.gd"}  # generated

ELSE_RE = re.compile(r"\belse\b(?!\s*:)")
CAST_RE = re.compile(r"\bas\s+Array\[")


def gd_files():
    for d in SCAN:
        for dirpath, _, files in os.walk(os.path.join(ROOT, d)):
            for f in sorted(files):
                if f.endswith(".gd"):
                    path = os.path.relpath(os.path.join(dirpath, f), ROOT)
                    if path not in SKIP_FILES:
                        yield path


def blank_strings_and_comments(text):
    """`text` with string contents (single, double, triple quoted) and
    comments replaced by spaces; newlines and quotes are kept, so line
    numbers and brackets stay where they were."""
    out, i, n = [], 0, len(text)
    quote = None
    while i < n:
        ch = text[i]
        if quote:
            if text.startswith(quote, i):
                out.append(quote)
                i += len(quote)
                quote = None
                continue
            if ch == "\\" and i + 1 < n:
                out.append("  " if text[i + 1] != "\n" else " \n")
                i += 2
                continue
            out.append("\n" if ch == "\n" else " ")
            i += 1
            continue
        if text.startswith('"""', i) or text.startswith("'''", i):
            quote = text[i:i + 3]
            out.append(quote)
            i += 3
            continue
        if ch in "\"'":
            quote = ch
            out.append(ch)
            i += 1
            continue
        if ch == "#":
            while i < n and text[i] != "\n":
                out.append(" ")
                i += 1
            continue
        out.append(ch)
        i += 1
    return "".join(out)


def logical_statements(lines):
    """(first line index, joined text) per statement of blanked lines."""
    out = []
    for i, (line, cont) in enumerate(zip(lines, _continued(lines))):
        if cont and out:
            out[-1][1].append(line.strip())
        elif line.strip():
            out.append((i, [line.strip()]))
    return [(i, " ".join(parts)) for i, parts in out]


def cast_after_else(stmt):
    """Whether an `as Array[` follows a ternary `else` in the same operand."""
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
            elif ch == "," and depth == 0:
                break
            elif depth == 0 and CAST_RE.match(stmt, i) and (i == 0 or not (stmt[i - 1].isalnum() or stmt[i - 1] == "_")):
                return True
            i += 1
    return False


def violations(path, text):
    lines = blank_strings_and_comments(text).split("\n")
    for i, stmt in logical_statements(lines):
        if cast_after_else(stmt):
            yield "%s:%d  %s" % (path, i + 1, text.split("\n")[i].strip())


def self_test():
    cases = {
        # The trap: the cast applies to the whole ternary.
        "\treturn f(t) if not t.is_empty() else [] as Array[Dictionary]": True,
        "\tvar a: Array[int] = b if c else [1, 2] as Array[int]": True,
        "\tg(x, y if c else [] as Array[String])": True,
        "\treturn (f(t) if c\n\t\telse [] as Array[Dictionary])": True,  # wrapped in brackets
        # Fine: a plain literal cast is typed.
        "\treturn [] as Array[Dictionary]": False,
        "\tvar z := [1] as Array[int]": False,
        # Fine: the cast is inside the else branch's own brackets.
        "\treturn f(t) if c else ([] as Array[Dictionary])": False,
        "\treturn f(t) if c else g([] as Array[int])": False,
        # Fine: the cast belongs to the next argument.
        "\tg(a if c else b, [] as Array[int])": False,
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
        print("AS ARRAY CAST after ternary else  " + v)
    if found:
        print("\n`as` binds looser than `if/else`: the cast types the whole ternary,"
              " not the literal, so that branch stays untyped. Parenthesize it"
              " (`a if c else ([x] as Array[T])`) or hoist a typed local.")
        return 1
    print("ternary array casts: OK (%d files)" % count)
    return 0


if __name__ == "__main__":
    sys.exit(main())
