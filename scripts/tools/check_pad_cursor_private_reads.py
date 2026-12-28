#!/usr/bin/env python3
r"""The tests read the pad cursor through its public members.

GamepadBoardNav (scenes/board/modules/gamepad_board_nav.gd) offers
`snapshot()` (element, mode, active, hovered card), `place_cursor(id)`,
`cursor_control()`, `debug_state()` and `debug_graph()`, so its internals can
change without breaking the UI tests
(hunterdurbin/godzilla-sim-issue-tracker#360 row 29, #370). This ratchet
counts the private members the tests still reach.

Scope: every .gd under tests/. The receiver is `nav` or `_nav`, a whole name,
also as a member (`board.nav._x`). Counted, as `<file>: <receiver>._<name>`
keys (one allowlist line per occurrence, gd_ratchet.py): what
gd_ratchet.private_reads finds (a `._x` read, write or call, also through a
cast or a `\` continuation; a member named by string), plus the node reached
by name, `get_node("GamepadBoardNav")._x` (keyed `GamepadBoardNav._x`).
Deliberate gaps: a variable with another name, and the verify scenarios
(.claude/skills/verify/), which are not tests.

pad_cursor_private_reads_allowlist.txt holds what is left: the cursor ring,
the visited history, the post-play return's state and a few helpers. The
snapshot does not cover them on purpose: a test need alone does not widen the
module's interface. The list only shrinks.

Built-in pattern self-test.

Usage: python3 scripts/tools/check_pad_cursor_private_reads.py [--update]
"""
import os
import re
import sys

from gd_ratchet import ROOT, Hits, private_reads, run, strip_comment

SCAN_DIR = "tests"
ALLOWLIST = os.path.join(ROOT, "scripts", "tools", "pad_cursor_private_reads_allowlist.txt")
RECEIVER = "_?nav"
NODE_RE = re.compile(r"get_node(?:_or_null)?\(\s*[\"'][^\"']*\bGamepadBoardNav[\"']\s*\)\s*\.\s*(_[A-Za-z]\w*)")


def gd_files():
    for dirpath, _dirs, files in os.walk(os.path.join(ROOT, SCAN_DIR)):
        for f in sorted(files):
            if f.endswith(".gd"):
                yield os.path.relpath(os.path.join(dirpath, f), ROOT)


def reads(text):
    """(line number, receiver, member name) per private read of the pad
    cursor in a GDScript source, in source order."""
    out = private_reads(text, RECEIVER, after_dot=True)
    for i, line in enumerate(text.split("\n"), 1):
        for m in NODE_RE.finditer(strip_comment(line)):
            out.append((i, "GamepadBoardNav", m.group(1)))
    return sorted(out)


def find_reads():
    hits = Hits()
    for path in gd_files():
        with open(os.path.join(ROOT, path), encoding="utf-8") as fh:
            text = fh.read()
        for lineno, recv, name in reads(text):
            hits.add("%s: %s.%s" % (path, recv, name), "%s:%d" % (path, lineno))
    return hits


def self_test():
    cases = {
        "\tassert(nav._element == \"bot_z2\", \"at %s\" % nav._element)": ["nav._element", "nav._element"],
        "\t_nav._confirm()": ["_nav._confirm"],
        "\tnav._pending_hand_return = true": ["nav._pending_hand_return"],
        "\tnav._map.clear_history()": ["nav._map"],
        "\tboard.nav._element": ["nav._element"],
        "\t(nav as GamepadBoardNav)._cursor": ["nav._cursor"],
        "\tnav \\\n\t\t._cursor": ["nav._cursor"],
        "\tnav.get(\"_mode\")": ["nav._mode"],
        "\tnav.call(&\"_confirm\")": ["nav._confirm"],
        "\tnav[\"_mode\"]": ["nav._mode"],
        "\tboard.get_node(\"GamepadBoardNav\")._confirm()": ["GamepadBoardNav._confirm"],
        "\tboard.get_node_or_null(\"GamepadBoardNav\")._mode": ["GamepadBoardNav._mode"],
        # Public members, other receivers, comments and strings.
        "\tnav.snapshot().element": [],
        "\tnav.place_cursor(\"bot_z2\")": [],
        "\tnav.debug_state()[\"choice_roaming\"]": [],
        "\tboard.get_node(\"GamepadBoardNav\").snapshot()": [],
        "\tmy_nav._x": [],
        "\tnavigator._x": [],
        "\tsel._nav_state": [],
        "\tx = 1 # nav._element": [],
        "\tprint(\"nav._element\")": [],
        # Deliberate gap: a variable with another name.
        "\tvar cursor := board.nav\n\tcursor._element": [],
    }
    ok = True
    for src, want in cases.items():
        got = ["%s.%s" % (recv, name) for _line, recv, name in reads(src)]
        if got != want:
            print("SELF-TEST mismatch (want %s got %s): %r" % (want, got, src))
            ok = False
    return ok


def main():
    if not self_test():
        return 1
    return run(
        sys.argv, find_reads(), ALLOWLIST,
        header="Private GamepadBoardNav members the tests still reach (hunterdurbin/godzilla-sim-issue-tracker#370).",
        name="check_pad_cursor_private_reads.py",
        new_label="NEW nav._<private> read",
        hint="Read the pad cursor through snapshot(), cursor_control(), debug_state() or debug_graph(), and "
             "place it with place_cursor(id) (scenes/board/modules/gamepad_board_nav.gd).")


if __name__ == "__main__":
    sys.exit(main())
