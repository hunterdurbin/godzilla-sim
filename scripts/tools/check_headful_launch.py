#!/usr/bin/env python3
"""Guard: a headful Godot launch in a shell script goes through tests/headful_launch.sh.

A headful Godot run activates its window and steals keyboard focus on macOS;
tests/headful_launch.sh starts Godot the same way (same PID, same log) and
gives the focus back (hunterdurbin/godzilla-sim-issue-tracker#339). This flags,
in every *.sh under .claude/, tests/, scripts/tools/ and deploy/, a command
line that runs the Godot binary variable (`"$GODOT"`, `"$godot"`,
`"${GODOT_BIN}"`, `godot_bin`, `GODOT_BINARY`) on a project (`--path`, a `.tscn`, or a `flags[@]` array)
without `--headless` and without `tests/headful_launch.sh` in front of it.
Headless launches (`--headless`) are not headful and stay direct. Comments are
ignored. tests/headful_launch.sh and tests/sim/fake_godot.sh are exempt.

Usage: python3 scripts/tools/check_headful_launch.py
"""
import os
import re
import sys

REPO = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..")
SCAN_DIRS = (".claude", "tests", os.path.join("scripts", "tools"), "deploy")
EXEMPT = {"tests/headful_launch.sh", "tests/sim/fake_godot.sh"}

# The Godot variable as a command word, not behind the helper.
DIRECT = re.compile(r'(?<!headful_launch\.sh )"\$\{?(?:GODOT|godot|GODOT_BIN|godot_bin|GODOT_BINARY|godot_binary)\}?"\s*(\S.*|\\)?$')
PROJECT = re.compile(r'--path\b|\.tscn\b|flags\[@\]')


def problems(text):
    """(line number, line) of each direct headful launch in <text>."""
    found = []
    lines = text.splitlines()
    for n, line in enumerate(lines, 1):
        if line.lstrip().startswith("#"):
            continue
        m = DIRECT.search(line)
        if not m:
            continue
        # The command's continuation lines (`\` at the end) count as its text.
        full, k = line, n
        while full.rstrip().endswith("\\") and k < len(lines):
            full += " " + lines[k]
            k += 1
        rest = full[m.start():]
        if "--headless" not in rest and PROJECT.search(rest):
            found.append((n, line.strip()))
    return found


CASES = [
    ("direct", '"$GODOT" --path . res://a.tscn -- x > "$LOG" 2>&1 &\n', 1),
    ("direct, lower", '\t"$godot" --path . a.tscn\n', 1),
    ("flags array", '"$GODOT" "${godot_flags[@]}" res://a\n', 1),
    ("via helper", 'tests/headful_launch.sh "$GODOT" --path . res://a.tscn\n', 0),
    ("headless", '"$GODOT" --headless --path . res://a.tscn\n', 0),
    ("env headless", 'env "${e[@]}" "$GODOT" --headless --path . a.tscn\n', 0),
    ("comment", '# "$GODOT" --path . a.tscn\n', 0),
    ("godot_bin", '"$godot_bin" --path . a.tscn\n', 1),
    ("GODOT_BINARY", '"${GODOT_BINARY}" --path . a.tscn\n', 1),
    ("continuation", '"$GODOT" \\\n\t--path . res://a.tscn\n', 1),
    ("continuation headless", '"$GODOT" \\\n\t--headless --path . a.tscn\n', 0),
    ("continuation via helper", 'tests/headful_launch.sh "$GODOT" \\\n\t--path . a.tscn\n', 0),
    ("no project", '"$GODOT" --version\n', 0),
]


def main():
    failed = 0
    for label, text, want in CASES:
        got = len(problems(text))
        if got != want:
            print("headful launch: self-test %s -> %d, want %d" % (label, got, want))
            failed += 1
    count = 0
    for d in SCAN_DIRS:
        for dirpath, dirnames, files in os.walk(os.path.join(REPO, d)):
            dirnames[:] = [x for x in dirnames if x not in ("worktrees", ".git", "node_modules")]
            for name in files:
                if not name.endswith(".sh"):
                    continue
                path = os.path.join(dirpath, name)
                rel = os.path.relpath(path, REPO)
                if rel in EXEMPT:
                    continue
                count += 1
                with open(path, encoding="utf-8", errors="replace") as f:
                    for n, line in problems(f.read()):
                        print("headful launch: %s:%d: a headful Godot launch steals focus on macOS; "
                              "start it with tests/headful_launch.sh (or add --headless)\n    %s"
                              % (rel, n, line))
                        failed += 1
    if failed:
        print("headful launch: FAILED")
        return 1
    print("headful launch: OK (%d script(s))" % count)
    return 0


if __name__ == "__main__":
    sys.exit(main())
