#!/usr/bin/env python3
"""Compare two settings.cfg files by value (tests/settings_guard.sh).

Usage: settings_guard.py <before.cfg> <after.cfg>
Exit 0 when every [section] key holds the same value in both, 1 otherwise
(each difference printed). Godot rewrites the whole file on any save and may
wrap a Dictionary across lines, so the bytes can change while the values do
not: whitespace outside string literals is ignored.
"""
import sys


def _scan(value: str):
    """Yield (char, in_literal, string_open_after) over a Variant's text form.

    in_literal: the char belongs to a string literal (its quotes included).
    string_open_after: a string literal is still open after this char.
    """
    in_str = False
    escaped = False
    for ch in value:
        if in_str:
            if escaped:
                escaped = False
            elif ch == "\\":
                escaped = True
            elif ch == '"':
                in_str = False
            yield ch, True, in_str
        elif ch == '"':
            in_str = True
            yield ch, True, True
        else:
            yield ch, False, False


def _normalize(value: str) -> str:
    return "".join(ch for ch, lit, _open in _scan(value) if lit or not ch.isspace())


def _complete(value: str) -> bool:
    """True once a value's brackets close and no string literal is open."""
    depth = 0
    open_after = False
    for ch, lit, open_after in _scan(value):
        if not lit:
            if ch in "{[(":
                depth += 1
            elif ch in "}])":
                depth -= 1
    return depth <= 0 and not open_after


def parse(path: str) -> dict:
    """{"section/key": normalized value}; a value may span lines."""
    entries: dict = {}
    section = ""
    key = None
    with open(path, encoding="utf-8") as f:
        for line in f:
            stripped = line.strip()
            complete = key is None or _complete(entries[key])
            if complete:
                if not stripped or stripped.startswith(";"):
                    continue
                if stripped.startswith("[") and stripped.endswith("]"):
                    section = stripped[1:-1]
                    key = None
                    continue
                name, sep, rest = line.partition("=")
                if sep:
                    key = "%s/%s" % (section, name.strip())
                    entries[key] = rest
                    continue
                if key is None:
                    continue
            entries[key] += line
    return {k: _normalize(v) for k, v in entries.items()}


def main() -> int:
    if len(sys.argv) != 3:
        print("usage: settings_guard.py <before.cfg> <after.cfg>", file=sys.stderr)
        return 2
    before, after = parse(sys.argv[1]), parse(sys.argv[2])
    diffs = []
    for key in sorted(set(before) | set(after)):
        old, new = before.get(key, "<absent>"), after.get(key, "<absent>")
        if old != new:
            diffs.append("  %s: %s -> %s" % (key, old, new))
    for line in diffs:
        print(line)
    return 1 if diffs else 0


if __name__ == "__main__":
    sys.exit(main())
