#!/usr/bin/env python3
"""The trigger gate reads the turn and phase from its event, never live.

TriggerGate decides whether a printed ability triggers (or a filtered query
virtual is consulted) from a TriggerEvent its caller built
(ADR 0006; hunterdurbin/godzilla-sim-issue-tracker#112 rows 15 and 20). The
event carries the turn player and phase as the caller's view sees them: the
live ones from EffectModule._live_event, a counter view's from
EffectQueries._view_event. Those factories are the only code that reads them
for the gate, so a counter view can't mislead a key, and the event names the
watcher's master, so the gate never searches the board for it.

Flags, in scripts/effects/trigger_gate.gd, trigger_event.gd and
trigger_filters.gd (comments stripped), any `current_player_id` or
`current_phase` (GameState's live turn and phase) and any `_master_of` (the
old area scan for a card's master). No allow-list. Built-in pattern self-test.

Usage: python3 scripts/tools/check_trigger_gate_reads.py
"""
import os
import re
import sys

from gd_ratchet import ROOT, strip_comment

FILES = (
    "scripts/effects/trigger_gate.gd",
    "scripts/effects/trigger_event.gd",
    "scripts/effects/trigger_filters.gd",
)
BANNED_RE = re.compile(r"\b(current_player_id|current_phase|_master_of)\b")


def violations(path, lines):
    for i, line in enumerate(lines, 1):
        if BANNED_RE.search(strip_comment(line)):
            yield "%s:%d  %s" % (path, i, line.strip())


def self_test():
    p = FILES[0]
    cases = {
        "\tvar own := _game_state.current_player_id == event.master_id": True,
        "\tif int(value) != _game_state.current_phase:": True,
        "\tvar master := _master_of(card)": True,
        "\treturn TriggerEvent.new(m).in_turn(gs.current_player_id, gs.current_phase)": True,
        "\treturn bool(value) == (event.turn_player_id == event.master_id)": False,
        "\treturn int(value) == event.phase": False,
        "\tx()  # never game_state.current_phase": False,
        "\tvar current_phases := 0": False,
    }
    bad = [src for src, expect in cases.items() if bool(list(violations(p, [src]))) != expect]
    for b in bad:
        print("SELF-TEST mismatch: " + b)
    return not bad


def main():
    if not self_test():
        return 1
    found = []
    missing = []
    for path in FILES:
        full = os.path.join(ROOT, path)
        if not os.path.exists(full):
            missing.append(path)
            continue
        with open(full, encoding="utf-8") as fh:
            found.extend(violations(path, [line.rstrip("\n") for line in fh]))
    for v in found:
        print("TRIGGER GATE reads live state  " + v)
    for p in missing:
        print("FILES entry no longer exists: " + p)
    if found:
        print("\nRead the turn and phase from the TriggerEvent (event.turn_player_id,"
              " event.phase) and the master from event.master_id: the event"
              " factories (_live_event / _view_event) set them.")
    if found or missing:
        return 1
    print("trigger gate reads: OK (%d files read no live turn, phase or master scan)" % len(FILES))
    return 0


if __name__ == "__main__":
    sys.exit(main())
