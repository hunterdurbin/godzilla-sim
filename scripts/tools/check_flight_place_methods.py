#!/usr/bin/env python3
"""PlayerBoard's old card-flight methods stay gone: places replaced them.

FlightQueue reaches each end of a card flight through a FlightPlace
(docs/architecture/maintainability-patterns.md § T4,
hunterdurbin/godzilla-sim-issue-tracker#265,
hunterdurbin/godzilla-sim-issue-tracker#266). The twelve PlayerBoard
methods the queue used to drive itself are all deleted; the check bans
their names so they cannot come back.

Flags a call of one of them (`name(` or `.name(`, not its `func` line)
under scripts/ and scenes/ outside scenes/board/player_board.gd.
flight_place_methods_allowlist.txt is empty and stays empty: reach a
board place through its FlightPlace instead. A single-line pattern grep:
a method passed as a Callable without its parentheses slips through.
Tests (tests/) and the verify scenarios are not scanned.

Usage: python3 scripts/tools/check_flight_place_methods.py [--update]
"""
import os
import re
import sys

from gd_ratchet import ROOT, Hits, read_lines, run

SCAN_DIRS = ("scripts", "scenes")
OWNER = "scenes/board/player_board.gd"
ALLOWLIST = os.path.join(ROOT, "scripts", "tools", "flight_place_methods_allowlist.txt")
METHODS = (
    "hold_count", "hold_arrivals", "hold_departures", "release_departure", "land_arrival",
    "release_flight_holds", "claim_hand_departures", "claim_hand_arrivals", "land_hand_card",
    "flight_rect", "flight_target", "field_card",
)
CALL_RE = re.compile(r"(?<![\w])(?:%s)\s*\(" % "|".join(METHODS))
FUNC_RE = re.compile(r"^\s*(?:static\s+)?func\s")


def gd_files():
    for d in SCAN_DIRS:
        for dirpath, _dirs, files in os.walk(os.path.join(ROOT, d)):
            for f in sorted(files):
                if f.endswith(".gd"):
                    yield os.path.relpath(os.path.join(dirpath, f), ROOT)


def method_calls(path, lines):
    """(key, line number) for each call of the twelve banned names
    outside the owner."""
    if path == OWNER:
        return
    for i, line in enumerate(lines, 1):
        if not FUNC_RE.match(line) and CALL_RE.search(line):
            yield "%s: %s" % (path, line.strip()), i


def self_test():
    cases = {
        ("scenes/x.gd", "\tsrc.hold_count(area, -1)"): True,
        ("scenes/x.gd", "\tvar r := pb.flight_rect(area, index) if pb else Rect2()"): True,
        ("scenes/x.gd", "\tboard.release_flight_holds()"): True,
        ("scenes/x.gd", "\tvar c: Array = dest.claim_hand_arrivals([id])"): True,
        ("scenes/x.gd", "\tvar d := field_card (area, 0)"): True,
        (OWNER, "\thold_count(area, 1)"): False,
        ("scenes/x.gd", "func flight_rect(area: String, index: int = -1) -> Rect2:"): False,
        ("scenes/x.gd", "\tstatic func land_hand_card(card: Control) -> void:"): False,
        ("scenes/x.gd", "\tvar out: Array = _claim_hand_departures(seat, ids)"): False,
        ("scenes/x.gd", "\tplace.claim_hand_departures = _claim_hand_departures"): False,
        ("scenes/x.gd", "\tvar d: Array = legacy.claim_hand_departures.call(seat, ids)"): False,
        ("scenes/x.gd", "\tvar r := pose.rect()"): False,
        ("scenes/x.gd", "\tvar rects := log_location_rects(area, index, false)"): False,
    }
    bad = [src for (path, src), expect in cases.items()
           if any(True for _ in method_calls(path, [src])) != expect]
    for b in bad:
        print("SELF-TEST mismatch: " + b)
    return not bad


def main(argv):
    if not self_test():
        return 1
    hits = Hits()
    for path in gd_files():
        for key, line in method_calls(path, read_lines(path)):
            hits.add(key, "%s:%d" % (path, line))
    return run(argv, hits, ALLOWLIST,
               "Calls of PlayerBoard's old flight methods (twelve banned, none left; § T4). Stays empty.",
               "check_flight_place_methods.py", "NEW flight method call",
               "Reach a board place through its FlightPlace (PlayerBoard.flight_place(area, index):"
               " hold, pose, take_off, land, reset); PlayerBoard's old flight methods are gone"
               " (docs/architecture/maintainability-patterns.md § T4).")


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
