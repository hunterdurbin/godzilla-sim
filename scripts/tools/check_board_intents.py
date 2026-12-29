#!/usr/bin/env python3
"""The board sends game actions and engine-choice answers only through MatchCommands.

ADR 0009 (hunterdurbin/godzilla-sim-issue-tracker#177): every game action
(GLOSSARY) and engine-choice answer the board side sends goes through the
session's MatchCommands port (`session.commands`). LocalMatchCommands calls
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
  _rpc_submit_action, _rpc_<kind>_resolved
                           - the client -> host game-action and answer RPCs,
                             named in any form (`.rpc_id`, `send_to_host`)
  send_to_host(            - any client -> host send, unless its first
                             argument is literally `_sync._rpc_<name>` with
                             `_rpc_<name>` in LIFECYCLE_SENDS (the board
                             modules' concede, resync, name, claim-win and
                             replay-saved sends; hunterdurbin/godzilla-sim-issue-tracker#280
                             step 13); a variable or computed argument is
                             flagged. A LIFECYCLE_SENDS entry no send uses
                             fails the check (stale).
outside the two adapters. MultiplayerSync defines the RPCs and send_to_host,
and its RemotePrompts makes the engine calls for the answers it takes on the
host, so both are exempt. The
bot, the engine and tests (tests/, .claude/) drive the engine or the wire
directly and are not scanned.

On the board (scenes/) the port is reached only from BoardInputRouter's
executor (hunterdurbin/godzilla-sim-issue-tracker#178): input handlers submit
a BoardIntent, so the router's IntentPolicy sees every game action. Flags
`<x>commands.submit_action` / `<x>commands.resolve_*` in scenes/ outside
scenes/board/modules/board_input_router.gd. EffectUIRouter's gallery-overlay
answers go the same way (hunterdurbin/godzilla-sim-issue-tracker#183): in
scripts/session/effect_ui_router.gd the only port call left is
`resolve_cards_revealed`, the auto-dismiss of a reveal nobody dismisses (the
bot's seat, the dedicated server, a board with no reveal overlay).

The controller navigation names the element under its cursor to the router
and fakes no pointer press (hunterdurbin/godzilla-sim-issue-tracker#182).
Flags, in scenes/board/modules/gamepad_board_nav.gd: `pressed.emit(` /
`emit_signal("pressed"` (a synthesized button press), `simulate_click(`
(a synthesized slot click) and `select_card_at(` (a synthesized hand-card
click). BoardInputRouter.press_button is the one place a press is still
synthesized, for chrome buttons that make no intent.

What the board waits for the local player to answer is BoardAsks' one open
ask (hunterdurbin/godzilla-sim-issue-tracker#259, #260): the engine prompts
and the play stages (card pick, slot pick, End Main confirmation). Readers
ask `asks.view` / `asks.is_open(kind)`, never a mode flag. Flags, in .gd
files under scenes/, scripts/ and tests/ (comments stripped) outside the
module (scenes/board/modules/board_asks.gd, scenes/board/modules/asks/):
any `<x>_selecting` / `waiting_for_<x>` identifier — the retired prompt
flags (`waiting_for_card_select`, `_choice_selecting`, ...) — and the
retired `has_staged_step` / `_confirming_pass`. Not prompt flags, and
exempt: CardGridViewer's `rankup_selecting` (an EffectUIRouter overlay,
its own seam) and ReconnectController's `waiting_for_reconnect`.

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
    "scripts/session/remote_prompts.gd",
}
SUBMIT_RE = re.compile(r"(\w+\s*\.\s*\w+|\w*)\s*\.\s*submit_action\b")
# The port is reached as `<x>session.commands` (GameSession.commands).
PORT_RE = re.compile(r"session\s*\.\s*commands$")
RESOLVE_RE = re.compile(r"\bplayer_input\s*\.\s*resolve_\w+")
RPC_RE = re.compile(r"\b(_rpc_submit_action|_rpc_\w+_resolved)\b")
# The client -> host sends that are not game actions or answers, allowed
# through send_to_host outside the adapters (see the docstring).
LIFECYCLE_SENDS = {"_rpc_concede", "_rpc_request_resync", "_rpc_send_player_name", "_rpc_claim_win",
                   "_rpc_replay_saved"}
SEND_HOST_RE = re.compile(r"\bsend_to_host\s*\(\s*([^,)]*)")
LIFECYCLE_ARG_RE = re.compile(r"_sync\s*\.\s*(_rpc_\w+)")
ROUTER = "scenes/board/modules/board_input_router.gd"
PORT_CALL_RE = re.compile(r"\bcommands\s*\.\s*(submit_action|resolve_\w+)\b")
EFFECT_UI_ROUTER = "scripts/session/effect_ui_router.gd"
# Not a player answer: the reveal auto-dismiss (bot seat, dedicated server,
# no reveal overlay registered).
ER_EXEMPT_RE = re.compile(r"\bcommands\s*\.\s*resolve_cards_revealed\b")
NAV = "scenes/board/modules/gamepad_board_nav.gd"
FLAG_SCAN_DIRS = ("scenes", "scripts", "tests")
ASKS_MODULE = ("scenes/board/modules/board_asks.gd", "scenes/board/modules/asks/")
FLAG_RE = re.compile(r"\b(\w*_selecting|waiting_for_\w+|has_staged_step|_confirming_pass)\b")
# Named like a prompt flag, but not one (see the docstring).
FLAG_EXEMPT = {"rankup_selecting", "waiting_for_reconnect"}
FAKE_PRESS_RE = re.compile(
    r"\bpressed\s*\.\s*emit\s*\(|\bemit_signal\s*\(\s*[&]?[\"']pressed[\"']"
    r"|\bsimulate_click\s*\(|\bselect_card_at\s*\(")


def gd_files(dirs=SCAN_DIRS):
    for d in dirs:
        for dirpath, _dirs, files in os.walk(os.path.join(ROOT, d)):
            for f in sorted(files):
                if f.endswith(".gd"):
                    yield os.path.relpath(os.path.join(dirpath, f), ROOT)


def lifecycle_send(arg):
    """The LIFECYCLE_SENDS RPC a send_to_host's first argument names
    literally (`_sync._rpc_<name>`), else None."""
    m = LIFECYCLE_ARG_RE.fullmatch(arg.strip())
    return m.group(1) if m and m.group(1) in LIFECYCLE_SENDS else None


def lifecycle_sends_used(lines):
    """The LIFECYCLE_SENDS RPCs these lines send through send_to_host."""
    return {name for line in lines for m in SEND_HOST_RE.finditer(line)
            for name in [lifecycle_send(m.group(1))] if name}


def violations(path, lines):
    if path in ALLOWED:
        return
    for i, line in enumerate(lines, 1):
        hit = any(not PORT_RE.search(m.group(1)) for m in SUBMIT_RE.finditer(line))
        hit = hit or RESOLVE_RE.search(line) or RPC_RE.search(line)
        hit = hit or any(lifecycle_send(m.group(1)) is None for m in SEND_HOST_RE.finditer(line))
        if hit:
            yield "%s:%d  %s" % (path, i, line.strip())


def router_bypasses(path, lines):
    """Board sends that skip BoardInputRouter (scenes/ and EffectUIRouter)."""
    is_er = path == EFFECT_UI_ROUTER
    if not (path.startswith("scenes/") or is_er) or path == ROUTER:
        return
    for i, line in enumerate(lines, 1):
        if PORT_CALL_RE.search(line) and not (is_er and ER_EXEMPT_RE.search(line)):
            yield "%s:%d  %s" % (path, i, line.strip())


def faked_presses(path, lines):
    """Pointer presses GamepadBoardNav synthesizes instead of naming its element."""
    if path != NAV:
        return
    for i, line in enumerate(lines, 1):
        if FAKE_PRESS_RE.search(line):
            yield "%s:%d  %s" % (path, i, line.strip())


def flag_reads(path, lines):
    """Board-prompt mode flags read outside BoardAsks (read its view instead)."""
    if path.startswith(ASKS_MODULE):
        return
    for i, line in enumerate(lines, 1):
        if any(m.group(1) not in FLAG_EXEMPT for m in FLAG_RE.finditer(line)):
            yield "%s:%d  %s" % (path, i, line.strip())


def self_test():
    board = "scenes/board/game_board.gd"
    cases = {
        (board, "\tturn_manager.submit_action(action, params)"): True,
        (board, "\t_session.turn_manager.submit_action(action)"): True,
        (board, "\t_session.player_input.resolve_confirmation()"): True,
        ("scripts/session/effect_ui_router.gd", "\tsession.player_input.resolve_cards_revealed.call_deferred()"): True,
        (board, "\t_sync._rpc_submit_action.rpc_id(NetworkManager.host_peer_id, int(action), j)"): True,
        ("scenes/board/modules/action_offers.gd", "\t_sync._rpc_choice_resolved.rpc_id(1, index)"): True,
        ("scenes/board/modules/first_player_ui.gd", "\t_board._sync._rpc_first_player_choice_resolved.rpc_id(1, c)"): True,
        (board, "\t_sync.send_to_host(_sync._rpc_confirmation_resolved)"): True,
        ("scenes/board/modules/end_game_controller.gd", "\t_sync.send_to_host(_sync._rpc_concede)"): False,
        ("scenes/board/modules/reconnect_controller.gd", "\t_sync.send_to_host(_sync._rpc_request_resync)"): False,
        ("scenes/board/modules/reconnect_controller.gd", "\t_sync.send_to_host(_sync._rpc_send_player_name, [n])"): False,
        ("scenes/board/modules/reconnect_controller.gd", "\t_sync.send_to_host(_sync._rpc_foo)"): True,
        ("scenes/board/modules/reconnect_controller.gd", "\t_sync.send_to_host(method, [n])"): True,
        ("scenes/board/modules/reconnect_controller.gd", "\t_sync.send_to_host(_pick_rpc())"): True,
        ("scenes/board/modules/reconnect_controller.gd", "\t_sync.send_to_host(other._rpc_concede)"): True,
        (board, "\t_session.commands.submit_action(action, params)"): False,
        (board, "\t_session.commands.resolve_confirmation()"): False,
        ("scenes/board/modules/first_player_ui.gd", "\t_board.session.commands.submit_action(a)"): False,
        (board, "\tother.commands.submit_action(a)"): True,
        ("scenes/board/modules/action_offers.gd", "\t_board._submit_action(action, params)"): False,
        ("scenes/board/modules/action_offers.gd", "\t_sync._rpc_choice_requested.rpc_id(peer, o, p, c, s)"): False,
        ("scripts/session/effect_ui_router.gd", "func resolve_choice(index: int) -> void:"): False,
        ("scripts/session/local_match_commands.gd", "\t_session.player_input.resolve_choice(index)"): False,
        ("scripts/session/remote_match_commands.gd", "\t_sync.send_to_host(_sync._rpc_choice_resolved, [index])"): False,
        ("scripts/session/remote_prompts.gd", "\t_sync._session.turn_manager.submit_action(judged[0], judged[1])"): False,
        (board, strip_comment("x()  # turn_manager.submit_action(a)")): False,
    }
    bad = [src for (path, src), expect in cases.items()
           if bool(list(violations(path, [src]))) != expect]
    offers = "scenes/board/modules/action_offers.gd"
    bypass_cases = {
        (board, "\t_session.commands.submit_action(action, params)"): True,
        (offers, "\t_session.commands.resolve_choice(index)"): True,
        ("scenes/board/modules/first_player_ui.gd", "\t_board.session.commands.resolve_first_player(c)"): True,
        (offers, "\t_board.input_router.submit(intent)"): False,
        (ROUTER, "\t\t\tcommands.resolve_choice(int(intent.value))"): False,
        (ROUTER, "\t\t\t_board.session.commands.submit_action(intent.action, params)"): False,
        ("scripts/session/effect_ui_router.gd", "\tsession.commands.resolve_deck_search(selected)"): True,
        ("scripts/session/effect_ui_router.gd", "\tsession.commands.resolve_cards_revealed.call_deferred()"): False,
        ("scripts/session/effect_ui_router.gd", "\t\tanswer_sink.call(intent)"): False,
        ("scripts/session/game_session.gd", "\tcommands.resolve_choice(index)"): False,
    }
    bad += [src for (path, src), expect in bypass_cases.items()
            if bool(list(router_bypasses(path, [src]))) != expect]
    fake_cases = {
        (NAV, "\t\tbtn.pressed.emit()"): True,
        (NAV, "\t\tbtn.emit_signal(\"pressed\")"): True,
        (NAV, "\t\tbtn.emit_signal(&\"pressed\")"): True,
        (NAV, "\t\t(entry[\"control\"] as Slot).simulate_click()"): True,
        (NAV, "\t\t\thand.select_card_at(_hand_index())"): True,
        (NAV, "\t\t_router().press_button(btn)"): False,
        (NAV, "\t\t_hovered_choice.mouse_exited.emit()"): False,
        (NAV, "\t\t_router().zone_slot_clicked(pid, idx)"): False,
        (ROUTER, "\t\tbtn.pressed.emit()"): False,
        ("scripts/session/game_session.gd", "\tbtn.pressed.emit()"): False,
    }
    bad += [src for (path, src), expect in fake_cases.items()
            if bool(list(faked_presses(path, [src]))) != expect]
    flag_cases = {
        (board, "\tif waiting_for_card_select or asks.view.takes_zone_slots:"): True,
        ("tests/harness/online_pilot.gd", "\tif offers.waiting_for_zone_select:"): True,
        ("scenes/board/overlays/board_editor_overlay.gd", "\treturn _board.waiting_for_zone_select"): True,
        (ROUTER, "\tif _offers.has_staged_step():"): True,
        ("tests/ui/board_intent_trace_test.gd", "\tif not _offers._confirming_pass:"): True,
        ("scenes/board/modules/action_offers.gd", "\tif _choice_selecting:"): True,
        ("scenes/board/modules/action_offers.gd", "var _zone_target_selecting: bool = false"): True,
        (board, "\tif asks.is_open(ZoneSlotStage.KIND):"): False,
        (board, "\tif monster_deck_view_overlay.rankup_selecting:"): False,
        ("scenes/board/modules/end_game_controller.gd", "\tif _board.reconnect.waiting_for_reconnect:"): False,
        ("scenes/board/modules/reconnect_controller.gd", "\twhile waiting_for_reconnect and is_inside_tree():"): False,
        ("scenes/board/modules/asks/play_stage.gd", "\tvar waiting_for_card_select := false"): False,
        ("scenes/board/modules/board_asks.gd", "\tvar has_staged_step := false"): False,
        (board, strip_comment("\tx()  # waiting_for_card_select is gone")): False,
    }
    bad += [src for (path, src), expect in flag_cases.items()
            if bool(list(flag_reads(path, [src]))) != expect]
    for b in bad:
        print("SELF-TEST mismatch: " + b)
    return not bad


def main():
    if not self_test():
        return 1
    found = []
    lifecycle_used = set()
    bypass = []
    fakes = []
    for path in gd_files():
        with open(os.path.join(ROOT, path), encoding="utf-8") as fh:
            lines = [strip_comment(l.rstrip("\n")) for l in fh]
        found.extend(violations(path, lines))
        if path not in ALLOWED:
            lifecycle_used |= lifecycle_sends_used(lines)
        bypass.extend(router_bypasses(path, lines))
        fakes.extend(faked_presses(path, lines))
    flags = []
    for path in gd_files(FLAG_SCAN_DIRS):
        with open(os.path.join(ROOT, path), encoding="utf-8") as fh:
            lines = [strip_comment(l.rstrip("\n")) for l in fh]
        flags.extend(flag_reads(path, lines))
    stale = [p for p in sorted(ALLOWED) if not os.path.exists(os.path.join(ROOT, p))]
    for v in found:
        print("BOARD SEND outside MatchCommands  " + v)
    for v in bypass:
        print("BOARD SEND outside BoardInputRouter  " + v)
    for v in fakes:
        print("FAKED PRESS in the controller navigation  " + v)
    for v in flags:
        print("PROMPT FLAG read outside BoardAsks  " + v)
    for p in stale:
        print("ALLOWED entry no longer exists: " + p)
    stale_sends = sorted(LIFECYCLE_SENDS - lifecycle_used)
    for name in stale_sends:
        print("LIFECYCLE_SENDS entry no send_to_host uses (remove it): " + name)
    if found:
        print("\nSend game actions and engine-choice answers through the session's"
              " MatchCommands port (`_session.commands.submit_action(...)`,"
              " `.resolve_<kind>(...)`; ADR 0009, scripts/session/README.md).")
    if bypass:
        print("\nOn the board, submit a BoardIntent instead"
              " (`_board.input_router.submit(BoardIntent.play(...))`; ADR 0009,"
              " scenes/board/modules/board_input_router.gd).")
    if fakes:
        print("\nName the element to the router instead (`_router().press_button(btn)`,"
              " `.pick_hand_card(...)`, `.zone_slot_clicked(...)`; ADR 0009,"
              " scenes/board/modules/board_input_router.gd § Controller entry points).")
    if flags:
        print("\nAsk the board's open ask instead (`_board.asks.is_open(ZoneSlotStage.KIND)`,"
              " `_board.asks.view`; scenes/board/modules/README.md § board_asks.gd).")
    if found or stale or stale_sends or bypass or fakes or flags:
        return 1
    print("board intents: OK (sends only in MatchCommands adapters, board sends via BoardInputRouter,"
          " no faked presses in the controller navigation, no prompt flags outside BoardAsks)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
