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
- in a .gd file under GD_DIRS, `z_index` named as a string property
  (`set("z_index", 100)`, `tween_property(card, "z_index", 100, 0.2)`,
  `&"z_index"`, `^"z_index"`) whose value argument, the one right after
  the name, holds a number literal;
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
TSCN_DIRS = ("scenes/board", "scenes/replay", "scenes/cards", "scenes/slots")
CONSTANTS = "scenes/board/board_z.gd"
# `z_index` assigned: group 1 is the right side.
ASSIGN_RE = re.compile(r"\bz_index\s*(?:[+\-]?=)(?!=)\s*(.*)$")
NUMBER_RE = re.compile(r"(?<![\w.])\d")
TSCN_RE = re.compile(r"^\s*z_index\s*=\s*-?\d")
# `z_index` as a string property name (set, tween_property, ...).
STR_PROP_RE = re.compile(r"[&^]?([\"'])z_index\1")


def files(dirs, ext):
    for d in dirs:
        for dirpath, _dirs, names in os.walk(os.path.join(ROOT, d)):
            for f in sorted(names):
                if f.endswith(ext):
                    yield os.path.relpath(os.path.join(dirpath, f), ROOT)


def _value_arg(code, start):
    """The argument after the one ending at `start` in a blanked code line:
    from the next top-level comma to the comma or bracket closing it; ""
    when no comma follows."""
    rest = code[start:].lstrip()
    if not rest.startswith(","):
        return ""
    depth, out = 0, []
    for ch in rest[1:]:
        if ch in "([{":
            depth += 1
        elif ch in ")]}":
            if depth == 0:
                break
            depth -= 1
        elif ch == "," and depth == 0:
            break
        out.append(ch)
    return "".join(out)


def _string_prop_set(raw_line, code_line):
    """Whether the line names `z_index` as a string property (a real string,
    not a comment) with a number literal in its value argument."""
    for m in STR_PROP_RE.finditer(raw_line):
        q = m.start(1)
        # A string keeps its quotes in the blanked line; a comment does not.
        if q >= len(code_line) or code_line[q] != m.group(1):
            continue
        if NUMBER_RE.search(_value_arg(code_line, m.end())):
            return True
    return False


def gd_violations(path, text):
    if path == CONSTANTS:
        return
    code = blank_strings_and_comments(text).split("\n")
    raw = text.split("\n")
    for i, line in enumerate(code, 1):
        m = ASSIGN_RE.search(line)
        if (m and NUMBER_RE.search(m.group(1))) or _string_prop_set(raw[i - 1], line):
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
        "\tcard.set(\"z_index\", 100)": True,
        "\tset(&\"z_index\", BoardZ.HOVER + 1)": True,
        "\ttw.tween_property(card, \"z_index\", 100, 0.2)": True,
        "\ttw.tween_property(card, ^'z_index', -1, 0.2)": True,
        "\tcard.set(\"z_index\", BoardZ.HOVER)": False,
        "\ttw.tween_property(card, \"z_index\", BoardZ.FLIGHT, 0.2)": False,
        "\ttw.tween_property(card, \"z_index\", f(1), 0.2)": True,
        "\tcard.get(\"z_index\")": False,
        "\tx(1)  # set(\"z_index\", 100)": False,
        "\tprint(\"set('z_index', 100)\")": False,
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
