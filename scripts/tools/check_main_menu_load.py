#!/usr/bin/env python3
"""The main menu does not load the game board.

Naming a class (or preloading its file) loads that script and everything it
names in turn, before the scene can show. Through one class name the main menu
used to load the whole game board, most of a second on the start screen
(hunterdurbin/godzilla-sim-issue-tracker#464). A scene it only switches to is
given by path: `NetworkManager.change_scene("res://...")`.

Follows, from START, every class name, `preload("res://...")` and `extends`
path in the code (strings and comments left out; a preloaded scene counts for
the scripts it uses), and fails when one leads to a script in HEAVY, printing
the way there.

Usage: python3 scripts/tools/check_main_menu_load.py
"""
import os
import re
import sys

from gd_ratchet import ROOT, strip_comment

START = "scenes/menus/main_menu.gd"
HEAVY = {"scenes/board/game_board.gd"}
SKIP_DIRS = {"addons", "tests"}

CLASS_RE = re.compile(r"^class_name\s+(\w+)", re.M)
PATH_RE = re.compile(r'(?:\bpreload\(\s*|^\s*(?:class\s+\w+\s+)?extends\s+)"res://([^"]+)"', re.M)
SCENE_USE_RE = re.compile(r'path="res://([^"]+\.(?:gd|tscn))"')
WORD_RE = re.compile(r"\b[A-Z]\w*\b")
STRING_RE = re.compile(r'"(?:[^"\\]|\\.)*"|\'(?:[^\'\\]|\\.)*\'')


def way_to(start, heavy, read, classes):
    """The files from `start` to the first of `heavy` it loads, or None.
    `read(path)` gives a file's text ("" for none)."""
    came_from, queue = {start: None}, [start]
    while queue:
        path = queue.pop(0)
        if path in heavy:
            way = []
            while path:
                way.append(path)
                path = came_from[path]
            return way[::-1]
        for used in sorted(uses(path, read(path), classes)):
            if used not in came_from:
                came_from[used] = path
                queue.append(used)
    return None


def uses(path, text, classes):
    if path.endswith(".tscn"):
        return set(SCENE_USE_RE.findall(text))
    code = "\n".join(strip_comment(line) for line in text.split("\n"))
    found = {p for p in PATH_RE.findall(code) if p.endswith((".gd", ".tscn"))}
    words = set(WORD_RE.findall(STRING_RE.sub('""', code)))
    return found | {classes[w] for w in words if w in classes}


def self_test():
    files = {
        "menu.gd": "var a: Row\nfunc f():\n\tgo(\"res://board.tscn\") # Board\n",
        "row.gd": "class_name Row\n",
        "board.gd": "class_name Board\n",
        "board.tscn": '[ext_resource type="Script" path="res://board.gd" id="1"]',
        "by_name.gd": "class_name ByName\nvar b: Board\n",
        "by_scene.gd": 'const S := preload("res://board.tscn")\n',
        "by_base.gd": 'extends "res://by_scene.gd"\n',
    }
    classes = {"Row": "row.gd", "Board": "board.gd", "ByName": "by_name.gd"}
    read = lambda p: files.get(p, "")
    cases = {
        "menu.gd": None,
        "by_name.gd": ["by_name.gd", "board.gd"],
        "by_base.gd": ["by_base.gd", "by_scene.gd", "board.tscn", "board.gd"],
    }
    for start, want in cases.items():
        got = way_to(start, {"board.gd"}, read, classes)
        assert got == want, "self-test: %s gives %s, not %s" % (start, got, want)


def read_file(path):
    full = os.path.join(ROOT, path)
    if not os.path.isfile(full):
        return ""
    with open(full, encoding="utf-8") as fh:
        return fh.read()


def class_files():
    out = {}
    for top in ("scenes", "scripts"):
        for folder, dirs, names in os.walk(os.path.join(ROOT, top)):
            dirs[:] = [d for d in dirs if d not in SKIP_DIRS]
            for name in names:
                if name.endswith(".gd"):
                    path = os.path.relpath(os.path.join(folder, name), ROOT)
                    m = CLASS_RE.search(read_file(path))
                    if m:
                        out[m.group(1)] = path
    return out


def main():
    self_test()
    for path in [START, *HEAVY]:
        if not read_file(path):
            print("%s is gone: update START / HEAVY" % path)
            return 1
    way = way_to(START, HEAVY, read_file, class_files())
    if way:
        print("The main menu loads the game board with it:\n  " + "\n  -> ".join(way))
        print("\nGive a scene the menu only switches to by its path"
              " (hunterdurbin/godzilla-sim-issue-tracker#464).")
        return 1
    print("main menu load: OK (does not reach %s)" % ", ".join(sorted(HEAVY)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
