#!/usr/bin/env python3
"""Board modules read no private GameBoard member through `_board`.

A module reaches another module through GameBoard's public module fields
(`asks`, `look`, `selection`, ...), the board's own public members
(`action_pending`, `translated_text`, ...), the session
(`BoardModule.find_session`) or the board's MultiplayerSync
(`BoardModule.find_multiplayer_sync`), never through a private GameBoard
member (hunterdurbin/godzilla-sim-issue-tracker#280;
scenes/board/modules/README.md § Adding a module). A `_board._x` read
couples the module to the board's internals and hides the dependency:
renaming `_x` breaks the module only at runtime (`_board` is often an
untyped Node).

In scenes/board/modules/**/*.gd, comments and strings stripped, the ratchet
counts each `_board._<name>` (a read, a write or a call of any member whose
name starts with `_`) where `_board` is a whole name (not
`local_board._x`, not `x._board._y`). Keys are `<file>: _board._<name>`,
one allowlist line per occurrence (gd_ratchet.py), so the list only
shrinks. #280 step 13 cut the last ones: board_private_reads_allowlist.txt
starts empty. Make the member public on the board (or on the module that
owns it) instead.

Built-in pattern self-test.

Usage: python3 scripts/tools/check_board_private_reads.py [--update]
"""
import os
import re
import sys

from gd_ratchet import ROOT, Hits, blank_strings_and_comments, run

SCOPE = os.path.join("scenes", "board", "modules")
ALLOWLIST = os.path.join(ROOT, "scripts", "tools", "board_private_reads_allowlist.txt")
READ_RE = re.compile(r"(?<![\w.])_board\s*\.\s*(_[A-Za-z]\w*)")


def module_files():
    for dirpath, _dirs, files in os.walk(os.path.join(ROOT, SCOPE)):
        for f in sorted(files):
            if f.endswith(".gd"):
                yield os.path.relpath(os.path.join(dirpath, f), ROOT)


def reads(text):
    """(line number, member name) per `_board._<name>` in a GDScript source,
    comments and string contents ignored."""
    clean = blank_strings_and_comments(text)
    for m in READ_RE.finditer(clean):
        yield clean.count("\n", 0, m.start()) + 1, m.group(1)


def find_reads():
    hits = Hits()
    for path in module_files():
        with open(os.path.join(ROOT, path), encoding="utf-8") as fh:
            text = fh.read()
        for lineno, name in reads(text):
            hits.add("%s: _board.%s" % (path, name), "%s:%d" % (path, lineno))
    return hits


def self_test():
    cases = {
        "\t_board._sync.flush_broadcast()": ["_sync"],
        "\t_board._action_pending = false": ["_action_pending"],
        "\tif _board._awaiting_confirmation:": ["_awaiting_confirmation"],
        "\t_board._update_tracker_collapse()": ["_update_tracker_collapse"],
        "\tvar f := _board._resolve_translated_text": ["_resolve_translated_text"],
        "\t_board._sync.send_to_peers(_board._sync._rpc_x)": ["_sync", "_sync"],
        # Public members, other receivers, comments and strings.
        "\t_board.action_pending = false": [],
        "\t_board.selection.update_action_buttons(a)": [],
        "\t_sync._rpc_concede.rpc_id(1)": [],
        "\tlocal_board._sync_monster(s, 0, 0)": [],
        "\tself._board._x()": [],
        "\tx = 1 # _board._sync.flush_broadcast()": [],
        "\tprint(\"_board._sync\")": [],
        "## the ui_cancel ladder in game_board._input": [],
    }
    ok = True
    for src, want in cases.items():
        got = [name for _line, name in reads(src)]
        if got != want:
            print("SELF-TEST mismatch (want %s got %s): %s" % (want, got, src))
            ok = False
    return ok


def main():
    if not self_test():
        return 1
    return run(
        sys.argv, find_reads(), ALLOWLIST,
        header="Private GameBoard members read through `_board` in scenes/board/modules/ (hunterdurbin/godzilla-sim-issue-tracker#280).",
        name="check_board_private_reads.py",
        new_label="NEW _board._<private> read",
        hint="Make the member public on GameBoard (or on the module that owns it), or reach the "
             "module / session / MultiplayerSync directly (scenes/board/modules/README.md § Adding a module).")


if __name__ == "__main__":
    sys.exit(main())
