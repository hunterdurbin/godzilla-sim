#!/usr/bin/env python3
r"""SelectionController and the board modules split out of it or of MobileLayout
touch few GameBoard members.

Moving code out of a module without cutting its dependence on the board only
adds shallow modules, so each of them has a cap on the distinct GameBoard
members it touches (hunterdurbin/godzilla-sim-issue-tracker#360 row 28,
hunterdurbin/godzilla-sim-issue-tracker#310;
docs/architecture/maintainability-patterns.md § SelectionController limits).
CAPS is the list: a new split module is one line there. Lower a cap when a
module needs less; raising one needs the maintainer.

Counted, once each, comments and strings stripped:
  - `_board.<name>`, also across a `\` line continuation or through a cast
    `(_board as T).<name>` (a member read, written or called, a Node method
    such as `get_viewport_rect` included);
  - a member or child named by string: `_board.get / set / call / callv /
    has_method / get_indexed("<name>" ...)`, `_board["<name>"]` and
    `_board.get_node / get_node_or_null / has_node("<name>/...")` (its first
    path segment, or a unique `%<name>`).
Refused, since each would reach board members the count cannot see:
  - the board handed on or kept under another name: `_board` in any other
    place (an argument, `var b := _board`, a named accessor with a computed
    name) but its declaration, `_board = get_parent()` (a MobileLayout part:
    `get_parent().get_parent()`) and a null or `is_instance_valid` test;
  - the board reached another way: the module's own `get_parent()` in any other
    statement (but a MobileLayout part's `_layout = get_parent() as
    MobileLayout`) or `find_parent(`, `_layout.get_parent()`, or another
    object's `_board` (`x._board`).
Deliberate gap: a board widget got through another module's public member
(`_board.selection.btn_confirm`) counts only that module; review catches it.

Built-in pattern self-test.

Usage: python3 scripts/tools/check_board_member_caps.py
"""
import os
import re
import sys

from gd_ratchet import ROOT, blank_strings_and_comments, indexed_statements

# Module -> the most distinct GameBoard members it may touch.
CAPS = {
    "scenes/board/modules/play_drag.gd": 5,
    "scenes/board/modules/card_previews.gd": 5,
    "scenes/board/modules/selection_controller.gd": 25,
    "scenes/board/modules/mobile_chat_bar.gd": 2,
    "scenes/board/modules/mobile_fab.gd": 9,
    "scenes/board/modules/mobile_safe_area.gd": 1,
    "scenes/board/modules/mobile_trays.gd": 3,
}

RECV = r"(?<![\w.])(?:\(\s*_board\s+as\s+\w+\s*\)|_board\b)"
NAMED_CALLS = "get|set|call|callv|has_method|get_indexed|get_node|get_node_or_null|has_node"
MEMBER_RE = re.compile(RECV + r"\s*(?:\\\s*)?\.\s*([A-Za-z_]\w*)")
NAMED_RE = re.compile(RECV + r"\s*(?:\\\s*)?(?:\.\s*(?:%s)\s*\(|\[)\s*[&^]?[\"']%%?(\w+)" % NAMED_CALLS)
# The uses of a bare `_board` that reach no member.
HARMLESS_RE = re.compile(
    r"^\s*(?:@onready\s+)?var _board\b(?:\s*:\s*\w+)?(?:\s*:?=\s*(?:null|get_parent\(\)))?\s*$"
    r"|^\s*_board\s*=\s*get_parent\(\)(?:\.get_parent\(\))?\s*$"
    r"|^\s*_layout\s*=\s*get_parent\(\) as MobileLayout\s*$"
    r"|is_instance_valid\(\s*_board\s*\)"
    r"|(?<![\w.])_board\s*(?:==|!=)\s*null\b")
OTHER_WAY_RE = re.compile(r"\b_layout\s*\.\s*get_parent\(\)|(?:(?<![\w.])|\bself\.)get_parent\(\)|(?:(?<![\w.])|\bself\.)find_parent\(|\.\s*_board\b")
BARE_RE = re.compile(r"\b_board\b")


def scan(text):
    """({member names}, [(line number, statement)] refused) of a module."""
    members, refused = set(), []
    clean = [s for _i, s in indexed_statements(blank_strings_and_comments(text).split("\n"))]
    for (line, raw), blanked in zip(indexed_statements(text.split("\n")), clean):
        named = NAMED_RE.findall(raw) if MEMBER_RE.search(blanked) or "_board" in blanked else []
        members.update(named)
        dotted = MEMBER_RE.findall(blanked)
        accessors = [m for m in dotted if re.fullmatch(NAMED_CALLS, m)]
        members.update(m for m in dotted if m not in accessors)
        indexed = len(re.findall(RECV + r"\s*\[", blanked))
        rest = MEMBER_RE.sub("", HARMLESS_RE.sub("", blanked))
        rest = re.sub(RECV + r"\s*\[", "", rest)
        if len(named) < len(accessors) + indexed or BARE_RE.search(rest) or OTHER_WAY_RE.search(rest):
            refused.append((line + 1, raw))
    return members, refused


def self_test():
    # source -> (members, refused statements)
    cases = {
        "\tif _board.action_pending or _board.asks.is_open():": ({"action_pending", "asks"}, 0),
        "\t_board.asks.a()\n\t_board.asks.b()": ({"asks"}, 0),
        "\t_board.board_for(seat)": ({"board_for"}, 0),
        "\t(_board as GameBoard).look.x()": ({"look"}, 0),
        "\tvar x := _board \\\n\t\t\t.look": ({"look"}, 0),
        "\t_board.get(\"look\")": ({"look"}, 0),
        "\t_board.set(&\"action_pending\", true)": ({"action_pending"}, 0),
        "\t_board[\"look\"].x()": ({"look"}, 0),
        "\t_board.get_node_or_null(\"GamepadBoardNav\")": ({"GamepadBoardNav"}, 0),
        "\t_board.get_node(\"GameSession/MultiplayerSync\")": ({"GameSession"}, 0),
        "\t_board.get_node(\"%Rage\")": ({"Rage"}, 0),
        "var _board: Node": (set(), 0),
        "@onready var _board: Node = get_parent()": (set(), 0),
        "\t_board = get_parent()": (set(), 0),
        "\t_board = get_parent().get_parent()": (set(), 0),
        "\t_layout = get_parent() as MobileLayout": (set(), 0),
        "\t_layout.safe_area.left": (set(), 0),
        "\tif not is_instance_valid(_board):": (set(), 0),
        "\tif _board != null and _board.look:": ({"look"}, 0),
        "\t_session.match # _board.look": (set(), 0),
        "\tprint(\"_board.look\")": (set(), 0),
        "\tlocal_board.x()": (set(), 0),
        "\tpboard.zone_slots[0]": (set(), 0),
        "\tif card.get_parent() == _row:": (set(), 0),
        # Ways round the count.
        "\tvar b := _board": (set(), 1),
        "\tHelper.new(_board)": (set(), 1),
        "\tHelper.new(\n\t\t_board,\n\t\t1)": (set(), 1),
        "\t_board.get(field)": (set(), 1),
        "\t_board[field]": (set(), 1),
        "\tget_parent().look.x()": (set(), 1),
        "\tself.get_parent().look.x()": (set(), 1),
        "\t_layout = get_parent()": (set(), 1),
        "\t_layout.get_parent().look.x()": (set(), 1),
        "\t_layout._board.look.x()": (set(), 1),
        "\tfind_parent(\"GameBoard\").look": (set(), 1),
        "\t_board.asks.ctx._board.look.x()": ({"asks"}, 1),
        "\tif _board == null or use(_board):": (set(), 1),
    }
    ok = True
    for src, (want, bad) in cases.items():
        got, refused = scan(src)
        if got != want or len(refused) != bad:
            print("SELF-TEST mismatch (want %s, %d refused; got %s, %s): %r"
                  % (sorted(want), bad, sorted(got), refused, src))
            ok = False
    return ok


def main():
    if not self_test():
        return 1
    failed = False
    counts = []
    for path, cap in CAPS.items():
        full = os.path.join(ROOT, path)
        if not os.path.exists(full):
            print("MISSING  %s: a capped module moved; update CAPS" % path)
            failed = True
            continue
        with open(full, encoding="utf-8") as fh:
            members, refused = scan(fh.read())
        counts.append("%s %d/%d" % (os.path.basename(path), len(members), cap))
        if len(members) > cap:
            print("OVER THE CAP  %s touches %d GameBoard members (cap %d): %s"
                  % (path, len(members), cap, ", ".join(sorted(members))))
            failed = True
        for line, stmt in refused:
            print("UNCOUNTED BOARD ACCESS  %s:%d: %s" % (path, line, stmt))
            failed = True
    if failed:
        print("\nAsk the session, the TableView or a value for it, or move the code to the module "
              "that owns the member (scenes/board/modules/README.md § Adding a module).")
        return 1
    print("check_board_member_caps.py: OK (%s)" % ", ".join(counts))
    return 0


if __name__ == "__main__":
    sys.exit(main())
