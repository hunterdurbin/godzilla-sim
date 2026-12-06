#!/usr/bin/env python3
"""Every engine zone write ends with the Crush hook.

Crush (11.3) is an interrupt rule action (11.1.2.1): a battle card that ends
up in the same zone as its master's monster is destroyed at once, not at the
next check timing (hunterdurbin/godzilla-sim-issue-tracker#77, #86). The engine
does that with one hook, CheckTiming.crush_now(<player>), which each operation
calls after reporting its own event to TriggerDispatcher (the move's own
abilities must see the zone before the crush, so the hook is not inside the
PlayerState mutator).

Flags a top-level engine function (scripts/core/**, scripts/effects/*.gd)
that calls a PlayerState mutator which can put a card in a zone or move the
monster -- push_zone_card, add_card_under_zone, move_zone_stack,
swap_zone_stacks, set_monster_zone -- without also calling `crush_now(` in
the same function. The ALLOWED functions below write without crushing, each
with its reason. Outside-play writers (state restore, hypothetical states,
the board editor) live outside this scope. The check is per function, not
per path: a crush_now anywhere in the function satisfies it, so put the hook
last, after the operation's reports. Receivers named like an engine module
(MODULE_RECEIVERS) are skipped -- don't name a PlayerState local that way.

Usage: python3 scripts/tools/check_zone_write_crush.py
"""
import glob
import os
import re
import sys

from gd_ratchet import ROOT, func_chunks, strip_comment

PLAYER_STATE = "scripts/core/player_state.gd"
# Receivers that are engine modules / the facade, not a PlayerState: their
# same-named methods are operations that run the hook themselves.
MODULE_RECEIVERS = {"mover", "effect_handler", "h", "enter_zone", "monster_mover"}
# The receiver is a plain name (group 1) or any other expression ending in
# `]` / `)` (`game_state.players[pid].`, `get_player(x).`; group 1 empty).
WRITE_RE = re.compile(
    r"(?:\b(\w+)|[\])])\s*\.\s*(push_zone_card|add_card_under_zone|move_zone_stack"
    r"|swap_zone_stacks|set_monster_zone)\s*\(")
HOOK_RE = re.compile(r"\bcrush_now\s*\(")
# "<file>::<func>" -> why it writes without crushing.
ALLOWED = {
    "scripts/effects/monster_mover.gd::place_at_start":
        "the starting zone at match setup: not a move, every zone is empty",
}


def engine_files():
    for path in sorted(glob.glob(os.path.join(ROOT, "scripts", "core", "**", "*.gd"), recursive=True)):
        yield os.path.relpath(path, ROOT)
    for path in sorted(glob.glob(os.path.join(ROOT, "scripts", "effects", "*.gd"))):
        yield os.path.relpath(path, ROOT)


def violations(path, text):
    if path == PLAYER_STATE:
        return
    for name, (_header, body) in func_chunks(text).items():
        lines = [strip_comment(l) for l in body.split("\n")]
        writes = [(m.group(1), l.strip()) for l in lines for m in WRITE_RE.finditer(l)
                  if m.group(1) not in MODULE_RECEIVERS]
        if not writes or "%s::%s" % (path, name) in ALLOWED:
            continue
        if any(HOOK_RE.search(l) for l in lines):
            continue
        for _recv, line in writes:
            yield "%s::%s  %s" % (path, name, line)


def self_test():
    p = "scripts/effects/x.gd"
    cases = {
        "func f() -> void:\n\tplayer.move_zone_stack(1, 2)\n": True,
        "func f() -> void:\n\tplayer.move_zone_stack(1, 2)\n\tcheck_timing.crush_now(0)\n": False,
        "func f() -> void:\n\tp.swap_zone_stacks(1, 2)\n\n\nfunc g() -> void:\n\tcheck_timing.crush_now(0)\n": True,
        "func f() -> void:\n\tplayer.set_monster_zone(3)\n": True,
        "func f() -> void:\n\tplayer.push_zone_card(1, c)  # check_timing.crush_now(0)\n": True,
        "func f() -> void:\n\tmover.move_zone_stack(player, 1, 2)\n": False,
        "func f() -> void:\n\tplayer.get_zone_stack(1)\n": False,
        "func f() -> void:\n\tgame_state.players[pid].push_zone_card(1, c)\n": True,
        "func f() -> void:\n\tget_player(0).set_monster_zone(3)\n": True,
    }
    bad = [src for src, expect in cases.items() if bool(list(violations(p, src))) != expect]
    allowed = "func place_at_start(z: int) -> void:\n\tgame_state.players[0].set_monster_zone(z)\n"
    if list(violations("scripts/effects/monster_mover.gd", allowed)):
        bad.append("ALLOWED place_at_start flagged")
    for b in bad:
        print("SELF-TEST mismatch: " + b.replace("\n", "\\n"))
    return not bad


def main():
    if not self_test():
        return 1
    found = []
    seen = set()
    for path in engine_files():
        with open(os.path.join(ROOT, path), encoding="utf-8") as fh:
            text = fh.read()
        found.extend(violations(path, text))
        seen.update("%s::%s" % (path, n) for n in func_chunks(text))
    stale = [k for k in ALLOWED if k not in seen]
    for v in found:
        print("ZONE WRITE without the Crush hook  " + v)
    for k in stale:
        print("ALLOWED entry no longer exists: " + k)
    if found:
        print("\nEnd the operation with check_timing.crush_now(<player>) after reporting its"
              " event (CheckTiming.crush_now: Crush is an interrupt, 11.1.2.1, 11.3), or add"
              " it to ALLOWED in scripts/tools/check_zone_write_crush.py with the reason.")
    if found or stale:
        return 1
    print("zone write crush hook: OK (%d allowed)" % len(ALLOWED))
    return 0


if __name__ == "__main__":
    sys.exit(main())
