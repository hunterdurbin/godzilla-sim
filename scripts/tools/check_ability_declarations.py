#!/usr/bin/env python3
"""Trigger filters are declared per printed ability, above their method.

A card script declares when a filtered method's abilities trigger with
`const <METHOD>_ABILITIES := [{...}, ...]`, one dict per printed ability
(ADR 0006; hunterdurbin/godzilla-sim-issue-tracker#112 rows 9-12). Three
parts:

1. The retired one-dict-per-script const name (spelled in RETIRED below)
   appears nowhere under scripts/: the registry no longer reads it, so a
   declaration in the old form would be ignored silently.
2. Placement, per card script (scripts/effects/<set>/*.gd): each
   `<METHOD>_ABILITIES` const sits directly above `func <method>(`, with
   only comment lines between the end of the const and the func line.
3. With a Godot binary: dump_ability_declarations.gd loads every card script
   and runs TriggerGate.validate over its declarations, the check the
   registry makes when it caches a script (unknown keys, a method the script
   doesn't override, keywords or once_per_turn on a query virtual, more
   than one entry on a query virtual, a value of the wrong type
   (TriggerEvent.KEY_TYPES), a value outside
   TriggerEvent.KEY_VALUES). Any error, or a SCRIPT ERROR, fails.
   Without one, part 3 is skipped: CI's mechanical-checks job has no
   Godot and runs parts 1-2; its Unit Tests job runs the whole check with
   the binary (tests.yml).

No allow-list. Built-in self-test for parts 1 and 2.

Usage: python3 scripts/tools/check_ability_declarations.py [<godot>]
       (<godot> defaults to $GODOT_BIN; none = parts 1 and 2 only)
"""
import os
import re
import subprocess
import sys
import tempfile
import time

from gd_ratchet import ROOT, card_scripts

RETIRED = "TRIGGER_" + "FILTERS"  # split so this file doesn't name it
TEXT_EXTENSIONS = (".gd", ".md", ".py", ".sh", ".txt", ".cfg", ".tscn", ".json")
DECLARATION_RE = re.compile(r"^const ([A-Z0-9_]+)_ABILITIES\b")
DUMP_SCRIPT = "scripts/tools/dump_ability_declarations.gd"
ERROR_PREFIX = "ABILITY_DECLARATION_ERROR "
DONE_MARKER = "DUMP_ABILITY_DECLARATIONS_DONE"
TIMEOUT = int(os.environ.get("ABILITY_DECLARATIONS_TIMEOUT", "300"))
ANSI_RE = re.compile(r"\x1b\[[0-9;]*m")


def retired_uses(path, lines):
    for i, line in enumerate(lines, 1):
        if RETIRED in line:
            yield "%s:%d  %s" % (path, i, line.strip())


def misplaced(path, lines):
    """Declarations not directly above their method's func line."""
    for start, line in enumerate(lines):
        m = DECLARATION_RE.match(line)
        if not m:
            continue
        method = m.group(1).lower()
        # The const ends where its brackets balance.
        depth, end = 0, start
        for end in range(start, len(lines)):
            depth += lines[end].count("[") - lines[end].count("]")
            if depth <= 0:
                break
        nxt = end + 1
        while nxt < len(lines) and lines[nxt].lstrip().startswith("#"):
            nxt += 1
        if nxt >= len(lines) or not lines[nxt].startswith("func %s(" % method):
            yield "%s:%d  %s_ABILITIES is not directly above func %s(" % (
                path, start + 1, m.group(1), method)


def self_test():
    bad = []
    p = "scripts/effects/x/x.gd"
    good = ["const ON_ENTER_ABILITIES := [{\"awakening\": 6}]",
            "func on_enter(ctx: EffectContext) -> void:",
            "",
            "const ON_PHASE_START_ABILITIES := [",
            "\t{\"phase\": 1},",
            "]",
            "# a note",
            "## a doc line",
            "func on_phase_start(ctx: EffectContext, _p: int) -> void:"]
    if list(misplaced(p, good)):
        bad.append("good placement flagged: %r" % list(misplaced(p, good)))
    cases = [
        ["const ON_ENTER_ABILITIES := [{}]", "", "func on_enter(ctx) -> void:"],
        ["const ON_ENTER_ABILITIES := [{}]", "func on_crush(ctx) -> void:"],
        ["const ON_ENTER_ABILITIES := [{}]", "@warning_ignore(\"x\")", "func on_enter(ctx) -> void:"],
        ["const ON_ENTER_ABILITIES := [", "\t{},", "]", "var x := 1", "func on_enter(ctx) -> void:"],
        ["const ON_ENTER_ABILITIES := [{}]"],
    ]
    for case in cases:
        if len(list(misplaced(p, case))) != 1:
            bad.append("misplaced not flagged: %r" % case)
    if len(list(retired_uses(p, ["const %s = {" % RETIRED, "# see the %s dict" % RETIRED, "ok"]))) != 2:
        bad.append("retired_uses")
    for b in bad:
        print("SELF-TEST mismatch: %s" % b)
    return not bad


def text_files():
    """Repo-relative text files under scripts/."""
    for base, _dirs, files in os.walk(os.path.join(ROOT, "scripts")):
        for f in sorted(files):
            if f.endswith(TEXT_EXTENSIONS):
                yield os.path.relpath(os.path.join(base, f), ROOT)


def read(path):
    with open(os.path.join(ROOT, path), encoding="utf-8", errors="replace") as fh:
        return [line.rstrip("\n") for line in fh]


def run_dump(godot):
    """Run the dumper; (error lines, SCRIPT ERROR lines) or None when it did
    not finish. Polls for the done marker and kills the process: headless
    Godot can hang at exit after the work."""
    fd, log_path = tempfile.mkstemp(prefix="ability_declarations_", suffix=".log")
    with os.fdopen(fd, "w") as log:
        proc = subprocess.Popen(
            [godot, "--headless", "--path", ROOT, "--script", DUMP_SCRIPT],
            stdout=log, stderr=subprocess.STDOUT, stdin=subprocess.DEVNULL)
        start = time.time()
        while True:
            time.sleep(1)
            with open(log_path, encoding="utf-8", errors="replace") as fh:
                lines = [ANSI_RE.sub("", l.rstrip("\n")) for l in fh]
            text = "\n".join(lines)
            if DONE_MARKER in text:
                break
            if "handle_crash" in text or "debug>" in text or proc.poll() is not None \
                    or time.time() - start > TIMEOUT:
                print("check_ability_declarations.py: the dump did not finish; log: " + log_path)
                proc.kill()
                return None
        proc.kill()
    os.remove(log_path)
    errors = [l[len(ERROR_PREFIX):] for l in lines if l.startswith(ERROR_PREFIX)]
    script_errors = ["%s  %s" % (l, lines[i + 1].strip() if i + 1 < len(lines) else "")
                     for i, l in enumerate(lines) if l.startswith("SCRIPT ERROR")]
    return errors, script_errors


def main(argv):
    if not self_test():
        return 1
    found = []
    for path in text_files():
        found.extend("retired declaration const  " + v for v in retired_uses(path, read(path)))
    scripts = list(card_scripts())
    for path in scripts:
        found.extend("misplaced declaration  " + v for v in misplaced(path, read(path)))
    godot = argv[1] if len(argv) > 1 else os.environ.get("GODOT_BIN", "")
    validated = "validation skipped (no Godot binary)"
    if godot:
        result = run_dump(godot)
        if result is None:
            return 1
        errors, script_errors = result
        found.extend("invalid declaration  " + e for e in errors)
        found.extend(script_errors)
        validated = "%d scripts validated" % len(scripts)
    for v in found:
        print(v)
    if found:
        print("\nDeclare filters as `const <METHOD>_ABILITIES := [{...}, ...]` directly above"
              " func <method>(, one dict per printed ability, with only the keys"
              " TriggerEvent.SUPPORTED_KEYS lists for the method (ADR 0006;"
              " scripts/effects/README.md § Per-card scripts).")
        return 1
    print("ability declarations: OK (none in the retired form; placement checked in %d"
          " card scripts; %s)" % (len(scripts), validated))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
