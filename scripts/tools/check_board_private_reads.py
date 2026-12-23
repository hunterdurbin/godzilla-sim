#!/usr/bin/env python3
r"""Nothing outside GameBoard reads a private GameBoard member through the board.

A module reaches another module through GameBoard's public module fields
(`asks`, `look`, `selection`, ...), the board's own public members
(`action_pending`, `translated_text`, ...), the session
(`BoardModule.find_session`) or the board's MultiplayerSync
(`BoardModule.find_multiplayer_sync`), never through a private GameBoard
member (hunterdurbin/godzilla-sim-issue-tracker#280;
scenes/board/modules/README.md § Adding a module). A `_board._x` read
couples the caller to the board's internals and hides the dependency:
renaming `_x` breaks it only at runtime (`_board` is often an untyped Node).

Scope: every .gd under scenes/ and scripts/ but GameBoard itself and its
friends, the scripts that are the board's own private parts
(scenes/board/game_board.gd, game_board_client_port.gd,
game_board_host_port.gd, game_board_local_seats.gd). The receiver is
`_board` or `board`, a whole name (not `local_board._x`, not `x.board._y`).
Counted, as `<file>: <receiver>._<name>` keys (one allowlist line per
occurrence, gd_ratchet.py):
  - `<receiver>._<name>` (a read, a write or a call), comments and strings
    stripped, also through a cast `(<receiver> as T)._x` and with a `\`
    line continuation before the dot;
  - on the text with its strings kept (comments stripped), a member named
    by string: `<receiver>.get / set / call / callv / has_method /
    get_indexed("_x" ...)` (a `get_indexed` path's first name) and
    `<receiver>["_x"]`.
Deliberate gaps: a local alias (`var b := _board` then `b._x`) and a
board reached another way (`get_parent()._x`); those need data flow, and
review catches them.

#280 step 13 cut the last ones, so board_private_reads_allowlist.txt is
empty and stays so: make the member public on the board (or on the module
that owns it) instead.

Built-in pattern self-test.

Usage: python3 scripts/tools/check_board_private_reads.py [--update]
"""
import os
import re
import sys

from gd_ratchet import ROOT, Hits, blank_strings_and_comments, run, strip_comment

SCAN_DIRS = ("scenes", "scripts")
FRIENDS = {
    "scenes/board/game_board.gd",
    "scenes/board/game_board_client_port.gd",
    "scenes/board/game_board_host_port.gd",
    "scenes/board/game_board_local_seats.gd",
}
ALLOWLIST = os.path.join(ROOT, "scripts", "tools", "board_private_reads_allowlist.txt")
RECV = r"(?<![\w.])(?:\(\s*(_?board)\s+as\s+[A-Za-z_]\w*\s*\)|(_?board))"
READ_RE = re.compile(RECV + r"\s*(?:\\\s*\n\s*)?\.\s*(_[A-Za-z]\w*)")
NAMED_RE = re.compile(r"(?<![\w.])(_?board)\s*(?:\.\s*(?:get|set|call|callv|has_method|get_indexed)\s*\(|\[)"
                      r"\s*&?[\"'](_[A-Za-z]\w*)[\"':]")


def gd_files():
    for top in SCAN_DIRS:
        for dirpath, _dirs, files in os.walk(os.path.join(ROOT, top)):
            for f in sorted(files):
                if f.endswith(".gd"):
                    path = os.path.relpath(os.path.join(dirpath, f), ROOT)
                    if path not in FRIENDS:
                        yield path


def reads(text):
    """(line number, receiver, member name) per private read through the
    board in a GDScript source, in source order."""
    out = []
    clean = blank_strings_and_comments(text)
    for m in READ_RE.finditer(clean):
        out.append((clean.count("\n", 0, m.start()) + 1, m.group(1) or m.group(2), m.group(3)))
    for i, line in enumerate(text.split("\n"), 1):
        for m in NAMED_RE.finditer(strip_comment(line)):
            out.append((i, m.group(1), m.group(2)))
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
        "\t_board._sync.flush_broadcast()": ["_board._sync"],
        "\t_board._action_pending = false": ["_board._action_pending"],
        "\tif _board._awaiting_confirmation:": ["_board._awaiting_confirmation"],
        "\t_board._update_tracker_collapse()": ["_board._update_tracker_collapse"],
        "\tvar f := _board._resolve_translated_text": ["_board._resolve_translated_text"],
        "\t_board._sync.send_to_peers(_board._sync._rpc_x)": ["_board._sync", "_board._sync"],
        "\tboard._resolve_translated_text": ["board._resolve_translated_text"],
        # A cast, a line continuation, a member named by string.
        "\t(_board as GameBoard)._sync.flush_broadcast()": ["_board._sync"],
        "\tvar s = (board as GameBoard)._first_player": ["board._first_player"],
        "\tvar x := _board \\\n\t\t\t._sync": ["_board._sync"],
        "\t_board.get(\"_action_pending\")": ["_board._action_pending"],
        "\t_board.set(&\"_action_pending\", false)": ["_board._action_pending"],
        "\t_board.call(\"_flush_broadcast\")": ["_board._flush_broadcast"],
        "\tboard.callv(\"_x\", [])": ["board._x"],
        "\tif _board.has_method(\"_x\"):": ["_board._x"],
        "\t_board.get_indexed(\"_x:y\")": ["_board._x"],
        "\tvar v = _board[\"_x\"]": ["_board._x"],
        # Public members, other receivers, comments and strings.
        "\t_board.action_pending": [],
        "\t_board.get(\"action_pending\")": [],
        "\t_board.selection.update_action_buttons(a)": [],
        "\t_sync._rpc_concede.rpc_id(1)": [],
        "\tlocal_board._sync_monster(s, 0, 0)": [],
        "\tself._board._x()": [],
        "\tx.board._y": [],
        "\tx = 1 # _board._sync.flush_broadcast()": [],
        "\tx = 1 # _board.get(\"_x\")": [],
        "\tprint(\"_board._sync\")": [],
        "## the ui_cancel ladder in game_board._input": [],
        # Deliberate gaps: a local alias, a board reached another way.
        "\tvar b := _board\n\tb._x()": [],
        "\tget_parent()._x()": [],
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
        header="Private GameBoard members read through the board outside GameBoard and its friends (hunterdurbin/godzilla-sim-issue-tracker#280).",
        name="check_board_private_reads.py",
        new_label="NEW board._<private> read",
        hint="Make the member public on GameBoard (or on the module that owns it), or reach the "
             "module / session / MultiplayerSync directly (scenes/board/modules/README.md § Adding a module).")


if __name__ == "__main__":
    sys.exit(main())
