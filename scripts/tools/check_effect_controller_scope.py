#!/usr/bin/env python3
"""Guard: every engine site that runs card code opens the effect controller scope.

Who caused a destroy, a discard from the hand or a monster move is the effect
controller (CheckTiming.effect_controller_id): the player whose card's code is
running now. The "caused_by_opponent" gates (EBP01-075 "cannot be <Destroy> by
your opponent's effects", EBP04-046 "discarded from your hand by your
opponent's effect", EBP04-076 "cannot be moved by your opponent's effects")
and the destroy log line read it (hunterdurbin/godzilla-sim-issue-tracker#49).
CheckTiming.run_effect opens it for every ability it resolves; an engine site
that calls a card hook outside it (an on_destroy resolved on the spot, a play
cost, a Rage-reset replacement, a strategy-discard intercept) must open it
itself — otherwise the card's destroy, discard or move counts as a rule, or as
whichever card code was running before.

Scans the engine (scripts/effects/*.gd and scripts/core/**). A site is a call of a card
hook that can act — `<x>effect.on_*(` / `apply_*(` / `should_*(`, awaited or
not — or a standby `callback.call(`. It must have
`check_timing.open_controller(` (or, in check_timing.gd, `open_controller(`)
within the LOOKBACK lines above it and `close_controller(` within the
LOOKAHEAD lines below it, in the same function (an unclosed scope would leak
into the rule code after it). Calls inside a lambda
(`func(...):` body) or bound into a standby entry (`.bind(`) are exempt: those
run as standby callbacks, inside run_effect's scope. EXEMPT lists the named
top-level functions that are themselves standby callbacks.

Usage: python3 scripts/tools/check_effect_controller_scope.py
"""
import glob
import os
import re
import sys

from gd_ratchet import EFFECTS_DIR, ROOT, strip_comment

LOOKBACK = 4
LOOKAHEAD = 4
SITE_RE = re.compile(
    r"\b(?:[A-Za-z_]\w*\.)*\w*effect\.(?:on_\w+|apply_\w+|should_\w+)\s*\(|\bcallback\.call\s*\(")
TOP_FUNC_RE = re.compile(r"^(?:static\s+)?func\s+(\w+)\s*\(")
LAMBDA_RE = re.compile(r"\bfunc\s*\(")

# (file basename, function) -> why the site needs no scope of its own.
EXEMPT = {
    ("trigger_dispatcher.gd", "_resolve_discarded_for_invasion"):
        "a standby entry's callback: run_effect opens its controller's scope",
}


def indent(line):
    return len(line) - len(line.lstrip("\t "))


def in_lambda(lines, idx):
    """True when lines[idx] sits in a lambda body rather than directly in a
    top-level func: walk up to the nearest less-indented line opening a func."""
    depth = indent(lines[idx])
    for j in range(idx - 1, -1, -1):
        line = lines[j]
        if not line.strip() or indent(line) >= depth:
            continue
        if TOP_FUNC_RE.match(line):
            return False
        if LAMBDA_RE.search(line):
            return True
        depth = indent(line)
    return False


def enclosing_func(lines, idx):
    for j in range(idx, -1, -1):
        m = TOP_FUNC_RE.match(lines[j])
        if m:
            return m.group(1)
    return ""


def violations(path, lines):
    base = os.path.basename(path)
    for i, line in enumerate(lines):
        m = SITE_RE.search(line)
        if not m or ".bind(" in line[m.start():] or in_lambda(lines, i):
            continue
        if (base, enclosing_func(lines, i)) in EXEMPT:
            continue
        before = lines[max(0, i - LOOKBACK):i]
        after = lines[i + 1:i + 1 + LOOKAHEAD]
        if not any("open_controller(" in w for w in before):
            yield "%s:%d  ->  %s  (no open_controller above)" % (path, i + 1, line.strip())
        elif not any("close_controller(" in w for w in after):
            yield "%s:%d  ->  %s  (no close_controller below)" % (path, i + 1, line.strip())


def self_test():
    cases = [
        ("unscoped await", ["func f() -> void:", "\tawait effect.on_destroy(ctx, 2)"], True),
        ("unscoped sync", ["func f() -> bool:", "\treturn effect.on_would_be_destroyed(ctx)"], True),
        ("unscoped should_", ["func f() -> void:", "\tvar x = await effect.should_intercept_strategy_discard(c, d)"], True),
        ("unscoped callback", ["func f() -> void:", "\tawait callback.call()"], True),
        ("scoped", ["func f() -> void:", "\tvar saved := check_timing.open_controller(pid, card)",
                    "\t@warning_ignore(\"redundant_await\")", "\tawait effect.on_destroy(ctx, 2)",
                    "\tcheck_timing.close_controller(saved)"], False),
        ("never closed", ["func f() -> void:", "\tvar saved := check_timing.open_controller(pid, card)",
                          "\tawait effect.on_destroy(ctx, 2)", "\tdo_rule()"], True),
        ("lambda", ["func f() -> void:", "\tvar cb := func():", "\t\tawait effect.on_revenge(ctx)"], False),
        ("bound", ["func f() -> void:", "\tentries.append(_entry(p, c, m, effect.on_enter.bind(ctx)))"], False),
        ("query", ["func f() -> bool:", "\treturn effect.can_be_destroyed(ctx)"], False),
        ("too far", ["func f() -> void:", "\tvar saved := check_timing.open_controller(pid, card)",
                     "\ta()", "\tb()", "\tc()", "\td()", "\tawait effect.on_destroy(ctx, 2)"], True),
    ]
    bad = [name for name, src, expect in cases
           if bool(list(violations("scripts/effects/x.gd", src))) != expect]
    exempt = ["func _resolve_discarded_for_invasion(p, c, ctx) -> void:",
              "\tif effect and effect.on_discarded_for_invasion(ctx):"]
    if list(violations("scripts/effects/trigger_dispatcher.gd", exempt)):
        bad.append("exempt standby callback flagged")
    for b in bad:
        print("SELF-TEST mismatch: " + b)
    return not bad


def main():
    if not self_test():
        return 1
    found = []
    sites = 0
    paths = sorted(glob.glob(os.path.join(EFFECTS_DIR, "*.gd"))
                   + glob.glob(os.path.join(ROOT, "scripts", "core", "**", "*.gd"), recursive=True))
    for path in paths:
        rel = os.path.relpath(path, ROOT)
        with open(path, encoding="utf-8") as fh:
            lines = [strip_comment(l.rstrip("\n")) for l in fh]
        sites += sum(1 for i, l in enumerate(lines) if SITE_RE.search(l) and not in_lambda(lines, i))
        found.extend(violations(rel, lines))
    for v in found:
        print("UNSCOPED card code  " + v)
    if found:
        print("\nOpen the effect controller scope around the card hook:"
              " `var saved := check_timing.open_controller(player_id, card)` before it,"
              " `check_timing.close_controller(saved)` after it — the caused_by_opponent"
              " gates read it (hunterdurbin/godzilla-sim-issue-tracker#49).")
        return 1
    print("effect controller scope: OK (%d direct sites)" % sites)
    return 0


if __name__ == "__main__":
    sys.exit(main())
