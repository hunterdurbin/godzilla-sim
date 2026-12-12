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
     STR_TUTORIAL_* key that has no row in strings.csv, or a script uses a
     key of another lesson; a lesson file is not named NN_<name>.json;
  2. a shipped script's `## Steps` section quotes step text: a line that
     starts with a quote (behind any list marker), or a quoted span anywhere
     whose text is in a STR_TUTORIAL_* English cell. Code spans and fenced
     blocks are skipped, so a quoted UI name stays legal;
  3. a top-level step of a shipped script names no STR_TUTORIAL_* key;
  4. the STEP keys the script's Steps name differ from the STEP keys its
     lesson file uses (either direction).

Usage: python3 scripts/tools/check_tutorial_step_keys.py
"""
import csv
import glob
import os
import re
import sys

from gd_ratchet import ROOT

KEY_RE = re.compile(r"STR_TUTORIAL_[A-Z0-9_]+")
STEP_KEY_RE = re.compile(r"STR_TUTORIAL_L(\d\d)_STEP_\d+")
STEP_RE = re.compile(r"^\d+\. \*{1,2}")  # top-level steps start in column 0
QUOTE_STARTS = ('"', "\u201c")
LIST_MARK_RE = re.compile(r"^(?:[-*>]\s+)+")
CODE_SPAN_RE = re.compile(r"`[^`]*`")
QUOTED_RE = re.compile(r'"([^"]+)"|\u201c([^\u201d]+)\u201d')
JSON_SHAPE_RE = re.compile(r'^"[\w-]+"\s*:')
LESSON_RE = re.compile(r"^(\d\d)_.*\.json$")
LESSONS = "assets/tutorial/lessons"
SCRIPTS = "docs/tutorial"
STRINGS = "translations/strings.csv"


def norm(text):
    """Comparable form of step text: [b]-style markup and edge punctuation gone."""
    text = re.sub(r"\[/?[a-z]+\]", "", text).lower()
    text = re.sub(r"\s+", " ", text)
    return text.strip(" .,;:!?\u2026")


def csv_rows(path):
    with open(path, encoding="utf-8", newline="") as fh:
        return [row for row in csv.reader(fh) if row]


def script_problems(path, lines, keys, nn, lesson_keys, texts):
    """Problems in one shipped script (path is for messages). `nn` is its
    lesson number, `lesson_keys` the STEP keys of the lesson file, `texts` the
    normalised English cells of every STR_TUTORIAL_* row."""
    out = []
    in_steps = False
    in_fence = False
    step = None  # [line number, has key]
    steps = []
    named = set()
    for i, line in enumerate(lines, 1):
        if line.startswith("## "):
            in_steps = line.strip() == "## Steps"
        if line.strip().startswith("```"):
            in_fence = not in_fence
            continue
        for k in KEY_RE.findall(line):
            if k not in keys:
                out.append("%s:%d  key %s is not in %s" % (path, i, k, STRINGS))
            elif not k.startswith("STR_TUTORIAL_L%s_" % nn):
                out.append("%s:%d  key %s belongs to another lesson (expected "
                           "STR_TUTORIAL_L%s_*)" % (path, i, k, nn))
        if not in_steps or in_fence:
            continue
        named.update(m.group(0) for m in STEP_KEY_RE.finditer(line))
        if STEP_RE.match(line):
            step = [i, False]
            steps.append(step)
        if step and KEY_RE.search(line):
            step[1] = True
        prose = CODE_SPAN_RE.sub("", line)
        lead = LIST_MARK_RE.sub("", prose.strip())
        if lead.startswith(QUOTE_STARTS) and not JSON_SHAPE_RE.match(lead):
            out.append("%s:%d  quotes step text; name its STR_TUTORIAL_* key "
                       "instead (the text lives in %s)" % (path, i, STRINGS))
            continue
        for m in QUOTED_RE.finditer(prose):
            span = norm(m.group(1) or m.group(2))
            if span and any(span in t for t in texts):
                out.append("%s:%d  quotes text that is in %s; name its key "
                           "instead" % (path, i, STRINGS))
                break
    for line_no, has_key in steps:
        if not has_key:
            out.append("%s:%d  step names no STR_TUTORIAL_* key" % (path, line_no))
    for k in sorted(lesson_keys - named):
        out.append("%s  lesson file uses %s but the script never names it" % (path, k))
    for k in sorted(named - lesson_keys):
        out.append("%s  script names %s but the lesson file does not use it" % (path, k))
    return out


def self_test():
    keys = {"STR_TUTORIAL_L01_STEP_01", "STR_TUTORIAL_L02_STEP_01"}
    texts = ["welcome to the board", "battle cards fight"]
    lk = {"STR_TUTORIAL_L01_STEP_01"}
    ok = ["## Steps", "", "1. **explain** \u00b7 x", "   STR_TUTORIAL_L01_STEP_01 (1.1.1)"]

    def n(lines, lesson_keys=lk):
        return len(script_problems("x.md", lines, keys, "01", lesson_keys, texts))

    cases = [
        ("ok", n(ok), 0),
        ("line-start quote + no key", n(ok[:3] + ['   "Welcome!" (1.1.1)']), 3),
        ("line-start quote", n(ok + ['   "Welcome!"']), 1),
        ("list-marker quote", n(ok + ['   - "Welcome!"']), 1),
        ("curly quote", n(ok + ["   > \u201cWelcome!\u201d"]), 1),
        ("mid-line quote of CSV text", n(ok[:3] + ['   STR_TUTORIAL_L01_STEP_01 "Battle cards fight\u2026"']), 1),
        ("mid-line curly quote of CSV text", n(ok + ["   see \u201cwelcome to the board\u201d"]), 1),
        ("mid-line UI-name quote is legal", n(ok + ['   - if the "confirm pass" setting asks']), 0),
        ("quote in code span", n(ok + ['   `"Welcome to the board"`']), 0),
        ("json fragment", n(ok + ['   "choice": "choose_rankup"']), 0),
        ("fenced block", n(ok + ["```", '"Welcome to the board"', "```"]), 0),
        ("unknown key", n(ok[:3] + ["   STR_TUTORIAL_L01_STEP_99"]), 3),
        ("other lesson's key", n(ok + ["   STR_TUTORIAL_L02_STEP_01"]), 2),
        ("step without key", n(ok[:3], set()), 1),
        ("lesson key never named", n(ok, lk | {"STR_TUTORIAL_L01_STEP_02"}), 1),
        ("script key not in lesson", n(ok, set()), 1),
        ("nested sub-list is not a step", n(ok + ["   1. **ESD02-004** x"]), 0),
        ("single-emphasis step", n(ok + ["2. *explain* x"]), 1),
        ("quote outside Steps", n(["## Other", '"quoted outside Steps"'] + ok), 0),
    ]
    bad = ["%s: got %d, want %d" % c for c in cases if c[1] != c[2]]
    for b in bad:
        print("SELF-TEST mismatch: " + b)
    return not bad


def main():
    if not self_test():
        return 1
    rows = csv_rows(os.path.join(ROOT, STRINGS))
    keys = {row[0] for row in rows}
    texts = [norm(row[1]) for row in rows
             if row[0].startswith("STR_TUTORIAL_") and len(row) > 1 and row[1]]
    problems = []
    shipped = {}  # NN -> set of STEP keys its lesson file uses
    for path in sorted(glob.glob(os.path.join(ROOT, LESSONS, "*.json"))):
        rel = os.path.relpath(path, ROOT)
        m = LESSON_RE.match(os.path.basename(path))
        if not m:
            problems.append("%s  lesson file name must be NN_<name>.json" % rel)
            continue
        found = shipped.setdefault(m.group(1), set())
        with open(path, encoding="utf-8") as fh:
            for i, line in enumerate(fh.read().splitlines(), 1):
                for k in KEY_RE.findall(line):
                    if k not in keys:
                        problems.append("%s:%d  key %s is not in %s" % (rel, i, k, STRINGS))
                found.update(x.group(0) for x in STEP_KEY_RE.finditer(line))
    for nn in sorted(shipped):
        scripts = sorted(glob.glob(os.path.join(ROOT, SCRIPTS, nn + "-*.md")))
        if not scripts:
            problems.append("%s/%s-*.md  shipped lesson has no script" % (SCRIPTS, nn))
        for path in scripts:
            with open(path, encoding="utf-8") as fh:
                problems.extend(script_problems(os.path.relpath(path, ROOT),
                                                fh.read().splitlines(), keys, nn,
                                                shipped[nn], texts))
    for p in problems:
        print(p)
    if problems:
        print("\nLesson step text lives only in %s; see docs/tutorial/README.md "
              "\u00a7 Building a lesson file." % STRINGS)
        return 1
    print("tutorial step keys: OK (%d shipped lessons)" % len(shipped))
    return 0


if __name__ == "__main__":
    sys.exit(main())
