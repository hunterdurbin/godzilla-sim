#!/usr/bin/env python3
"""Board UI tests pin the card-flight speed.

A board UI test (tests/ui/*.gd) that builds a GameBoard must set
`FlightQueue.forced_mode` itself or extend the lesson driver
(tests/ui/lesson_ui_driver.gd, which sets it). Otherwise the speed comes
from the player's settings.cfg: at Fast or Normal a flight hides its cards
and holds pile and rage counts until it lands, so a test that reads the
board mid-flight races the queue and fails on one machine but not another;
pinning the speed keeps the test independent of settings.cfg
(hunterdurbin/godzilla-sim-issue-tracker#300; the flights landed in
hunterdurbin/godzilla-sim-issue-tracker#239).

"Builds a GameBoard" = names one of BOARD_SCENES (comments stripped): the
board itself and the scenes that host one. A new scene that hosts a board
goes in BOARD_SCENES. The check also fails when the lesson driver stops
setting the mode. Strict: no allow-list. Built-in self-test.

Usage: python3 scripts/tools/check_ui_test_flight_mode.py
"""
import glob
import os
import re
import sys

import gd_ratchet

UI_TESTS = "tests/ui"
DRIVER = "tests/ui/lesson_ui_driver.gd"
# Scenes whose instance builds a GameBoard.
BOARD_SCENES = (
    "res://scenes/board/GameBoard.tscn",
    "res://scenes/tutorial/LessonScene.tscn",  # lesson_scene.gd instantiates the board
    "res://scenes/tutorial/LessonSelect.tscn",  # hosts a LessonScene
)
SETS_MODE_RE = re.compile(r"\bFlightQueue\s*\.\s*forced_mode\s*=[^=]")
EXTENDS_DRIVER_RE = re.compile(r'^extends\s+"res://%s"' % re.escape(DRIVER), re.M)


def code_of(lines):
    return "\n".join(gd_ratchet.strip_comment(l) for l in lines)


def verdict(code):
    """None when the test is fine, else why not."""
    if not any(scene in code for scene in BOARD_SCENES):
        return None
    if SETS_MODE_RE.search(code) or EXTENDS_DRIVER_RE.search(code):
        return None
    return "builds a GameBoard but neither sets FlightQueue.forced_mode nor extends lesson_ui_driver.gd"


def self_test():
    board = '\tvar b = load("res://scenes/board/GameBoard.tscn").instantiate()'
    mode = "\tFlightQueue.forced_mode = GameSettings.AnimationSpeed.OFF"
    cases = {
        board: False,
        board + "\n" + mode: True,
        mode + "\n" + board: True,
        board + "\n\tFlightQueue.forced_mode = -1": True,
        board + "\n\tif FlightQueue.forced_mode == 0: pass": False,
        board + "\n\t# FlightQueue.forced_mode = GameSettings.AnimationSpeed.OFF": False,
        'const S := preload("res://scenes/tutorial/LessonSelect.tscn")': False,
        'const S := preload("res://scenes/tutorial/LessonScene.tscn")': False,
        'extends "res://tests/ui/lesson_ui_driver.gd"\n'
        'const S := preload("res://scenes/tutorial/LessonScene.tscn")': True,
        '\tvar e = load("res://scenes/menus/Extras.tscn").instantiate()': True,
        '\t# load("res://scenes/board/GameBoard.tscn")': True,
    }
    bad = []
    for src, ok in cases.items():
        got = verdict(code_of(src.split("\n"))) is None
        if got != ok:
            bad.append("%r -> %s (want %s)" % (src, "ok" if got else "flagged", "ok" if ok else "flagged"))
    for b in bad:
        print("SELF-TEST mismatch: " + b)
    return not bad


def main():
    if not self_test():
        return 1
    failures = []
    if not SETS_MODE_RE.search(code_of(gd_ratchet.read_lines(DRIVER))):
        failures.append("%s: the lesson driver no longer sets FlightQueue.forced_mode" % DRIVER)
    tests = sorted(os.path.relpath(p, gd_ratchet.ROOT)
                   for p in glob.glob(os.path.join(gd_ratchet.ROOT, UI_TESTS, "*.gd")))
    for path in tests:
        why = verdict(code_of(gd_ratchet.read_lines(path)))
        if why:
            failures.append("%s: %s" % (path, why))
    for f in failures:
        print("UI TEST FLIGHT MODE  " + f)
    if failures:
        print("\nSet `FlightQueue.forced_mode = GameSettings.AnimationSpeed.OFF` before the board"
              " is built (tests/README.md, scenes/board/modules/README.md FlightQueue row).")
        return 1
    print("check_ui_test_flight_mode.py: OK (%d UI tests)" % len(tests))
    return 0


if __name__ == "__main__":
    sys.exit(main())
