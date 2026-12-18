#!/usr/bin/env python3
"""The board asks GameSession.table (TableView) seat questions, not seat flags.

Which Table this is, how each seat is filled and whose side the screen shows
were boolean flags on GameBoard read through `_board` across the board's
modules (maintainability T3a, hunterdurbin/godzilla-sim-issue-tracker#263;
docs/architecture/maintainability-patterns.md § T3). Each flag is now a
forwarding getter over the view, and its readers move to the view one flag at
a time (`_is_lobby_bot` → `is_hotseat_game` → `is_lesson_game` →
`is_bot_game` → `is_multiplayer_game`), then the `1 - x` idioms.

Ratchet (table_view_reads_allowlist.txt; it only shrinks), in scenes/**/*.gd
(comments stripped):
- a `_board.<seat flag>` read, for the five flags above;
- `1 - <player id>` seat arithmetic (a name ending in `pid`, `_id` or
  `player`, as check_effects_seat_arithmetic.py reads it): the other player
  only at Head-to-head. Ask `table.opponents_of(seat)`.

Strict, in scripts/ and scenes/:
- a flag whose readers have moved (MOVED_FLAGS) is gone: its forwarder was
  deleted, so any mention of its name is a new reader;
- `NetworkManager.is_lobby_bot_game()` is read only by SeatFillPolicy (the one
  reader of NetworkManager / SessionConfig for seat fills) and defined by
  NetworkManager.

Built-in pattern self-test.

Usage: python3 scripts/tools/check_table_view_reads.py [--update]
"""
import os
import re
import sys

from check_effects_seat_arithmetic import is_seat_arithmetic
from gd_ratchet import ROOT, Hits, read_lines, run

ALLOWLIST = os.path.join(ROOT, "scripts", "tools", "table_view_reads_allowlist.txt")
SEAT_FLAGS = ("is_multiplayer_game", "is_bot_game", "is_lesson_game",
              "is_hotseat_game", "_is_lobby_bot")
# Flags whose readers have moved to the view (in migration order); each
# later PR of #263 adds its flag here when it deletes the forwarder.
MOVED_FLAGS = ("_is_lobby_bot",)
FLAG_READ_RE = re.compile(r"\b_board\.(%s)\b" % "|".join(SEAT_FLAGS))
MOVED_RE = re.compile(r"\b(%s)\b" % "|".join(MOVED_FLAGS))
LOBBY_FILL_RE = re.compile(r"\bis_lobby_bot_game\s*\(")
POLICY = "scripts/session/seat_fill_policy.gd"
LOBBY_OWNERS = (POLICY, "scripts/net/network_manager.gd")


def gd_files(top):
    for dirpath, _dirs, files in os.walk(os.path.join(ROOT, top)):
        for f in sorted(files):
            if f.endswith(".gd"):
                yield os.path.relpath(os.path.join(dirpath, f), ROOT)


def ratchet_sites(path, lines):
    """(key, line number) per `_board.<seat flag>` read or `1 - <player id>`
    in a scenes/ file."""
    if not path.startswith("scenes/"):
        return
    for i, line in enumerate(lines, 1):
        n = len(FLAG_READ_RE.findall(line)) + (1 if is_seat_arithmetic(line) else 0)
        for _ in range(n):
            yield "%s: %s" % (path, line.strip()), i


def strict_violations(path, lines):
    """'<path>:<line>  <why>' per moved-flag mention or lobby-bot fill read
    outside its owners."""
    for i, line in enumerate(lines, 1):
        m = MOVED_RE.search(line)
        if m:
            yield "%s:%d  `%s` was moved to GameSession.table: %s" % (path, i, m.group(1), line.strip())
        if LOBBY_FILL_RE.search(line) and path not in LOBBY_OWNERS:
            yield "%s:%d  is_lobby_bot_game() outside SeatFillPolicy: %s" % (path, i, line.strip())


def self_test():
    ok = True
    ratchet = {
        ("scenes/board/modules/x.gd", "\tif _board.is_multiplayer_game and pid != me:"): 1,
        ("scenes/board/modules/x.gd", "\tif _board.is_bot_game or _board.is_lesson_game:"): 2,
        ("scenes/board/modules/x.gd", "\treturn _board.is_hotseat_game"): 1,
        ("scenes/board/modules/x.gd", "\tvar opp := 1 - _board.local_player_id"): 1,
        ("scenes/board/modules/x.gd", "\tvar opp: int = 1 - player_id"): 1,
        ("scenes/board/modules/x.gd", "\tvar opp: int = 1 - pid"): 1,
        ("scenes/board/modules/x.gd", "\tvar last := size - 1 - i"): 0,
        ("scenes/board/modules/x.gd", "\tif _board.is_multiplayer_game_x:"): 0,
        ("scenes/board/modules/x.gd", "\tif is_multiplayer_game:"): 0,
        ("scenes/board/modules/x.gd", "\tif table.has_remote_seats():"): 0,
        ("scripts/session/x.gd", "\tif _board.is_multiplayer_game:"): 0,
    }
    for (path, src), want in ratchet.items():
        got = len(list(ratchet_sites(path, [src])))
        if got != want:
            print("SELF-TEST mismatch (ratchet, want %d got %d): %s" % (want, got, src))
            ok = False
    strict = {
        ("scenes/board/modules/x.gd", "\tif _board._is_lobby_bot:"): True,
        ("scenes/board/game_board.gd", "var _is_lobby_bot: bool = false"): True,
        ("scenes/board/game_board.gd", "\tvar b := NetworkManager.is_lobby_bot_game()"): True,
        (POLICY, "\t\tlobby_bot = NetworkManager.is_lobby_bot_game()"): False,
        ("scripts/net/network_manager.gd", "func is_lobby_bot_game() -> bool:"): False,
        ("scenes/board/modules/x.gd", "\tif _table.is_lobby_bot():"): False,
    }
    for (path, src), want in strict.items():
        if bool(list(strict_violations(path, [src]))) != want:
            print("SELF-TEST mismatch (strict): %s: %s" % (path, src))
            ok = False
    return ok


def main(argv):
    if not self_test():
        return 1
    hits = Hits()
    strict = []
    for top in ("scripts", "scenes"):
        for path in gd_files(top):
            lines = read_lines(path)
            strict.extend(strict_violations(path, lines))
            for key, line in ratchet_sites(path, lines):
                hits.add(key, "%s:%d" % (path, line))
    for v in strict:
        print("TABLE VIEW  " + v)
    if strict:
        print("\nAsk GameSession.table (TableView): BoardModule.find_table(self) in a"
              " module, _session.table on the board. SeatFillPolicy alone reads"
              " NetworkManager for seat fills.")
    status = run(argv, hits, ALLOWLIST,
                 "Seat-flag reads through _board and `1 - <player id>` in scenes/, waiting to ask GameSession.table.",
                 "check_table_view_reads.py", "NEW seat-flag read",
                 "Ask GameSession.table (TableView) instead: has_remote_seats() /"
                 " is_remote(seat), kind(seat), is_lesson(), acting_seat(),"
                 " opponents_of(seat) (hunterdurbin/godzilla-sim-issue-tracker#263).")
    return 1 if strict else status


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
