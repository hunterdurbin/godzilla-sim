#!/usr/bin/env python3
"""The engine awaits only decisions (and the coroutines that ask them).

TurnManager.teardown frees an abandoned match (GLOSSARY.md) by resuming every
open decision at once, while the engine is still wired
(hunterdurbin/godzilla-sim-issue-tracker#192, scripts/core/README.md
§ Teardown). That holds only if engine code never parks on anything else: a
timer, a frame or another signal would resume later, into a match whose
modules teardown has unwired, or never, and leak it.

Flags, in scripts/core/ and scripts/effects/:
- an `await` on a bare signal (no call in the awaited expression), except
  the PlayerInput's own decision signals in ALLOWED;
- an `await` on a timer or a frame (create_timer, process_frame,
  physics_frame).
An `await` on a call (`await h.select_choice(...)`, `await _resolve(...)`)
is a coroutine of the engine, which itself follows this rule.

Usage: python3 scripts/tools/check_engine_awaits.py
"""
import os
import re
import sys

from gd_ratchet import ROOT, strip_comment

SCAN_DIRS = ("scripts/core", "scripts/effects")
# Bare signal awaits allowed, per file, each with the reason.
ALLOWED = {
    ("scripts/core/input/signal_player_input.gd", "_answer_delivered"): "an open decision; teardown emits it",
    ("scripts/core/input/lesson_player_input.gd", "_released"): "a lesson hold; teardown resumes it",
}
AWAIT_RE = re.compile(r"\bawait\s+(.+)$")
TIMER_RE = re.compile(r"\b(create_timer|process_frame|physics_frame)\b")


def gd_files():
    for d in SCAN_DIRS:
        for dirpath, _dirs, files in os.walk(os.path.join(ROOT, d)):
            for f in sorted(files):
                if f.endswith(".gd"):
                    yield os.path.relpath(os.path.join(dirpath, f), ROOT)


def violations(path, lines):
    for i, line in enumerate(lines, 1):
        m = AWAIT_RE.search(line)
        if not m:
            continue
        expr = m.group(1).strip()
        if TIMER_RE.search(expr):
            yield "%s:%d  timer/frame await: %s" % (path, i, line.strip())
        elif "(" not in expr and (path, expr) not in ALLOWED:
            yield "%s:%d  signal await: %s" % (path, i, line.strip())


def self_test():
    cases = {
        ("scripts/effects/x.gd", "\tvar i: int = await h.select_choice(0, opts, p)"): False,
        ("scripts/effects/x.gd", "\tawait _resolve_stack("): False,
        ("scripts/core/turn_manager.gd", "\tawait player_input.confirm_step(pid, p, s)"): False,
        ("scripts/core/input/signal_player_input.gd", "\t\tawait _answer_delivered"): False,
        ("scripts/core/input/lesson_player_input.gd", "\t\tawait _released"): False,
        ("scripts/effects/x.gd", "\tawait _answer_delivered"): True,
        ("scripts/effects/x.gd", "\tawait events.cards_drawn"): True,
        ("scripts/effects/x.gd", "\tawait tree.create_timer(0.5).timeout"): True,
        ("scripts/core/x.gd", "\tawait tree.process_frame"): True,
        ("scripts/effects/x.gd", strip_comment("\tx()  # await events.cards_drawn")): False,
    }
    bad = [src for (path, src), expect in cases.items()
           if bool(list(violations(path, [src]))) != expect]
    for b in bad:
        print("SELF-TEST mismatch: " + b)
    return not bad


def main():
    if not self_test():
        return 1
    found = []
    for path in gd_files():
        with open(os.path.join(ROOT, path), encoding="utf-8") as fh:
            lines = [strip_comment(l.rstrip("\n")) for l in fh]
        found.extend(violations(path, lines))
    stale = [p for (p, _s) in ALLOWED if not os.path.exists(os.path.join(ROOT, p))]
    for v in found:
        print("ENGINE AWAIT  " + v)
    for p in stale:
        print("ALLOWED entry no longer exists: " + p)
    if found:
        print("\nEngine code awaits only decisions (input.*) and engine coroutines:"
              " teardown resumes open decisions to free an abandoned match"
              " (scripts/core/README.md § Teardown).")
    if found or stale:
        return 1
    print("engine awaits: OK (decisions and engine coroutines only)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
