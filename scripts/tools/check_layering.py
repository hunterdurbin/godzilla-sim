#!/usr/bin/env python3
"""Ratchet: the logic layer (scripts/) does not reach into presentation (scenes/).

CLAUDE.md: "Presentation depends on logic, never the reverse."
(hunterdurbin/godzilla-sim-issue-tracker#291.) In scripts/**/*.gd outside
scripts/tools/, two kinds of reference are hits:

- a class: a word-bounded identifier naming a `class_name` declared in a
  scenes/**/*.gd file, matched after gd_ratchet.blank_strings_and_comments,
  so "Deck" in a string or comment is no hit. A member access (`x.Deck`) or
  a node path (`$Deck`, `%Deck`) names a field or a node, not the class;
- a path: a string literal starting `res://scenes/` in code (not in a
  comment): `preload(...)`, `load(...)`, `change_scene_to_file(...)`, or a
  constant later handed to one, `extends "res://scenes/..."`, a StringName
  `&"res://scenes/..."`, and a bare "res://scenes". Same rule, reached by
  path instead of name.

Known limits: a path built by concatenation ("res://" + "scenes/x.tscn",
or a constant directory plus a file name) is out of scope, and so is a
`uid://` reference to a scenes/ resource (the uid does not name its path).
A local identifier that happens to equal a scenes/ class_name is a hit:
rename it.

scripts/tools/ is exempt (user decision, 2026-12-22): dev tools may load
scenes. scripts/session/ is scanned like the rest.

Grandfathered hits live in layering_allowlist.txt as
`<file>: <ClassName>` or `<file>: res://scenes/...` keys, one line per
occurrence (no line numbers). A hit not allowlisted fails, and so does an
allowlisted one that no longer occurs, so the list only shrinks
(gd_ratchet.py).

Built-in pattern self-test.

Usage: python3 scripts/tools/check_layering.py [--update]
  --update  rewrite the allowlist from the current tree (review the diff:
            an addition needs a reason in the PR).
"""
import os
import re
import sys

import gd_ratchet
from gd_ratchet import ROOT, blank_strings_and_comments

SCAN_DIR = "scripts"
EXEMPT = ("scripts/tools/",)
SCENES_DIR = "scenes"
ALLOWLIST = os.path.join(os.path.dirname(os.path.abspath(__file__)), "layering_allowlist.txt")

CLASS_NAME_RE = re.compile(r"^class_name\s+([A-Za-z_]\w*)", re.M)
SCENE_PATH_RE = re.compile(r"""(["'])(res://scenes(?:/[^"'\n]*)?)\1""")


def gd_files(top):
    for dirpath, dirs, files in os.walk(os.path.join(ROOT, top)):
        dirs.sort()
        for f in sorted(files):
            if f.endswith(".gd"):
                yield os.path.relpath(os.path.join(dirpath, f), ROOT).replace(os.sep, "/")


def read(path):
    with open(os.path.join(ROOT, path), encoding="utf-8") as fh:
        return fh.read()


def scene_class_names():
    names = set()
    for path in gd_files(SCENES_DIR):
        names.update(CLASS_NAME_RE.findall(read(path)))
    return names


def class_ref_re(names):
    # Not after a word char, `.` (a member), `$` / `%` (a node path).
    return re.compile(r"(?<![\w.$%%])(%s)\b" % "|".join(sorted(names, key=lambda n: (-len(n), n))))


def scanned(path):
    return path.startswith(SCAN_DIR + "/") and not path.startswith(EXEMPT)


def layer_hits(path, text, ref_re):
    """(key, line number) per reference to a scenes/ class or path in `text`."""
    if not scanned(path):
        return
    blank = blank_strings_and_comments(text)
    for m in ref_re.finditer(blank):
        yield "%s: %s" % (path, m.group(1)), blank.count("\n", 0, m.start()) + 1
    for m in SCENE_PATH_RE.finditer(text):
        # A string in code keeps its quote and blanks its contents; in a
        # comment the quote itself is blanked.
        if blank[m.start()] == m.group(1):
            yield "%s: %s" % (path, m.group(2)), text.count("\n", 0, m.start()) + 1


def self_test():
    ref_re = class_ref_re({"GameBoard", "Deck", "BoardNavGraph", "StrategyTargetAsk", "BoardAsks"})
    cases = {
        # Class references in code.
        ("scripts/session/x.gd", "var b: GameBoard = null"): ["GameBoard"],
        ("scripts/session/x.gd", "\tvar g := BoardNavGraph.build({})"): ["BoardNavGraph"],
        ("scripts/bot/x.gd", "\tif node is Deck:"): ["Deck"],
        ("scripts/bot/x.gd", "\treturn n as GameBoard"): ["GameBoard"],
        ("scripts/core/x.gd", "func f(d: Deck, b: GameBoard) -> void:"): ["Deck", "GameBoard"],
        # The hunterdurbin/godzilla-sim-issue-tracker#278 shapes.
        ("scripts/session/x.gd", "\tvar a := StrategyTargetAsk.new()"): ["StrategyTargetAsk"],
        ("scripts/session/x.gd", "var board_asks: BoardAsks"): ["BoardAsks"],
        # Words in strings and comments, members, node paths, longer names.
        ("scripts/bot/x.gd", '\tprint("[Kaiju] Deck profile")'): [],
        ("scripts/bot/x.gd", "\t# --- Deck arrange ---"): [],
        ("scripts/session/x.gd", "## every GameBoard scene's root node"): [],
        ("scripts/session/x.gd", "\tif _board.name != \"GameBoard\":"): [],
        ("scripts/session/x.gd", '\tvar s := """GameBoard\nDeck"""'): [],
        ("scripts/session/x.gd", "\tvar n := ps.Deck"): [],
        ("scripts/session/x.gd", "\tvar n := $Deck"): [],
        ("scripts/session/x.gd", "\tvar n := %GameBoard"): [],
        ("scripts/session/x.gd", "\tvar d := DeckInfo.new()"): [],
        ("scripts/session/x.gd", "\tvar d := main_deck"): [],
        # Scene paths in code.
        ("scripts/session/x.gd", '\treturn preload("res://scenes/cards/Card.tscn")'): ["res://scenes/cards/Card.tscn"],
        ("scripts/server/x.gd", "const S := preload('res://scenes/board/modules/board_sfx.gd')"): ["res://scenes/board/modules/board_sfx.gd"],
        ("scripts/net/x.gd", '\tget_tree().change_scene_to_file("res://scenes/board/GameBoard.tscn")'): ["res://scenes/board/GameBoard.tscn"],
        ("scripts/net/x.gd", 'const BOARD := "res://scenes/board/GameBoard.tscn"'): ["res://scenes/board/GameBoard.tscn"],
        ("scripts/net/x.gd", '\tvar p = load("res://scenes/menus/MainMenu.tscn")'): ["res://scenes/menus/MainMenu.tscn"],
        ("scripts/net/x.gd", 'extends "res://scenes/board/modules/board_sfx.gd"'): ["res://scenes/board/modules/board_sfx.gd"],
        ("scripts/net/x.gd", '\tvar p := &"res://scenes/cards/Card.tscn"'): ["res://scenes/cards/Card.tscn"],
        ("scripts/session/x.gd", '@export var x: PackedScene = preload("res://scenes/board/PlayerBoard.tscn")'): ["res://scenes/board/PlayerBoard.tscn"],
        ("scripts/net/x.gd", 'const ROOT_DIR := "res://scenes"'): ["res://scenes"],
        ("scripts/net/x.gd", '\tvar p = load("res://scenesque/x.tscn")'): [],
        # Paths in comments, other roots.
        ("scripts/net/x.gd", '\t# was load("res://scenes/board/GameBoard.tscn")'): [],
        ("scripts/net/x.gd", '## preload("res://scenes/cards/Card.tscn") lives in the board'): [],
        ("scripts/net/x.gd", '\tvar p = load("res://scripts/core/game_state.gd")'): [],
        ("scripts/net/x.gd", '\tvar p = load("res://assets/scenes/x.png")'): [],
        # Out of scope: dev tools, presentation itself, tests.
        ("scripts/tools/nav_graph_audit.gd", "\tvar graph := BoardNavGraph.build({})"): [],
        ("scripts/tools/x.gd", 'const D := "res://scenes/board/"'): [],
        ("scenes/board/x.gd", "var b: GameBoard"): [],
        ("tests/unit/x.gd", 'var b := preload("res://scenes/board/GameBoard.tscn")'): [],
    }
    ok = True
    for (path, src), want in cases.items():
        got = sorted(key.split(": ", 1)[1] for key, _ in layer_hits(path, src, ref_re))
        if got != sorted(want):
            print("SELF-TEST mismatch (want %s got %s): %s: %s" % (want, got, path, src))
            ok = False
    lines = [n for _, n in layer_hits("scripts/x.gd", 'var a\n\nvar b: Deck\nvar c := "res://scenes/x"\n', ref_re)]
    if lines != [3, 4]:
        print("SELF-TEST mismatch (line numbers, want [3, 4] got %s)" % lines)
        ok = False
    names = CLASS_NAME_RE.findall("extends Node\nclass_name Foo\n\tclass_name Inner\nclass_name Bar extends Node\n")
    if names != ["Foo", "Bar"]:
        print("SELF-TEST mismatch (class_name parse, want ['Foo', 'Bar'] got %s)" % names)
        ok = False
    return ok


def find_hits():
    ref_re = class_ref_re(scene_class_names())
    hits = gd_ratchet.Hits()
    for path in gd_files(SCAN_DIR):
        for key, line in layer_hits(path, read(path), ref_re):
            hits.add(key, "%s:%d" % (path, line))
    return hits


def main():
    if not self_test():
        return 1
    return gd_ratchet.run(
        sys.argv, find_hits(), ALLOWLIST,
        header="Grandfathered scripts/ references to scenes/ classes and res://scenes/ paths (scripts/tools/ exempt).",
        name="check_layering.py",
        new_label="NEW scenes/ reference",
        hint="Presentation depends on logic, never the reverse (CLAUDE.md § Architecture"
             " rules): scripts/ outside scripts/tools/ names no scenes/ class_name and"
             " loads no res://scenes/ path (a local identifier that equals a scenes/"
             " class_name counts too: rename it). Move the code into scenes/, or invert the"
             " dependency (a signal, a port the presentation implements, a scene"
             " injected by its owner).")


if __name__ == "__main__":
    sys.exit(main())
