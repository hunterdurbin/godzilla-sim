#!/usr/bin/env python3
"""The board sends game actions and engine-choice answers only through MatchCommands.

ADR 0009 (hunterdurbin/godzilla-sim-issue-tracker#177): every game action
(GLOSSARY) and engine-choice answer the board side sends goes through the
session's MatchCommands port (`_session.commands`). LocalMatchCommands calls
the engine (TurnManager.submit_action, PlayerInput.resolve_*);
RemoteMatchCommands sends the RPC (`_rpc_submit_action`, `_rpc_*_resolved`)
through MultiplayerSync.send_to_host. A send made anywhere else bypasses the
port, so whatever filters or records it (the tutorial's lesson policy) never
sees it.

Flags, in .gd files under scenes/, scripts/session/ and scripts/server/
(comments stripped):
  <x>.submit_action        - an engine action, unless <x> is the port
                             (`<...>session.commands`)
  player_input.resolve_*   - an engine-choice answer, call or Callable
  _rpc_submit_action, _rpc_<kind>_resolved, send_to_host
                           - the client -> host send RPCs
outside the two adapters. MultiplayerSync defines the RPCs and send_to_host
and, on the host, decodes them into the engine calls, so it is exempt. The
bot, the engine and tests (tests/, .claude/) drive the engine or the wire
directly and are not scanned.

Usage: python3 scripts/tools/check_board_intents.py
"""
import os
import re
import sys

from gd_ratchet import ROOT, strip_comment

SCAN_DIRS = ("scenes", "scripts/session", "scripts/server")
ALLOWED = {
    "scripts/session/local_match_commands.gd",
    "scripts/session/remote_match_commands.gd",
    "scripts/session/multiplayer_sync.gd",
}
SUBMIT_RE = re.compile(r"(\w+\s*\.\s*\w+|\w*)\s*\.\s*submit_action\b")
# The port is reached as `<x>session.commands` (GameSession.commands).
PORT_RE = re.compile(r"session\s*\.\s*commands$")
RESOLVE_RE = re.compile(r"\bplayer_input\s*\.\s*resolve_\w+")
RPC_RE = re.compile(r"\b(_rpc_submit_action|_rpc_\w+_resolved|send_to_host)\b")


def gd_files():
    for d in SCAN_DIRS:
        for dirpath, _dirs, files in os.walk(os.path.join(ROOT, d)):
            for f in sorted(files):
                if f.endswith(".gd"):
                    yield os.path.relpath(os.path.join(dirpath, f), ROOT)


def violations(path, lines):
    if path in ALLOWED:
        return
    for i, line in enumerate(lines, 1):
        hit = any(not PORT_RE.search(m.group(1)) for m in SUBMIT_RE.finditer(line))
        hit = hit or RESOLVE_RE.search(line) or RPC_RE.search(line)
        if hit:
            yield "%s:%d  %s" % (path, i, line.strip())


def self_test():
    board = "scenes/board/game_board.gd"
    cases = {
        (board, "\tturn_manager.submit_action(action, params)"): True,
        (board, "\t_session.turn_manager.submit_action(action)"): True,
        (board, "\t_session.player_input.resolve_confirmation()"): True,
        ("scripts/session/effect_ui_router.gd", "\tsession.player_input.resolve_cards_revealed.call_deferred()"): True,
        (board, "\t_sync._rpc_submit_action.rpc_id(NetworkManager.host_peer_id, int(action), j)"): True,
        ("scenes/board/modules/selection_controller.gd", "\t_sync._rpc_choice_resolved.rpc_id(1, index)"): True,
        ("scenes/board/modules/first_player_ui.gd", "\t_board._sync._rpc_first_player_choice_resolved.rpc_id(1, c)"): True,
        (board, "\t_sync.send_to_host(_sync._rpc_confirmation_resolved)"): True,
        (board, "\t_session.commands.submit_action(action, params)"): False,
        (board, "\t_session.commands.resolve_confirmation()"): False,
        ("scenes/board/modules/first_player_ui.gd", "\t_board._session.commands.submit_action(a)"): False,
        (board, "\tother.commands.submit_action(a)"): True,
        ("scenes/board/modules/selection_controller.gd", "\t_board._submit_action(action, params)"): False,
        ("scenes/board/modules/selection_controller.gd", "\t_sync._rpc_choice_requested.rpc_id(peer, o, p, c, s)"): False,
        ("scripts/session/effect_ui_router.gd", "func resolve_choice(index: int) -> void:"): False,
        ("scripts/session/local_match_commands.gd", "\t_session.player_input.resolve_choice(index)"): False,
        ("scripts/session/remote_match_commands.gd", "\t_sync.send_to_host(_sync._rpc_choice_resolved, [index])"): False,
        ("scripts/session/multiplayer_sync.gd", "\t_session.turn_manager.submit_action(action, params)"): False,
        (board, strip_comment("x()  # turn_manager.submit_action(a)")): False,
    }
    bad = [src for (path, src), expect in cases.items()
           if bool(list(violations(path, [src]))) != expect]
    for b in bad:
        print("SELF-TEST mismatch: " + b)
    return not bad


def main():
    if not self_test():
        return 1
    found = []
    for path in gd_files():
        with open(os.path.join(ROOT, path), encoding="utf-8") as fh:
            lines = [strip_comment(l.rstrip("\n")) for l in fh]
        found.extend(violations(path, lines))
    stale = [p for p in sorted(ALLOWED) if not os.path.exists(os.path.join(ROOT, p))]
    for v in found:
        print("BOARD SEND outside MatchCommands  " + v)
    for p in stale:
        print("ALLOWED entry no longer exists: " + p)
    if found:
        print("\nSend game actions and engine-choice answers through the session's"
              " MatchCommands port (`_session.commands.submit_action(...)`,"
              " `.resolve_<kind>(...)`; ADR 0009, scripts/session/README.md).")
    if found or stale:
        return 1
    print("board intents: OK (sends only in MatchCommands adapters)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
