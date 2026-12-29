#!/usr/bin/env python3
"""Per-copy card flags are read by key only in the modules that write them.

`played_from_effect`, `played_through_evolution` and `is_face_down` are
per-copy flags that one module writes and several layers read
(maintainability T5, hunterdurbin/godzilla-sim-issue-tracker#267;
docs/architecture/maintainability-patterns.md § 3 and § T5). A key read
(`x.get("flag")`, `x["flag"]`, `x.has("flag")`, `"flag" in x`) of a
misspelled key silently reads null / false: it passes the suites and fails
only in play. There is no accessor module (T5: it failed the deletion test);
this check is the whole fix.

Owners (the modules that write the flag; they may read it by key):
- `played_from_effect`: scripts/effects/trigger_dispatcher.gd. Its
  `_collect_enter_entries` stamps / erases the mark with each <Enter> entry,
  and its EBP04-041 re-trigger reads it back. The same fact reaches
  TriggerGate as the typed `TriggerEvent.played_from_effect` field (an
  attribute, not a key read, so not flagged).
- `played_through_evolution`: scripts/effects/trigger_dispatcher.gd (same
  stamp) and scripts/effects/enter_zone.gd (Evolve's early mark in
  `_announce_evolution`, for the board's zone sync).
- `is_face_down`: scenes/cards/card.gd, the Card node that declares the
  property and alone writes it (`set_face_down`). Its typed property read
  (`card.is_face_down` on a Card) is the interface and is not flagged; the
  key forms (`held_card.get("is_face_down")`, `"is_face_down" in card`) are
  untyped reflection: cast (`card is Card`) and read the property.

Ratchet (card_flag_reads_allowlist.txt; it only shrinks): a key read of one
of the flags in scripts/**/*.gd or scenes/**/*.gd (comments stripped)
outside its owners. A write is not a read: `x["flag"] = v` and
`x.erase("flag")` are not flagged. tests/ is not scanned (a test asserts
the engine's marks by key). One hit per occurrence.

Built-in pattern self-test.

Usage: python3 scripts/tools/check_card_flag_reads.py [--update]
(--update rewrites card_flag_reads_allowlist.txt)
"""
import os
import re
import sys

from gd_ratchet import ROOT, Hits, read_lines, run, strip_comment

ALLOWLIST = os.path.join(ROOT, "scripts", "tools", "card_flag_reads_allowlist.txt")
DISPATCHER = "scripts/effects/trigger_dispatcher.gd"
OWNERS = {
    "played_from_effect": (DISPATCHER,),
    "played_through_evolution": (DISPATCHER, "scripts/effects/enter_zone.gd"),
    "is_face_down": ("scenes/cards/card.gd",),
}
SCOPE = ("scripts", "scenes")
_FLAG_KEY = r"""&?(["'])(%s)\1""" % "|".join(OWNERS)
# Each pattern's last group is the flag name.
READ_RES = (
    re.compile(r"\.(?:get|has)\(\s*" + _FLAG_KEY),
    # An index read, not the target of an assignment (`=`, not `==`).
    re.compile(r"\[\s*" + _FLAG_KEY + r"\s*\](?!\s*=(?!=))"),
    re.compile(_FLAG_KEY + r"\s+in\b"),
)


def owners_text():
    """`flag in a / b; ...` from OWNERS, for the failure hint."""
    return "; ".join("%s in %s" % (flag, " / ".join(paths))
                     for flag, paths in OWNERS.items())


def gd_files(top):
    for dirpath, _dirs, files in os.walk(os.path.join(ROOT, top)):
        for f in sorted(files):
            if f.endswith(".gd"):
                yield os.path.relpath(os.path.join(dirpath, f), ROOT)


def read_sites(path, lines):
    """(key, line number) per key read of a per-copy flag outside its
    owners, one per occurrence."""
    for i, line in enumerate(lines, 1):
        for regex in READ_RES:
            for m in regex.finditer(line):
                if path not in OWNERS[m.group(m.lastindex)]:
                    yield "%s: %s" % (path, line.strip()), i


def self_test():
    ok = True
    cases = {
        # Key reads outside the owners.
        ("scripts/effects/ebp04/x.gd", '\tif ctx.card_data.get("played_from_effect", false):'): 1,
        ("scripts/effects/ebp01/x.gd", '\tif not ctx.card_data.get("played_through_evolution", false):'): 1,
        ("scripts/bot/x.gd", '\tvar evo: bool = card["played_through_evolution"]'): 1,
        ("scripts/bot/x.gd", '\tif card["played_from_effect"] == true:'): 1,
        ("scripts/bot/x.gd", "\tif card.has('played_from_effect'):"): 1,
        ("scenes/slots/slot.gd", '\t\tif not held_card.get("is_face_down"):'): 1,
        ("scenes/slots/slot.gd", '\t\tif not held_card.get(&"is_face_down"):'): 1,
        ("scenes/board/player_board.gd", '\t\tif "is_face_down" in card and card.is_face_down:'): 1,
        ("scenes/board/x.gd", '\tvar both := [c.get("played_from_effect"), c.get("played_through_evolution")]'): 2,
        # The owners read their own flags.
        (DISPATCHER, '\t\tplayer.current_monster.get("played_from_effect", false),'): 0,
        (DISPATCHER, '\t\tplayer.current_monster.get("played_through_evolution", false), false)'): 0,
        ("scripts/effects/enter_zone.gd", '\tif card.get("played_through_evolution", false):'): 0,
        ("scenes/cards/card.gd", '\tif self.get("is_face_down"):'): 0,
        # ...but only their own: enter_zone.gd does not write played_from_effect.
        ("scripts/effects/enter_zone.gd", '\tif card.get("played_from_effect", false):'): 1,
        # Writes.
        (DISPATCHER, '\t\tcard_data["played_from_effect"] = true'): 0,
        ("scripts/effects/x.gd", '\tcard["played_through_evolution"] = true'): 0,
        ("scripts/effects/x.gd", '\t\tcard_data.erase("played_from_effect")'): 0,
        # Attribute reads: the TriggerEvent field, the Card's typed property.
        ("scripts/effects/trigger_gate.gd", "\t\t\treturn bool(value) == (not event.played_from_effect)"): 0,
        ("scenes/board/modules/flight_queue.gd", "\tvar face_down: bool = fly.is_face_down"): 0,
        ("scenes/board/modules/x.gd", '\tif card and "card_data" in card and not card.is_face_down:'): 0,
        # Not a flag key: the event's own bookkeeping, a longer name, a TriggerGate key map.
        ("scripts/effects/trigger_event.gd", '\t_given["played_from_effect"] = true'): 0,
        ("scripts/effects/trigger_event.gd", '\t"on_enter": {"kind": Kind.AUTOMATIC, "keys": {"played_from_hand": "played_from_effect"}},'): 0,
        ("scripts/bot/x.gd", '\tif card.get("played_from_effect_turn", -1) == t:'): 0,
        ("scripts/session/state_codec.gd", '\tps.hand.append({"face_down": true, "id": "opponent_%d" % j})'): 0,
        # A commented-out read (read_lines strips comments before matching).
        ("scripts/bot/x.gd", strip_comment('\tx()  # card.get("played_from_effect")')): 0,
        ("scripts/bot/x.gd", strip_comment('\t# if card["played_through_evolution"]:')): 0,
    }
    for (path, src), want in cases.items():
        got = len(list(read_sites(path, [src])))
        if got != want:
            print("SELF-TEST mismatch (want %d got %d): %s: %s" % (want, got, path, src))
            ok = False
    return ok


def main(argv):
    if not self_test():
        return 1
    hits = Hits()
    for top in SCOPE:
        for path in gd_files(top):
            for key, line in read_sites(path, read_lines(path)):
                hits.add(key, "%s:%d" % (path, line))
    return run(argv, hits, ALLOWLIST,
            "Key reads of per-copy card flags outside the modules that write them.",
            "check_card_flag_reads.py", "NEW flag key read",
            "A per-copy flag is read by key only in the module that writes it"
            " (hunterdurbin/godzilla-sim-issue-tracker#267): %s. Elsewhere, ask for"
            " the fact: TriggerGate reads TriggerEvent.played_from_effect; a card"
            " script asks an EffectHandler query (add one to the engine if missing,"
            " scripts/effects/README.md); the board casts to Card and reads"
            " card.is_face_down." % owners_text())


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
