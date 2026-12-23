#!/usr/bin/env python3
"""Guard: a long-running shell script is parsed whole before it runs.

bash reads a script lazily, as it runs: an edit to the file mid-run (a
commit, a review fix, a merge) splices the new bytes into the running one,
which then fails with a syntax error or runs half old, half new code. The
scripts in SCRIPTS keep their whole body in a `main` function and end with
`main "$@"; exit $?`: bash parses the function and that last line before
running either, and never reads the file again.
"""
import os
import sys

REPO = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..")

# Scripts that run long enough to be edited mid-run.
SCRIPTS = [
    "tests/sim/run_sim_diff.sh",
    "tests/sim/test_base_cache.sh",
    "tests/sim/test_sim_verdicts.sh",
    "tests/sim/test_sim_plan.sh",
    "tests/sim/test_all_together_sim.sh",
    "tests/sim/run_all_together_sim.sh",
    "tests/harness/run_concurrency.sh",
    "tests/harness/run_harness.sh",
    "tests/harness/run_listen.sh",
    "tests/harness/run_pilot.sh",
    "tests/run_unit_tests.sh",
    "tests/ui/run_ui_tests.sh",
    "scripts/tools/merge_ticket.sh",
    "scripts/tools/check_each_commit.sh",
    ".claude/skills/verify/leak_check.sh",
]

LAST_LINE = 'main "$@"; exit $?'


def problem(text):
    """Why <text> is not main-wrapped, or None."""
    lines = [line for line in text.splitlines() if line.strip()]
    if not lines or lines[-1] != LAST_LINE:
        return "the last line is not '%s'" % LAST_LINE
    if "main() {" not in lines:
        return "no 'main() {' line"
    # Top level, only the shebang, comments, `set` options and the main
    # definition: a command outside main still runs from the lazily-read file.
    depth = 0
    for line in lines[:-1]:
        if depth == 0 and line == "main() {":
            depth = 1
            continue
        if depth == 1:
            if line == "}":
                depth = 0
            continue
        if line.lstrip().startswith("#") or line.startswith("set "):
            continue
        return "a top-level command outside main: %s" % line.strip()
    return None


CASES = [
    ("wrapped", "#!/bin/bash\n# doc\nset -u\n\nmain() {\n\techo hi\n\tf() {\n\t\t:\n\t}\n}\nmain \"$@\"; exit $?\n", None),
    ("bare body", "#!/bin/bash\necho hi\nexit 0\n", "last line"),
    ("no exit", "#!/bin/bash\nmain() {\n\techo hi\n}\nmain \"$@\"\n", "last line"),
    ("command outside", "#!/bin/bash\nX=1\nmain() {\n\techo hi\n}\nmain \"$@\"; exit $?\n", "outside main"),
    ("no main", "#!/bin/bash\nmain \"$@\"; exit $?\n", "no 'main() {'"),
]


def main():
    failed = 0
    for label, text, want in CASES:
        got = problem(text)
        if (got is None) != (want is None) or (want is not None and want not in got):
            print("shell main wrapper: self-test %s -> %r, want %r" % (label, got, want))
            failed += 1
    for rel in SCRIPTS:
        with open(os.path.join(REPO, rel)) as f:
            why = problem(f.read())
        if why:
            print("shell main wrapper: %s: %s (bash reads a script lazily: wrap the body"
                  " in main() and end with '%s')" % (rel, why, LAST_LINE))
            failed += 1
    if failed:
        print("shell main wrapper: FAILED")
        return 1
    print("shell main wrapper: OK (%d script(s))" % len(SCRIPTS))
    return 0


if __name__ == "__main__":
    sys.exit(main())
