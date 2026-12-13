#!/usr/bin/env python3
"""The Tooling Self-Tests workflow runs whenever a file the self-tests name
changes.

The shell self-tests (tests/sim/test_*.sh, tests/test_import_noise.sh) edit
some engine / bot / card files by path; a PR that renames or moves one
breaks them. `.github/workflows/self-tests.yml` runs them only on PRs whose
files match its `paths:` list (hunterdurbin/godzilla-sim-issue-tracker#107),
so every such path must match one of its patterns, or the breaking PR merges
green and the next tooling PR takes the blame.

Flags a `scripts/....gd` path named in a self-test that no `paths:` pattern
of the workflow matches.

Usage: python3 scripts/tools/check_self_test_paths.py
"""
import fnmatch
import glob
import os
import re
import sys

from gd_ratchet import ROOT

WORKFLOW = ".github/workflows/self-tests.yml"
SELF_TESTS = ("tests/sim/test_*.sh", "tests/test_import_noise.sh")
PATH_RE = re.compile(r"scripts/[a-z_0-9/]+\.gd")
PATTERN_RE = re.compile(r'^\s*-\s*"([^"]+)"\s*$')


def workflow_patterns(text):
    """The quoted list items under `paths:` (the workflow's only list of
    quoted strings at that indent)."""
    out, in_paths = [], False
    for line in text.splitlines():
        if re.match(r"^\s*paths:\s*$", line):
            in_paths = True
            continue
        if in_paths:
            m = PATTERN_RE.match(line)
            if m:
                out.append(m.group(1))
            elif line.strip() and not line.strip().startswith("#"):
                in_paths = False
    return out


def matches(path, patterns):
    # GitHub's `**` spans directories; fnmatch's `*` already does.
    return any(fnmatch.fnmatch(path, p.replace("**", "*")) for p in patterns)


def named_paths():
    found = {}
    for spec in SELF_TESTS:
        for f in sorted(glob.glob(os.path.join(ROOT, spec))):
            rel = os.path.relpath(f, ROOT)
            for line in open(f, encoding="utf-8"):
                for p in PATH_RE.findall(line):
                    found.setdefault(p, rel)
    return found


def self_test():
    pats = workflow_patterns('on:\n  pull_request:\n    paths:\n      # c\n      - "tests/sim/**"\n'
                             '      - "scripts/core/rules_engine.gd"\n  workflow_dispatch:\n')
    cases = {
        "tests/sim/x.py": True,
        "scripts/core/rules_engine.gd": True,
        "scripts/core/game_state.gd": False,
    }
    bad = [p for p, want in cases.items() if matches(p, pats) != want]
    for b in bad:
        print("SELF-TEST mismatch: " + b)
    return not bad


def main():
    if not self_test():
        return 1
    patterns = workflow_patterns(open(os.path.join(ROOT, WORKFLOW), encoding="utf-8").read())
    missing = {p: t for p, t in named_paths().items() if not matches(p, patterns)}
    for p, t in sorted(missing.items()):
        print("SELF-TEST PATH not in %s paths: %s (named by %s)" % (WORKFLOW, p, t))
    if missing:
        print("\nAdd each to the workflow's `paths:` list, so a PR that renames it runs the self-tests.")
        return 1
    print("self-test paths: OK (%d named files in the workflow's paths)" % len(named_paths()))
    return 0


if __name__ == "__main__":
    sys.exit(main())
