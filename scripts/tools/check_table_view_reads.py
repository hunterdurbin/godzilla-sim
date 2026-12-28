#!/usr/bin/env python3
"""The board asks GameSession.table (TableView) seat questions, not seat flags.

Which Table this is, how each seat is filled and whose side the screen shows
were boolean flags on GameBoard read through `_board` across the board's
modules (maintainability T3a, hunterdurbin/godzilla-sim-issue-tracker#263;
docs/architecture/maintainability-patterns.md § T3). Their readers moved to
the view one flag at a time (`_is_lobby_bot` → `is_hotseat_game` →
`is_lesson_game` → `is_bot_game` → `is_multiplayer_game`) and the flags are
gone; so are the `1 - x` idioms (T3a is complete). GameBoard's
`local_player_id`, a copy of the view's `viewer()`, went the same way: its
readers moved to `viewer()` behind a ratchet, then the field was deleted
(T3b, hunterdurbin/godzilla-sim-issue-tracker#264; complete). The view's
`viewer()` is the only answer to "whose side does this screen show".

Ratchet (seat_fill_reads_allowlist.txt; it only shrinks), in the match
screen's scenes (scenes/board/**, scenes/cards/**; comments stripped): a
seat-fill read of the singletons SeatFillPolicy owns, i.e.
`NetworkManager.is_multiplayer()`, a read of `NetworkManager.mode` (not an
assignment to it) and a SessionConfig fill field (`.is_lesson`,
`.scripted_seats`). Kept out, as network topology rather than a seat question
(T3 "Kept out", like `NetContext.is_host()`): a `NetworkManager.mode` test
naming only `Mode.ONLINE` (the dedicated-server relay). Menus, lobbies,
the tutorial scene and the replay viewer set the mode before a Table exists
and have no view to ask, so they are not scanned.

Strict (comments stripped):
- in scripts/, scenes/ and tests/, `local_player_id` is NetworkManager's (the
  seat the network assigned, read by SeatFillPolicy, menus and lobbies before
  a Table exists): named bare only in scripts/net/network_manager.gd and
  the suite of a subclass of it (VIEWER_OWNERS),
  elsewhere only as `NetworkManager.local_player_id`. Any other mention (a
  read through `_board` / `board`, a bare read, a module's forwarding getter,
  a field on a test fake or stub standing in for the board) is a reader of
  the deleted board field: ask `table.viewer()`;
- in scripts/ and scenes/, a flag whose readers have moved (MOVED_FLAGS)
  is gone: its forwarder was deleted, so any mention of its name is a new
  reader;
- in scenes/**/*.gd, `1 - <player id>` seat arithmetic (a player id as
  check_effects_seat_arithmetic.py reads it: `id`, `*_id`, `lid` / `oid` /
  `pid`-style names, `*pid`, `*player`): the other player only at
  Head-to-head. Ask the view: `opponents_of(seat)`, or
  `head_to_head_opponent_seat(seat)` for what only Head-to-head has;
- in scripts/ and scenes/, `NetworkManager.is_lobby_bot_game()` is read only
  by SeatFillPolicy (the one reader of NetworkManager / SessionConfig for
  seat fills) and defined by NetworkManager.

Built-in pattern self-test.

Usage: python3 scripts/tools/check_table_view_reads.py [--update]
(--update rewrites seat_fill_reads_allowlist.txt)
"""
import os
import re
import sys

from check_effects_seat_arithmetic import is_seat_arithmetic
from gd_ratchet import ROOT, Hits, read_lines, run

FILL_ALLOWLIST = os.path.join(ROOT, "scripts", "tools", "seat_fill_reads_allowlist.txt")
# A `local_player_id` that is not NetworkManager's (NetworkManager.get_local_player_id()
# is a different name).
VIEWER_RE = re.compile(r"(?<!NetworkManager\.)\blocal_player_id\b")
VIEWER_SCOPE = ("scripts/", "scenes/", "tests/")
NETWORK_MANAGER = "scripts/net/network_manager.gd"
# The files where a bare `local_player_id` is NetworkManager's: its own, and
# the suite that drives a NetworkManager subclass instead of the autoload.
VIEWER_OWNERS = (NETWORK_MANAGER, "tests/unit/net/test_client_board_ready.gd")
# Flags whose readers have moved to the view (in migration order): all five,
# their forwarders deleted.
MOVED_FLAGS = ("_is_lobby_bot", "is_hotseat_game", "is_lesson_game",
               "is_bot_game", "is_multiplayer_game")
MOVED_RE = re.compile(r"\b(%s)\b" % "|".join(MOVED_FLAGS))
LOBBY_FILL_RE = re.compile(r"\bis_lobby_bot_game\s*\(")
POLICY = "scripts/session/seat_fill_policy.gd"
FILL_SCOPE = ("scenes/board/", "scenes/cards/")
IS_MULTIPLAYER_RE = re.compile(r"\bNetworkManager\.is_multiplayer\s*\(")
MODE_RE = re.compile(r"\bNetworkManager\.mode\b(?!\s*=[^=])")
MODE_NAME_RE = re.compile(r"\bMode\.(\w+)")
CONFIG_FILL_RE = re.compile(r"\.(is_lesson|scripted_seats)\b(?!\s*\()")
LOBBY_OWNERS = (POLICY, "scripts/net/network_manager.gd")


def gd_files(top):
    for dirpath, _dirs, files in os.walk(os.path.join(ROOT, top)):
        for f in sorted(files):
            if f.endswith(".gd"):
                yield os.path.relpath(os.path.join(dirpath, f), ROOT)


def fill_read_sites(path, lines):
    """(key, line number) per seat-fill read of NetworkManager / SessionConfig
    in the match screen's scenes, outside SeatFillPolicy."""
    if not path.startswith(FILL_SCOPE):
        return
    for i, line in enumerate(lines, 1):
        n = len(IS_MULTIPLAYER_RE.findall(line)) + len(CONFIG_FILL_RE.findall(line))
        if MODE_RE.search(line) and set(MODE_NAME_RE.findall(line)) != {"ONLINE"}:
            n += len(MODE_RE.findall(line))
        for _ in range(n):
            yield "%s: %s" % (path, line.strip()), i


def strict_violations(path, lines):
    """'<path>:<line>  <why>' per `local_player_id` that is not
    NetworkManager's, moved-flag mention, `1 - <player id>` in a scenes/ file,
    or lobby-bot fill read outside its owners."""
    for i, line in enumerate(lines, 1):
        if path.startswith(VIEWER_SCOPE) and path not in VIEWER_OWNERS and VIEWER_RE.search(line):
            yield "%s:%d  `local_player_id` is NetworkManager's only; ask table.viewer(): %s" % (path, i, line.strip())
        if path.startswith("tests/"):
            continue
        m = MOVED_RE.search(line)
        if m:
            yield "%s:%d  `%s` was moved to GameSession.table: %s" % (path, i, m.group(1), line.strip())
        if path.startswith("scenes/") and is_seat_arithmetic(line):
            yield "%s:%d  `1 - <player id>` is the other player only at Head-to-head: %s" % (path, i, line.strip())
        if LOBBY_FILL_RE.search(line) and path not in LOBBY_OWNERS:
            yield "%s:%d  is_lobby_bot_game() outside SeatFillPolicy: %s" % (path, i, line.strip())


def self_test():
    ok = True
    fill = {
        ("scenes/board/player_board.gd", "\tvar local_id := NetworkManager.get_local_player_id() if NetworkManager.is_multiplayer() else 0"): 1,
        ("scenes/cards/card.gd", "\tif NetworkManager.is_multiplayer():"): 1,
        ("scenes/board/game_board.gd", "\t\tif NetworkManager.mode == NetworkManager.Mode.SOLO_BOT:"): 1,
        ("scenes/board/x.gd", "\tif NetworkManager.mode != NetworkManager.Mode.ONLINE_HOST and NetworkManager.mode != NetworkManager.Mode.ONLINE_CLIENT:"): 2,
        ("scenes/board/x.gd", "\tvar is_online: bool = NetworkManager.mode in [NetworkManager.Mode.ONLINE_HOST, NetworkManager.Mode.ONLINE_CLIENT]"): 1,
        ("scenes/board/x.gd", "\tmatch NetworkManager.mode:"): 1,
        ("scenes/board/x.gd", "\tif cfg.is_lesson:"): 1,
        ("scenes/board/x.gd", "\tvar s := config.scripted_seats"): 1,
        # Kept out: the dedicated-server relay (topology), assignments, host checks.
        ("scenes/board/x.gd", "\tif NetworkManager.mode == NetworkManager.Mode.ONLINE:"): 0,
        ("scenes/board/x.gd", "\tNetworkManager.mode = NetworkManager.Mode.SOLO"): 0,
        ("scenes/board/x.gd", "\tif NetContext.is_host():"): 0,
        ("scenes/board/x.gd", "\tif _table.is_lesson():"): 0,
        ("scenes/board/x.gd", "\tif table.has_remote_seats():"): 0,
        # Outside the match screen, and SeatFillPolicy itself.
        ("scenes/lobby/x.gd", "\telif NetworkManager.is_multiplayer():"): 0,
        ("scenes/menus/x.gd", "\tif NetworkManager.mode == NetworkManager.Mode.SOLO_BOT:"): 0,
        (POLICY, "\tif NetworkManager.is_multiplayer():"): 0,
    }
    for (path, src), want in fill.items():
        got = len(list(fill_read_sites(path, [src])))
        if got != want:
            print("SELF-TEST mismatch (seat-fill read, want %d got %d): %s: %s" % (want, got, path, src))
            ok = False
    strict = {
        ("scenes/board/modules/x.gd", "\tif _board._is_lobby_bot:"): True,
        ("scenes/board/modules/x.gd", "\tif _board.is_multiplayer_game and pid != me:"): True,
        ("scenes/board/modules/x.gd", "\treturn _board.is_hotseat_game"): True,
        ("scripts/session/x.gd", "\tif _board.is_bot_game:"): True,
        ("scenes/board/modules/x.gd", "\tvar opp := 1 - _board.local_player_id"): True,
        ("scenes/board/modules/x.gd", "\tvar opp: int = 1 - player_id"): True,
        ("scenes/board/modules/x.gd", "\tvar chosen_id: int = chooser_id if go_first else (1 - chooser_id)"): True,
        ("scenes/board/modules/x.gd", "\tvar opp: int = 1 - pid"): True,
        ("scenes/board/modules/x.gd", "\tvar oid: int = 1 - lid"): True,
        ("scenes/board/modules/x.gd", "\tvar last := size - 1 - i"): False,
        ("scenes/board/modules/x.gd", "\tvar gap := 1 - width"): False,
        ("scenes/board/modules/x.gd", "\tif _board.is_multiplayer_game_x:"): False,
        ("scenes/board/modules/x.gd", "\tif table.has_remote_seats():"): False,
        ("scenes/board/modules/x.gd", "\tvar opp := _table.head_to_head_opponent_seat(chooser_id)"): False,
        # scripts/effects/ has its own check (check_effects_seat_arithmetic.py).
        ("scripts/effects/x.gd", "\tvar opp: int = 1 - pid"): False,
        ("scenes/board/game_board.gd", "var _is_lobby_bot: bool = false"): True,
        ("scenes/board/game_board.gd", "\tvar b := NetworkManager.is_lobby_bot_game()"): True,
        (POLICY, "\t\tlobby_bot = NetworkManager.is_lobby_bot_game()"): False,
        ("scripts/net/network_manager.gd", "func is_lobby_bot_game() -> bool:"): False,
        ("scenes/board/modules/x.gd", "\tif _table.is_lobby_bot():"): False,
        ("scripts/session/x.gd", "\tlocal_player_id = _board.local_player_id"): True,
        ("scripts/server/x.gd", "var local_player_id: int = -1"): True,
        ("scripts/session/x.gd", "\tfunc f(local_player_id: int) -> void:"): True,
        ("scenes/board/modules/x.gd", "\treturn _board.hand_for(_board.local_player_id)"): True,
        ("scenes/board/game_board.gd", "\tif chooser_id != local_player_id:"): True,
        ("scenes/board/game_board.gd", "var local_player_id: int = 0"): True,
        ("scenes/board/modules/x.gd", "\tget: return _board.local_player_id"): True,
        ("tests/harness/x.gd", "\t\t\tboard.local_player_id = my_pid"): True,
        ("tests/unit/session/x.gd", "\tvar local_player_id: int = 0"): True,
        # tests/ is scanned for local_player_id only.
        ("tests/unit/x.gd", "\tboard.is_bot_game = true"): False,
        # NetworkManager's seat, another name, the view.
        ("scripts/session/x.gd", "\treturn NetworkManager.local_player_id if NetworkManager.local_player_id >= 0 else 0"): False,
        ("scripts/session/x.gd", "\treturn NetworkManager.get_local_player_id()"): False,
        (NETWORK_MANAGER, "var local_player_id: int = -1"): False,
        ("scenes/lobby/x.gd", "\tNetworkManager.local_player_id = 0"): False,
        ("tests/ui/x.gd", "\t_before = NetworkManager.local_player_id"): False,
        ("scenes/board/x.gd", "\tvar s := NetworkManager.get_local_player_id()"): False,
        ("scenes/board/x.gd", "\tvar s := _table.viewer()"): False,
        ("scenes/board/x.gd", "\tvar my_local_player_ids := []"): False,
    }
    for (path, src), want in strict.items():
        if bool(list(strict_violations(path, [src]))) != want:
            print("SELF-TEST mismatch (strict): %s: %s" % (path, src))
            ok = False
    return ok


def main(argv):
    if not self_test():
        return 1
    fill_hits = Hits()
    strict = []
    for top in ("scripts", "scenes", "tests"):
        for path in gd_files(top):
            lines = read_lines(path)
            strict.extend(strict_violations(path, lines))
            for key, line in fill_read_sites(path, lines):
                fill_hits.add(key, "%s:%d" % (path, line))
    for v in strict:
        print("TABLE VIEW  " + v)
    if strict:
        print("\nAsk GameSession.table (TableView): BoardModule.find_table(self) in a"
              " module, _session.table on the board: has_remote_seats() /"
              " is_remote(seat), kind(seat), is_lesson(), acting_seat(),"
              " opponents_of(seat), head_to_head_opponent_seat(seat), viewer()"
              " (session.table in a test or harness; bind a test's view with"
              " TableView.for_fills or GameSession.bind_seated_table;"
              " hunterdurbin/godzilla-sim-issue-tracker#263,"
              " hunterdurbin/godzilla-sim-issue-tracker#264). SeatFillPolicy alone"
              " reads NetworkManager for seat fills.")
    fill_status = run(argv, fill_hits, FILL_ALLOWLIST,
                      "Seat-fill reads of NetworkManager / SessionConfig in the match screen's scenes, waiting to ask GameSession.table.",
                      "check_table_view_reads.py", "NEW seat-fill read",
                      "Ask GameSession.table (TableView): SeatFillPolicy alone reads"
                      " NetworkManager / SessionConfig for seat fills; the board asks"
                      " has_remote_seats() / is_remote(seat), has_kind(kind), is_lesson(),"
                      " is_lobby_bot(), viewer() (hunterdurbin/godzilla-sim-issue-tracker#263).")
    return 1 if strict else fill_status


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
