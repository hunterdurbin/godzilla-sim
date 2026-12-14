#!/usr/bin/env python3
"""Guard: no `<filter> | head` pipeline in tests/sim/*.sh.

`head` exits after N lines and closes the pipe; a filter still writing to it
(`sed`, `grep`, `find`, `awk`, ...) can report "Broken pipe" on stderr (seen on
the Ubuntu CI runners), which lands in the sim report and flakes
`test_sim_verdicts.sh`. Use a filter that stops on its own instead. One plain
rule, no exceptions, test-only files included
(hunterdurbin/godzilla-sim-issue-tracker#206).
"""
import glob
import os
import re
import sys

REPO = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..")

# `| head` as a command word; `base|head)` in prose is followed by `)`, not a space.
HEAD_PIPE = re.compile(r"\|\s*head(\s|$)")

ADVICE = ("stop the filter itself: `grep -m N`, `sed -n '/re/{p;q;}'`,"
          " `awk '...{print; if (++c >= n) exit}'` or `find ... -print -quit`")


def problems(text):
    """(line number, line) of each `| head` pipeline in <text>; comments skipped."""
    found = []
    for n, line in enumerate(text.splitlines(), 1):
        if line.lstrip().startswith("#"):
            continue
        if HEAD_PIPE.search(line):
            found.append((n, line.strip()))
    return found


CASES = [
    ("clean", "grep -m 1 x f\nsed -n '/a/{p;q;}' f\n", 0),
    ("grep head", "grep x f | head -1\n", 1),
    ("find head", "y=$(find . -name a | head -n 3)\n", 1),
    ("tight pipe", "sed p f |head\n", 1),
    ("comment", "# FAKE=base|head fails\n\t# a | head -1\n", 0),
    ("prose", "echo '(base|head)'\n", 0),
]


def main():
    failed = 0
    for label, text, want in CASES:
        got = len(problems(text))
        if got != want:
            print("sim no head pipes: self-test %s -> %d, want %d" % (label, got, want))
            failed += 1
    files = sorted(glob.glob(os.path.join(REPO, "tests", "sim", "*.sh")))
    for path in files:
        with open(path) as f:
            for n, line in problems(f.read()):
                print("sim no head pipes: %s:%d: `| head`: %s\n    %s"
                      % (os.path.relpath(path, REPO), n, ADVICE, line))
                failed += 1
    if failed:
        print("sim no head pipes: FAILED")
        return 1
    print("sim no head pipes: OK (%d script(s))" % len(files))
    return 0


if __name__ == "__main__":
    sys.exit(main())
