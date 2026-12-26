#!/usr/bin/env python3
"""Every board layer comes from BoardZ (scenes/board/board_z.gd).

The board draws everything as Controls under the GameBoard, so a z_index is
an absolute layer: a number picked by hand ("above the prompts, z 100")
drifts, and a tie between bands goes to whatever was made last (a
follow-up's flight stand-in covered the Showcase before it:
hunterdurbin/godzilla-sim-issue-tracker#255). BoardZ names every band.

Flags, outside board_z.gd:
- in a .gd file under GD_DIRS, a `z_index` assignment (`=`, `+=`, `-=`)
  whose right side holds a number literal (`z_index = 100`,
  `card.z_index = 0`, `z_index = BoardZ.HOVER + 1`); comments and strings
  are ignored;
- in a .tscn file under TSCN_DIRS, a `z_index = N` property line: set the
  layer from the node's script (`_init`, so a host can still lower it
  before adding it).

Out of scope: the deck builder, menus and tutorial (no flights; the
tutorial's LessonLayer is its own CanvasLayer).

Usage: python3 scripts/tools/check_board_z.py
"""
import os
import re
import sys

from gd_ratchet import ROOT, blank_strings_and_comments

GD_DIRS = ("scenes/board", "scenes/replay", "scenes/cards", "scenes/slots")
TSCN_DIRS = ("scenes/board", "scenes/replay")
CONSTANTS = "scenes/board/board_z.gd"
# `z_index` assigned: group 1 is the right side.
ASSIGN_RE = re.compile(r"\bz_index\s*(?:[+\-]?=)(?!=)\s*(.*)$")
NUMBER_RE = re.compile(r"(?<![\w.])\d")
TSCN_RE = re.compile(r"^\s*z_index\s*=\s*-?\d")


def files(dirs, ext):
    for d in dirs:
        for dirpath, _dirs, names in os.walk(os.path.join(ROOT, d)):
            for f in sorted(names):
                if f.endswith(ext):
                    yield os.path.relpath(os.path.join(dirpath, f), ROOT)


def gd_violations(path, text):
    if path == CONSTANTS:
        return
    code = blank_strings_and_comments(text).split("\n")
    raw = text.split("\n")
    for i, line in enumerate(code, 1):
        m = ASSIGN_RE.search(line)
        if m and NUMBER_RE.search(m.group(1)):
            yield "%s:%d  %s" % (path, i, raw[i - 1].strip())


def tscn_violations(path, text):
    for i, line in enumerate(text.split("\n"), 1):
        if TSCN_RE.match(line):
            yield "%s:%d  %s" % (path, i, line.strip())


def self_test():
    gd = {
        "\tz_index = 100": True,
        "\tcard.z_index = 0": True,
        "\tfly.z_index = BoardZ.FLIGHT - 2": True,
        "\tz_index += 1": True,
        "\tz_index = -1": True,
        "\tz_index = BoardZ.HOVER": False,
        "\tfly.z_index = BoardZ.stand_in_z(below)": False,
        "\tz_index = _pre_hover_z_index": False,
        "\tcard.z_index = target_z": False,
        "\tif z_index == 0:": False,
        "\tx()  # z_index = 100": False,
        "\tprint(\"z_index = 5\")": False,
        "\tz_index = BoardZ.CARD_ATTENTION  # z_index = 3": False,
        "\tvar z2 := 5": False,
    }
    bad = [src for src, expect in gd.items()
           if bool(list(gd_violations("scenes/board/x.gd", src + "\n"))) != expect]
    if list(gd_violations(CONSTANTS, "\tz_index = 100\n")):
        bad.append("the constants file is exempt")
    tscn = {"z_index = 150": True, "z_index = -3": True, "z_as_relative = false": False,
            "layout_mode = 1": False}
    bad += [src for src, expect in tscn.items()
            if bool(list(tscn_violations("scenes/board/X.tscn", src))) != expect]
    for b in bad:
        print("SELF-TEST mismatch: " + b)
    return not bad


def main():
    if not self_test():
        return 1
    if not os.path.exists(os.path.join(ROOT, CONSTANTS)):
        print("BoardZ is gone: " + CONSTANTS)
        return 1
    found = []
    for path in files(GD_DIRS, ".gd"):
        with open(os.path.join(ROOT, path), encoding="utf-8") as fh:
            found.extend(gd_violations(path, fh.read()))
    for path in files(TSCN_DIRS, ".tscn"):
        with open(os.path.join(ROOT, path), encoding="utf-8") as fh:
            found.extend(tscn_violations(path, fh.read()))
    for v in found:
        print("raw z_index  " + v)
    if found:
        print("\nName the layer from BoardZ (scenes/board/board_z.gd, its band table);"
              " add a band there when none fits (hunterdurbin/godzilla-sim-issue-tracker#255).")
        return 1
    print("board z_index from BoardZ: OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
