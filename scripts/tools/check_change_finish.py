#!/usr/bin/env python3
"""Operations end with one change finish (ADR 0013, ADR 0005 addendum).

Every zone-changing operation writes, then hands one Change to
ChangeFinish.settle (scripts/effects/change_finish.gd), which runs log ->
card flight -> GameEvents signal -> report -> crush in a fixed order
(hunterdurbin/godzilla-sim-issue-tracker#261). Until the operations have
moved onto it (T2a: RageMover, MonsterMover, LeaveZone/DestructionEngine;
T2b: EnterZone, CardMover, CheckTiming's activation flight, the
phase_actions draws), the finish concerns they still run by hand are
grandfathered here.

RATCHET (change_finish_allowlist.txt; it only shrinks, gd_ratchet.py), in
scripts/ and scenes/ (tests may drive the pieces directly):
  crush:  a `crush_now(` call outside change_finish.gd and check_timing.gd;
  flight: a CardFlight emitter call (CardFlight.emit / emit_draw /
          emit_deck_shuffle / fly_leaving / fly_rage_cards) outside
          change_finish.gd and card_flight.gd;
  report: a `dispatcher.<report>(` call to one of the change reports
          (REPORTS: the trigger_* the kind table runs) outside
          change_finish.gd and trigger_dispatcher.gd;
  write:  an engine function (scripts/core/**, scripts/effects/*.gd) that
          writes a zone, the monster or Rage (WRITES) without a `settle(` /
          `settle_all(` call in the same function (per function, like
          check_zone_write_crush.py; receivers named like an engine module
          are skipped).
Keys are `<rule>: <file>: <func>: <name>`, one line per occurrence.

STRICT (no allowlist), already true:
  - no `settle(` / `settle_all(` in a card script (scripts/effects/<set>/):
    card scripts express intent through EffectHandler primitives;
  - no `await` in change_finish.gd: the finish never waits (ADR 0012);
  - no `Change.new(` (nor a `.new(` on a preload of change.gd) outside
    scripts/effects/change.gd: a Change is built only by its kind's
    factory, which are change.gd's static functions.

When T2b ends, the allowlist is empty and the ratchet becomes a ban.

Usage: python3 scripts/tools/check_change_finish.py [--update]
  --update  rewrite the allowlist from the tree (it must only shrink).
"""
import glob
import os
import re
import sys

import gd_ratchet
from gd_ratchet import ROOT, line_owners, strip_comment

FINISH = "scripts/effects/change_finish.gd"
# The Change record and its factories (ChangeFinish.Change, a preload alias).
CHANGE = "scripts/effects/change.gd"
ALLOWLIST = os.path.join(os.path.dirname(os.path.abspath(__file__)), "change_finish_allowlist.txt")
SCAN_DIRS = ("scripts", "scenes")
SKIP_FILES = {"scripts/effects/trigger_map.gd"}  # generated
# The change reports: the trigger_* the kind table runs. Once every
# operation settles, they are the module's alone.
REPORTS = (
    "trigger_when_invading", "trigger_monster_advance", "trigger_enter", "trigger_battle_card_played",
    "trigger_leave_play", "trigger_on_destroy", "trigger_crush_and_revenge", "trigger_zone_card_destroyed",
    "trigger_zone_changed", "trigger_strategy_discarded", "trigger_strategy_area_left",
    "trigger_hand_cards_discarded_batch", "trigger_card_returned_from_discard", "trigger_cards_drawn",
    "trigger_rage_changed",
)
# A zone, monster or Rage write (PlayerState mutators).
WRITES = ("push_zone_card", "add_card_under_zone", "move_zone_stack", "swap_zone_stacks", "clear_zone",
          "set_monster_zone", "set_rage")
# Files that define or own a concern, per rule.
OWNERS = {
    # The F4 board editor (a dev tool writing outside play) crushes after a
    # monster move it makes by hand (ADR 0005).
    "crush": {FINISH, "scripts/effects/check_timing.gd", "scripts/tools/board_editor.gd"},
    "flight": {FINISH, "scripts/core/card_flight.gd"},
    "report": {FINISH, "scripts/effects/trigger_dispatcher.gd"},
}
PLAYER_STATE = "scripts/core/player_state.gd"
# Receivers that are engine modules / the facade, not a PlayerState.
MODULE_RECEIVERS = {"mover", "effect_handler", "h", "enter_zone", "monster_mover", "leave_zone",
                    "rage_mover", "change_finish"}
# "<file>::<func>" -> why it writes with no settle.
WRITE_ALLOWED = {
    "scripts/effects/monster_mover.gd::place_at_start":
        "the starting zone at match setup: not a change, nothing to finish",
    "scripts/core/match_factory.gd::setup":
        "the starting Rage at match setup: not a change, nothing to finish",
}

CRUSH_RE = re.compile(r"\bcrush_now\s*\(")
FLIGHT_RE = re.compile(r"\bCardFlight\s*\.\s*(emit|emit_draw|emit_deck_shuffle|fly_leaving|fly_rage_cards)\s*\(")
REPORT_RE = re.compile(r"\bdispatcher\s*\.\s*(%s)\s*\(" % "|".join(REPORTS))
WRITE_RE = re.compile(r"(?:\b(\w+)|[\])])\s*\.\s*(%s)\s*\(" % "|".join(WRITES))
SETTLE_RE = re.compile(r"\bsettle(?:_all)?\s*\(")
AWAIT_RE = re.compile(r"\bawait\b")
CHANGE_NEW_RE = re.compile(r"\bChange\s*\.\s*new\s*\(|change\.gd\"\s*\)\s*\.\s*new\s*\(")


def gd_files(dirs):
    for d in dirs:
        for path in sorted(glob.glob(os.path.join(ROOT, d, "**", "*.gd"), recursive=True)):
            rel = os.path.relpath(path, ROOT)
            if rel not in SKIP_FILES:
                yield rel


def is_engine(path):
    return (path.startswith("scripts/core/") or
            (path.startswith("scripts/effects/") and path.count("/") == 2))


def is_card_script(path):
    return path.startswith("scripts/effects/") and path.count("/") == 3


def ratchet_hits(path, lines, hits):
    """Add `path`'s ratchet keys to `hits`."""
    owners = line_owners(lines)
    code = [strip_comment(l) for l in lines]
    for i, line in enumerate(code):
        func = owners[i] or "<module>"
        where = "%s:%d" % (path, i + 1)
        if path not in OWNERS["crush"] and CRUSH_RE.search(line):
            hits.add("crush: %s: %s: crush_now" % (path, func), where)
        if path not in OWNERS["flight"]:
            for m in FLIGHT_RE.finditer(line):
                hits.add("flight: %s: %s: CardFlight.%s" % (path, func, m.group(1)), where)
        if path not in OWNERS["report"]:
            for m in REPORT_RE.finditer(line):
                hits.add("report: %s: %s: %s" % (path, func, m.group(1)), where)
    if not is_engine(path) or path in (PLAYER_STATE, FINISH):
        return
    settles = {owners[i] for i, line in enumerate(code) if SETTLE_RE.search(line)}
    for i, line in enumerate(code):
        func = owners[i]
        if not func or func in settles or "%s::%s" % (path, func) in WRITE_ALLOWED:
            continue
        for m in WRITE_RE.finditer(line):
            if m.group(1) in MODULE_RECEIVERS:
                continue
            hits.add("write: %s: %s: %s" % (path, func, m.group(2)), "%s:%d" % (path, i + 1))


def strict_violations(path, lines):
    for i, raw in enumerate(lines):
        line = strip_comment(raw)
        where = "%s:%d  %s" % (path, i + 1, raw.strip())
        if is_card_script(path) and SETTLE_RE.search(line):
            yield "SETTLE in a card script  " + where
        if path == FINISH and AWAIT_RE.search(line):
            yield "AWAIT in the change finish  " + where
        if path != CHANGE and CHANGE_NEW_RE.search(line):
            yield "Change.new outside its factories  " + where


def self_test():
    ok = True
    eng = "scripts/effects/rage_mover.gd"
    cases = [
        # (path, source, expected ratchet keys)
        (eng, "func f() -> void:\n\tcheck_timing.crush_now(0)\n", ["crush: %s: f: crush_now" % eng]),
        (FINISH, "func f() -> void:\n\tcheck_timing.crush_now(0)\n", []),
        (eng, "func f() -> void:\n\tCardFlight.emit(events, [], {}, {}, c)\n",
         ["flight: %s: f: CardFlight.emit" % eng]),
        (eng, "func f() -> void:\n\tCardFlight.new_group(events)\n", []),
        (eng, "func f() -> void:\n\tdispatcher.trigger_rage_changed(0, 1, 2)\n",
         ["report: %s: f: trigger_rage_changed" % eng]),
        (eng, "func f() -> void:\n\tdispatcher.trigger_phase_start(p)\n", []),
        (eng, "func f() -> void:\n\tplayer.set_rage(2)\n", ["write: %s: f: set_rage" % eng]),
        (eng, "func f() -> void:\n\tplayer.set_rage(2)\n\tchange_finish.settle(c)\n", []),
        (eng, "func f() -> void:\n\tgame_state.players[0].clear_zone(2)\n", ["write: %s: f: clear_zone" % eng]),
        (eng, "func f() -> void:\n\tmonster_mover.set_monster_zone(2)\n", []),
        (eng, "func f() -> void:\n\tmonster_mover.set_monster_zone(2)\n\tplayer.set_rage(1)\n",
         ["write: %s: f: set_rage" % eng]),
        (eng, "func f() -> void:\n\t# check_timing.crush_now(0)\n\tpass\n", []),
        ("scenes/board/x.gd", "func f() -> void:\n\tplayer.set_rage(2)\n", []),
    ]
    # Every engine-module receiver is skipped (not a PlayerState write).
    for receiver in sorted(MODULE_RECEIVERS):
        cases.append((eng, "func f() -> void:\n\t%s.push_zone_card(0, c)\n" % receiver, []))
    # Every WRITE_ALLOWED function is skipped, and only that function.
    for entry in sorted(WRITE_ALLOWED):
        path, func = entry.split("::")
        cases.append((path, "func %s() -> void:\n\tplayer.set_rage(0)\n" % func, []))
        cases.append((path, "func %s_other() -> void:\n\tplayer.set_rage(0)\n" % func,
                      ["write: %s: %s_other: set_rage" % (path, func)]))
    for path, src, want in cases:
        hits = gd_ratchet.Hits()
        ratchet_hits(path, src.split("\n"), hits)
        got = sorted(hits.count.elements())
        if got != sorted(want):
            print("SELF-TEST mismatch: %s %r -> %s, expected %s" % (path, src, got, want))
            ok = False
    strict = [
        ("scripts/effects/ebp01/ebp01_001.gd", "\tctx.effect_handler.change_finish.settle(c)", True),
        (FINISH, "\tawait input.choose_option()", True),
        (FINISH, "\t## never awaits", False),
        (eng, "\tvar c := ChangeFinish.Change.new()", True),
        (FINISH, "\t\tvar change := Change.new()", True),
        (eng, '\tvar c = preload("res://scripts/effects/change.gd").new()', True),
        (CHANGE, "\tvar change := Change.new()", False),
        (eng, "\tvar c := ChangeFinish.Change.advance_step(0, 2, 3, false)", False),
    ]
    for path, src, want in strict:
        if bool(list(strict_violations(path, [src]))) != want:
            print("SELF-TEST mismatch (strict): %s %r" % (path, src))
            ok = False
    return ok


def main():
    if not self_test():
        return 1
    hits = gd_ratchet.Hits()
    strict = []
    for path in gd_files(SCAN_DIRS):
        with open(os.path.join(ROOT, path), encoding="utf-8") as fh:
            raw = fh.read().split("\n")
        ratchet_hits(path, raw, hits)
        strict.extend(strict_violations(path, raw))
    for v in strict:
        print(v)
    if strict:
        print("\nOperations settle through ChangeFinish; card scripts call EffectHandler"
              " primitives; the finish never awaits; a Change comes from its kind's factory"
              " (scripts/effects/change.gd)"
              " (docs/adr/0013).")
    status = gd_ratchet.run(
        sys.argv, hits, ALLOWLIST,
        header="Finish concerns operations still run by hand (ADR 0013; T2a/T2b move them onto ChangeFinish).",
        name="check_change_finish.py",
        new_label="NEW change-finish bypass",
        hint="End the operation with change_finish.settle(Change.<kind>(...)) instead of running the"
             " log / flight / signal / report / crush by hand (docs/adr/0013); a write is followed by settle(.")
    return 1 if strict else status


if __name__ == "__main__":
    sys.exit(main())
