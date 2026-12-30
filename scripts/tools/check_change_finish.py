#!/usr/bin/env python3
"""Operations end with one change finish (ADR 0013, ADR 0005 addendum).

Every zone-changing operation writes, then hands one Change to
ChangeFinish.settle (scripts/effects/change_finish.gd), which runs log ->
card flight -> GameEvents signal -> report -> crush in a fixed order
(hunterdurbin/godzilla-sim-issue-tracker#261). Every operation has moved
onto it (T2a, T2b: hunterdurbin/godzilla-sim-issue-tracker#262), so the
finish concerns are the module's alone. STRICT, no allowlist, in scripts/
and scenes/ (tests may drive the pieces directly), per logical statement
(gd_ratchet.statements: a call wrapped over lines is one statement):

  crush:  `crush_now(` is called only in change_finish.gd;
  flight: the CardFlight emitters (CardFlight.emit / emit_deck_shuffle /
          fly_leaving) are called only in change_finish.gd (card_flight.gd's
          own unqualified calls are its internals);
  report: the change reports (REPORTS: the TriggerDispatcher `trigger_*`
          the kind table runs) are named only in change_finish.gd: they are
          the module's private reports (a call, a `.bind`, a Callable alike;
          their `func` headers are no use of them), and no `"trigger_" +`
          concatenation builds a report's name;
  write:  in an engine function (scripts/core/**, scripts/effects/*.gd;
          scripts/deck_analysis/ writes hypothetical states and is out of
          scope by design), a zone, monster or Rage write (WRITES) is
          followed by a `settle(` / `settle_all(` call later in the same
          function or inner-class method (receivers named like an engine
          module are skipped). Known limits (ADR 0005): the order is per
          function, not per path (a settle on another branch counts), and a
          lambda is part of the function that holds it;
  card:   no `settle(` / `settle_all(` in a card script
          (scripts/effects/<set>/): card scripts express intent through
          EffectHandler primitives;
  await:  no `await` in change_finish.gd: the finish never waits (ADR 0012);
  new:    no `Change.new(` (nor a `.new(` on a preload of change.gd) outside
          scripts/effects/change.gd: a Change is built only by its kind's
          factory, which are change.gd's static functions.

A function's statements include a one-line body on its `func` header line.
EXEMPT names the sanctioned exceptions, (rule, file, function) -> reason;
an entry that no longer matches a hit fails the check (it only shrinks).
check_zone_write_crush.py reads its write entries.

Usage: python3 scripts/tools/check_change_finish.py
"""
import glob
import os
import re
import sys

from gd_ratchet import ROOT, func_chunks, func_signature, statements

FINISH = "scripts/effects/change_finish.gd"
# The Change record and its factories (ChangeFinish.Change, a preload alias).
CHANGE = "scripts/effects/change.gd"
PLAYER_STATE = "scripts/core/player_state.gd"
SCAN_DIRS = ("scripts", "scenes")
SKIP_FILES = {"scripts/effects/trigger_map.gd"}  # generated
# The change reports: the trigger_* the kind table runs, the module's own.
REPORTS = (
    "trigger_when_invading", "trigger_monster_advance", "trigger_monster_reached_zone",
    "trigger_enter", "trigger_battle_card_played", "trigger_monster_played",
    "trigger_leave_play", "trigger_on_destroy", "trigger_crush_and_revenge", "trigger_zone_card_destroyed",
    "trigger_zone_changed", "trigger_strategy_discarded", "trigger_strategy_area_left",
    "trigger_hand_cards_discarded_batch", "trigger_card_returned_from_discard", "trigger_cards_drawn",
    "trigger_rage_changed",
)
# A zone, monster or Rage write (PlayerState mutators).
WRITES = ("push_zone_card", "add_card_under_zone", "move_zone_stack", "swap_zone_stacks", "clear_zone",
          "set_monster_zone", "set_rage")
# Receivers that are engine modules / the facade, not a PlayerState.
MODULE_RECEIVERS = {"mover", "effect_handler", "h", "enter_zone", "monster_mover", "leave_zone",
                    "rage_mover", "change_finish"}
# (rule, file, function) -> why that function may break that rule. An
# inner-class method is named "<Class>.<method>".
EXEMPT = {
    ("write", "scripts/effects/monster_mover.gd", "place_at_start"):
        "the starting zone at match setup: not a change, nothing to finish",
    ("write", "scripts/core/match_factory.gd", "setup"):
        "the starting Rage at match setup: not a change, nothing to finish",
    ("crush", "scripts/tools/board_editor.gd", "set_monster_zone"):
        "the F4 board editor, a dev tool writing outside play, crushes after a monster move it"
        " makes by hand (ADR 0005); it logs, flies and reports nothing, so it has no Change",
    ("report", "scripts/effects/trigger_dispatcher.gd", "trigger_all_monster_enter_abilities"):
        "EBP04-041's re-trigger of the monster's <Enter>: no card changes place, so no Change",
}

CRUSH_RE = re.compile(r"\bcrush_now\s*\(")
FLIGHT_RE = re.compile(r"\bCardFlight\s*\.\s*(emit|emit_deck_shuffle|fly_leaving)\s*\(")
REPORT_RE = re.compile(r"\b(?:%s)\b|[\"']trigger_\w*[\"']\s*\+" % "|".join(REPORTS))
WRITE_RE = re.compile(r"(?:\b(\w+)|[\])])\s*\.\s*(%s)\s*\(" % "|".join(WRITES))
SETTLE_RE = re.compile(r"\bsettle(?:_all)?\s*\(")
AWAIT_RE = re.compile(r"\bawait\b")
CHANGE_NEW_RE = re.compile(r"\bChange\s*\.\s*new\s*\(|change\.gd\"\s*\)\s*\.\s*new\s*\(")
# The calls only the finish makes: rule -> pattern.
CALL_RULES = {"crush": CRUSH_RE, "flight": FLIGHT_RE, "report": REPORT_RE}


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


def unsettled_writes(stmts):
    """The writes among one function's statements with no settle after them."""
    pending = []
    for s in stmts:
        pending.extend(s for m in WRITE_RE.finditer(s) if m.group(1) not in MODULE_RECEIVERS)
        if SETTLE_RE.search(s):
            pending = []
    return pending


INNER_FUNC_RE = re.compile(r"^([ \t]+)((?:static\s+)?func\s+(\w+)\s*\(.*)$")
CLASS_RE = re.compile(r"^([ \t]*)class\s+(\w+)")


def _inline_body(header):
    """The one-line body after a one-line `func` header's `:`, or ""."""
    sig = func_signature(header.strip())
    if sig is None or ":" not in sig[2]:
        return ""
    return sig[2].split(":", 1)[1]


def _split_methods(lines):
    """(rest, [(\"<Class>.<method>\", lines)]) of module-level lines: each
    inner-class method (innermost class) runs from its header to the next
    code line indented no deeper; `rest` is everything else."""
    rest, methods = [], []
    classes = []  # [(indent, name)] open at this line
    method = None  # (indent, name, lines)
    for line in lines:
        code = line.strip()
        indent = len(line) - len(line.lstrip(" \t"))
        if code and not code.startswith("#") and method and indent <= method[0]:
            methods.append((method[1], method[2]))
            method = None
        if method:
            method[2].append(line)
            continue
        m = CLASS_RE.match(line)
        if m:
            classes = [c for c in classes if c[0] < len(m.group(1))] + [(len(m.group(1)), m.group(2))]
        m = INNER_FUNC_RE.match(line)
        owners = [c for c in classes if c[0] < len(m.group(1))] if m else []
        if m and owners:
            method = (len(m.group(1)), "%s.%s" % (owners[-1][1], m.group(3)), [_inline_body(m.group(2))])
            continue
        rest.append(line)
    if method:
        methods.append((method[1], method[2]))
    return rest, methods


def units(text):
    """(name, statements) per unit of a GDScript source: each top-level func
    (its one-line body on the header included), each inner-class method
    ("<Class>.<method>") and the remaining module-level code ("")."""
    for func, chunk in func_chunks(text).items():
        lines = chunk.body.split("\n")
        if func:
            yield func, statements([_inline_body(chunk.header)] + lines)
            continue
        rest, methods = _split_methods(lines)
        yield "", statements(rest)
        for name, body in methods:
            yield name, statements(body)


def violations(path, text):
    """(rule, unit name, statement) per break of a rule in `path`."""
    for func, stmts in units(text):
        for s in stmts:
            for rule, pattern in CALL_RULES.items():
                if path != FINISH and pattern.search(s):
                    yield rule, func, s
            if is_card_script(path) and SETTLE_RE.search(s):
                yield "card", func, s
            if path == FINISH and AWAIT_RE.search(s):
                yield "await", func, s
            if path != CHANGE and CHANGE_NEW_RE.search(s):
                yield "new", func, s
        if func and is_engine(path) and path not in (PLAYER_STATE, FINISH):
            for s in unsettled_writes(stmts):
                yield "write", func, s


def unexempt(path, text):
    """(key, statement) per violation EXEMPT does not cover, plus the EXEMPT
    keys `path`'s violations do match (to find stale entries)."""
    found, used = [], set()
    for rule, func, s in violations(path, text):
        key = (rule, path, func)
        if key in EXEMPT:
            used.add(key)
        else:
            found.append((key, s))
    return found, used


def stale_exemptions(used):
    """The EXEMPT keys no violation matched."""
    return sorted(set(EXEMPT) - used)


def show(key):
    rule, path, func = key
    return "%s: %s::%s" % (rule, path, func or "<module>")


def self_test():
    ok = True
    eng = "scripts/effects/rage_mover.gd"
    card = "scripts/effects/ebp01/ebp01_001.gd"
    cases = [
        # (path, source, expected rule keys)
        (eng, "func f() -> void:\n\tcheck_timing.crush_now(0)\n", ["crush: %s::f" % eng]),
        (FINISH, "func f() -> void:\n\tcheck_timing.crush_now(0)\n", []),
        ("scripts/effects/check_timing.gd", "func crush_now(p: int) -> void:\n\tpass\n", []),
        (eng, "func f() -> void:\n\tCardFlight.emit(events, [], {}, {}, c)\n", ["flight: %s::f" % eng]),
        (eng, "func f() -> void:\n\tCardFlight.fly_leaving(\n\t\tevents, [], {}, {}, c)\n",
         ["flight: %s::f" % eng]),
        ("scripts/core/card_flight.gd", "static func fly_leaving() -> void:\n\temit(events, [], {}, {}, c)\n",
         []),
        (eng, "func f() -> void:\n\tCardFlight.new_group(events)\n", []),
        (eng, "func f() -> void:\n\tdispatcher.trigger_rage_changed(0, 1, 2)\n", ["report: %s::f" % eng]),
        (eng, "func f() -> void:\n\tvar r := dispatcher.trigger_enter.bind(0, c)\n", ["report: %s::f" % eng]),
        ("scripts/effects/trigger_dispatcher.gd", "func g() -> void:\n\ttrigger_enter(0, c)\n",
         ["report: scripts/effects/trigger_dispatcher.gd::g"]),
        ("scripts/effects/trigger_dispatcher.gd", "func trigger_enter(p: int) -> void:\n\tpass\n", []),
        (FINISH, "func f() -> void:\n\tdispatcher.trigger_enter(0, c)\n", []),
        (eng, "func f() -> void:\n\tdispatcher.trigger_phase_start(p)\n", []),
        (eng, "func f() -> void:\n\tplayer.set_rage(2)\n", ["write: %s::f" % eng]),
        (eng, "func f() -> void:\n\tplayer.set_rage(2)\n\tchange_finish.settle(c)\n", []),
        # a settle before the write does not follow it.
        (eng, "func f() -> void:\n\tchange_finish.settle(c)\n\tplayer.set_rage(2)\n", ["write: %s::f" % eng]),
        (eng, "func f() -> void:\n\tplayer.set_rage(2)\n\tchange_finish.settle(\n\t\tc)\n", []),
        (eng, "func f() -> void:\n\tgame_state.players[0].clear_zone(2)\n", ["write: %s::f" % eng]),
        (eng, "func f() -> void:\n\tmonster_mover.set_monster_zone(2)\n", []),
        (eng, "func f() -> void:\n\tmonster_mover.set_monster_zone(2)\n\tplayer.set_rage(1)\n",
         ["write: %s::f" % eng]),
        (eng, "func f() -> void:\n\t# check_timing.crush_now(0)\n\tpass\n", []),
        ("scenes/board/x.gd", "func f() -> void:\n\tplayer.set_rage(2)\n", []),
        (card, "func f() -> void:\n\tctx.effect_handler.change_finish.settle(c)\n", ["card: %s::f" % card]),
        (FINISH, "func f() -> void:\n\tawait input.choose_option()\n", ["await: %s::f" % FINISH]),
        (FINISH, "func f() -> void:\n\t## never awaits\n\tpass\n", []),
        (eng, "func f() -> void:\n\tvar c := ChangeFinish.Change.new()\n", ["new: %s::f" % eng]),
        (FINISH, "func f() -> void:\n\tvar change := Change.new()\n", ["new: %s::f" % FINISH]),
        (eng, 'func f() -> void:\n\tvar c = preload("res://scripts/effects/change.gd").new()\n',
         ["new: %s::f" % eng]),
        (CHANGE, "static func f() -> void:\n\tvar change := Change.new()\n", []),
        (eng, "func f() -> void:\n\tvar c := ChangeFinish.Change.advance_step(0, 2, 3, false)\n", []),
        # a one-line body on the func header line is scanned.
        (eng, "func f() -> void: player.set_rage(2)\n", ["write: %s::f" % eng]),
        (eng, "func f() -> void: dispatcher.trigger_enter(0, c)\n", ["report: %s::f" % eng]),
        (eng, "func f() -> void: player.set_rage(2); change_finish.settle(c)\n", []),
        # an inner-class method's write is checked, as "<Class>.<method>".
        (eng, "class Op:\n\tvar x := 1\n\n\tfunc w(p) -> void:\n\t\tp.push_zone_card(1, c)\n",
         ["write: %s::Op.w" % eng]),
        (eng, "class Op:\n\tfunc w(p) -> void:\n\t\tp.push_zone_card(1, c)\n\t\tchange_finish.settle(c)\n", []),
        (eng, "class A:\n\tclass B:\n\t\tstatic func w(p) -> void: p.set_rage(1)\n",
         ["write: %s::B.w" % eng]),
        # ... and a settle in one method does not cover another's write.
        (eng, "class Op:\n\tfunc a() -> void:\n\t\tchange_finish.settle(c)\n\n"
         "\tfunc w(p) -> void:\n\t\tp.set_rage(1)\n", ["write: %s::Op.w" % eng]),
        (eng, "class Op:\n\tfunc w(p) -> void:\n\t\tdispatcher.trigger_enter(0, c)\n",
         ["report: %s::Op.w" % eng]),
        # a report's name built by concatenation is a report.
        (eng, 'func f() -> void:\n\tdispatcher.call("trigger_" + what, 0, c)\n', ["report: %s::f" % eng]),
        (FINISH, 'func f() -> void:\n\tdispatcher.call("trigger_" + what, 0, c)\n', []),
        (eng, 'func f() -> void:\n\tvar label := "trigger_" \n', []),
    ]
    # Every engine-module receiver is skipped (not a PlayerState write).
    for receiver in sorted(MODULE_RECEIVERS):
        cases.append((eng, "func f() -> void:\n\t%s.push_zone_card(0, c)\n" % receiver, []))
    # Every EXEMPT function is exempt from its rule only, and only that function.
    samples = {
        "write": "\tplayer.set_rage(0)\n",
        "crush": "\tcheck_timing.crush_now(0)\n",
        "report": "\tdispatcher.trigger_enter(0, c)\n",
    }
    for rule, path, func in sorted(EXEMPT):
        cases.append((path, "func %s() -> void:\n%s" % (func, samples[rule]), []))
        cases.append((path, "func %s_other() -> void:\n%s" % (func, samples[rule]),
                      ["%s: %s::%s_other" % (rule, path, func)]))
        other = "report" if rule != "report" else "crush"
        cases.append((path, "func %s() -> void:\n%s" % (func, samples[other]),
                      ["%s: %s::%s" % (other, path, func)]))
    for path, src, want in cases:
        got = sorted(show(key) for key, _s in unexempt(path, src)[0])
        if got != sorted(want):
            print("SELF-TEST mismatch: %s %r -> %s, expected %s" % (path, src, got, want))
            ok = False
    # An EXEMPT entry no violation matches is stale; a matched one is not.
    rule, path, func = sorted(EXEMPT)[0]
    _found, used = unexempt(path, "func %s() -> void:\n%s" % (func, samples[rule]))
    if used != {(rule, path, func)} or stale_exemptions(used) != sorted(set(EXEMPT) - used):
        print("SELF-TEST mismatch: EXEMPT %s not matched" % show((rule, path, func)))
        ok = False
    if stale_exemptions(set()) != sorted(EXEMPT) or stale_exemptions(set(EXEMPT)):
        print("SELF-TEST mismatch: stale EXEMPT entries")
        ok = False
    return ok


def main():
    if not self_test():
        return 1
    found, used = [], set()
    for path in gd_files(SCAN_DIRS):
        with open(os.path.join(ROOT, path), encoding="utf-8") as fh:
            hits, matched = unexempt(path, fh.read())
        found.extend(hits)
        used |= matched
    stale = stale_exemptions(used)
    for key, s in found:
        print("CHANGE-FINISH BYPASS  %s  %s" % (show(key), s))
    for key in stale:
        print("EXEMPT entry matches nothing (remove it): " + show(key))
    if found:
        print("\nEnd the operation with change_finish.settle(Change.<kind>(...)) after its write instead"
              " of running the log / flight / signal / report / crush by hand; card scripts call"
              " EffectHandler primitives; the finish never awaits; a Change comes from its kind's"
              " factory (scripts/effects/change.gd) (docs/adr/0013). A function that must break a"
              " rule goes in EXEMPT in scripts/tools/check_change_finish.py with its reason.")
    if found or stale:
        return 1
    print("check_change_finish.py: OK (%d exempt)" % len(EXEMPT))
    return 0


if __name__ == "__main__":
    sys.exit(main())
