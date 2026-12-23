#!/usr/bin/env python3
"""Compare two settings.cfg files by value (tests/settings_guard.sh).

Usage: settings_guard.py <before.cfg> <after.cfg>
Exit 0 when every [section] key holds the same value in both, 1 otherwise
(each difference printed). Godot rewrites the whole file on any save and may
wrap a Dictionary across lines, so the bytes can change while the values do
not: whitespace outside string literals is ignored.
"""
import sys


def _normalize(value: str) -> str:
    out = []
    in_str = False
    escaped = False
    for ch in value:
        if in_str:
            out.append(ch)
            if escaped:
                escaped = False
            elif ch == "\\":
                escaped = True
            elif ch == '"':
                in_str = False
        elif ch == '"':
            in_str = True
            out.append(ch)
        elif not ch.isspace():
            out.append(ch)
    return "".join(out)


def parse(path: str) -> dict:
    """{"section/key": normalized value}; a value may span lines."""
    entries: dict = {}
    section = ""
    key = None
    with open(path, encoding="utf-8") as f:
        for line in f:
            stripped = line.strip()
            if not stripped or stripped.startswith(";"):
                continue
            complete = key is None or _balanced(entries[key])
            if complete and stripped.startswith("[") and stripped.endswith("]"):
                section = stripped[1:-1]
                key = None
                continue
            name, sep, rest = line.partition("=")
            if complete and sep:
                key = "%s/%s" % (section, name.strip())
                entries[key] = rest
                continue
            if key is None:
                continue
            entries[key] += line
    return {k: _normalize(v) for k, v in entries.items()}


def _balanced(value: str) -> bool:
    """True once a value's brackets close (outside strings)."""
    depth = 0
    norm = _normalize(value)
    in_str = False
    escaped = False
    for ch in norm:
        if in_str:
            if escaped:
                escaped = False
            elif ch == "\\":
                escaped = True
            elif ch == '"':
                in_str = False
        elif ch == '"':
            in_str = True
        elif ch in "{[(":
            depth += 1
        elif ch in "}])":
            depth -= 1
    return depth <= 0 and not in_str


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
