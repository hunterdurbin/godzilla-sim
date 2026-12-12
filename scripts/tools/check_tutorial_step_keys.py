#!/usr/bin/env python3
"""Tutorial step text lives only in translations/strings.csv
(hunterdurbin/godzilla-sim-issue-tracker#197).

A lesson step's English text is the `STR_TUTORIAL_LNN_STEP_MM` row of
translations/strings.csv; the docs/tutorial/NN-*.md script of a SHIPPED lesson
(one with assets/tutorial/lessons/NN_*.json) names that key instead of quoting
the text, so a wording pass edits one file. Scripts of lessons not shipped yet
(10-16 at the time of writing) keep their draft text until the lesson ticket
adds its rows and swaps the text for keys (docs/tutorial/README.md).

Fails when:
  1. a lesson file under assets/tutorial/lessons/ or a shipped script uses a
     STR_TUTORIAL_* key that has no row in strings.csv;
  2. a shipped script's `## Steps` section quotes step text (a line that
     starts with a double quote, behind any list marker);
  3. a step of a shipped script names no STR_TUTORIAL_* key.

Usage: python3 scripts/tools/check_tutorial_step_keys.py
"""
import csv
import glob
import os
import re
import sys

from gd_ratchet import ROOT

KEY_RE = re.compile(r"STR_TUTORIAL_[A-Z0-9_]+")
STEP_RE = re.compile(r"^\s*\d+\. \*\*")
QUOTE_STARTS = ('"', "“")
LIST_MARK_RE = re.compile(r"^(?:[-*>]\s+)+")
LESSONS = "assets/tutorial/lessons"
SCRIPTS = "docs/tutorial"
STRINGS = "translations/strings.csv"


def csv_keys(path):
    with open(path, encoding="utf-8", newline="") as fh:
        return {row[0] for row in csv.reader(fh) if row}


def script_problems(path, lines, keys):
    """Problems in one shipped script's lines (path is for messages)."""
    out = []
    in_steps = False
    step = None  # [line number, has key]
    steps = []
    for i, line in enumerate(lines, 1):
        if line.startswith("## "):
            in_steps = line.strip() == "## Steps"
        for k in KEY_RE.findall(line):
            if k not in keys:
                out.append("%s:%d  key %s is not in %s" % (path, i, k, STRINGS))
        if not in_steps:
            continue
        if STEP_RE.match(line):
            step = [i, False]
            steps.append(step)
        if step and KEY_RE.search(line):
            step[1] = True
        if LIST_MARK_RE.sub("", line.strip()).startswith(QUOTE_STARTS):
            out.append("%s:%d  quotes step text; name its STR_TUTORIAL_* key "
                       "instead (the text lives in %s)" % (path, i, STRINGS))
    for line_no, has_key in steps:
        if not has_key:
            out.append("%s:%d  step names no STR_TUTORIAL_* key" % (path, line_no))
    return out


def self_test():
    keys = {"STR_TUTORIAL_L01_STEP_01"}
    ok = ["## Steps", "", "1. **explain** · x", "   STR_TUTORIAL_L01_STEP_01 (1.1.1)"]
    cases = [
        (ok, 0),
        (ok[:3] + ['   "Welcome!" (1.1.1)'], 2),  # quote + no key
        (ok + ['   "Welcome!"'], 1),
        (ok[:3] + ["   STR_TUTORIAL_L01_STEP_99"], 1),
        (ok[:3], 1),
        (ok + ['   - "Welcome!"'], 1),  # quote behind a list marker
        (ok + ["   > “Welcome!”"], 1),
        (["## Other", '"quoted outside Steps"'], 0),
    ]
    bad = [str(c) for c, n in cases if len(script_problems("x.md", c, keys)) != n]
    for b in bad:
        print("SELF-TEST mismatch: " + b)
    return not bad


def main():
    if not self_test():
        return 1
    keys = csv_keys(os.path.join(ROOT, STRINGS))
    problems = []
    shipped = set()
    for path in sorted(glob.glob(os.path.join(ROOT, LESSONS, "*.json"))):
        rel = os.path.relpath(path, ROOT)
        shipped.add(os.path.basename(path)[:2])
        with open(path, encoding="utf-8") as fh:
            for i, line in enumerate(fh.read().splitlines(), 1):
                for k in KEY_RE.findall(line):
                    if k not in keys:
                        problems.append("%s:%d  key %s is not in %s" % (rel, i, k, STRINGS))
    for nn in sorted(shipped):
        for path in sorted(glob.glob(os.path.join(ROOT, SCRIPTS, nn + "-*.md"))):
            with open(path, encoding="utf-8") as fh:
                problems.extend(script_problems(os.path.relpath(path, ROOT),
                                                fh.read().splitlines(), keys))
    for p in problems:
        print(p)
    if problems:
        print("\nLesson step text lives only in %s; see docs/tutorial/README.md "
              "§ Building a lesson file." % STRINGS)
        return 1
    print("tutorial step keys: OK (%d shipped lessons)" % len(shipped))
    return 0


if __name__ == "__main__":
    sys.exit(main())
