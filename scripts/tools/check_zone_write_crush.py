#!/usr/bin/env python3
"""Every engine zone write ends with the Crush hook.

Crush (11.3) is an interrupt rule action (11.1.2.1): a battle card that ends
up in the same zone as its master's monster is destroyed at once, not at the
next check timing (hunterdurbin/godzilla-sim-issue-tracker#77, #86). The engine
does that with one hook, CheckTiming.crush_now(<player>), which the change
finish runs, last, for an operation that ends with `change_finish.settle(` /
`settle_all(` (ADR 0013) (the move's own abilities must see the zone before
the crush, so the hook is not inside the PlayerState mutator).
check_change_finish.py leaves `crush_now(` to the finish alone, so here the
hook is the settle.

Flags a top-level engine function (scripts/core/**, scripts/effects/*.gd)
that calls a PlayerState mutator which can put a card in a zone or move the
monster -- push_zone_card, add_card_under_zone, move_zone_stack,
swap_zone_stacks, set_monster_zone -- without also calling
`change_finish.settle(` / `settle_all(` in the same function; a settle of a
Change whose kind crushes nothing -- built by one of NON_CRUSHING_FACTORIES,
inline or into a local first -- is no hook. The ALLOWED
functions write without crushing, each with its reason: they are
check_change_finish.py's EXEMPT write entries, kept in that one place. Outside-play
writers (state restore, hypothetical states, the board editor) live outside
this scope. The check is per function, not per path: a crushing settle
anywhere in the function satisfies it. Receivers named like an engine module
(MODULE_RECEIVERS) are skipped -- don't name a PlayerState local that way.

Also flags an engine function that reports to TriggerDispatcher
(`dispatcher.trigger_*(`) AFTER it crushes -- a crushing settle or a call to
a function of the same file that makes one (an inner-class method called as
`<Class>.<method>(`) -- the reverse of ADR 0005's order
(write, report, crush; hunterdurbin/godzilla-sim-issue-tracker#88).

A zone write inside an inner class's method (a column-0 `class Name:` block)
is flagged outright: func_chunks lumps every inner class into the module-level
chunk, so the per-function crush pairing cannot see inside it. Move the write
into a top-level engine function (hunterdurbin/godzilla-sim-issue-tracker#106).
(The self-test's "<file>::<Class>" ALLOWED key is the form an exemption would
take; none is sanctioned.)

Usage: python3 scripts/tools/check_zone_write_crush.py
"""
import glob
import os
import re
import sys

from check_change_finish import EXEMPT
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
# The Crush hook: the change finish, whose settle ends with crush_now
# (ChangeFinish.settle / settle_all, ADR 0013) -- only called on the
# `change_finish` module, so another settle( is no hook.
HOOK_RE = re.compile(r"\bchange_finish\s*\.\s*settle(?:_all)?\s*\(")
# The Change factories whose kind crushes nothing (ChangeFinish.kinds:
# Crush.NONE): a settle of one, named by its factory, is no hook, so a report
# after it is no report after a crush.
NON_CRUSHING_FACTORIES = ("pile", "draw", "activation", "reveal", "stack_discarded")
_FACTORY_CALL = r"(?:ChangeFinish\s*\.\s*)?Change\s*\.\s*(?:%s)\s*\(" % "|".join(NON_CRUSHING_FACTORIES)
# change_finish.settle(<a non-crushing factory call>
NON_CRUSHING_SETTLE_RE = re.compile(r"\bchange_finish\s*\.\s*settle\s*\(\s*" + _FACTORY_CALL)
# change_finish.settle(<local>) -- a Change built into a local first.
SETTLE_LOCAL_RE = re.compile(r"\bchange_finish\s*\.\s*settle\s*\(\s*(\w+)\s*\)")
# var <local> := <a non-crushing factory call>
NON_CRUSHING_LOCAL_RE = re.compile(r"\bvar\s+(\w+)\s*(?::\s*[\w.]+\s*)?:?=\s*" + _FACTORY_CALL)
SETTLE_ALL_RE = re.compile(r"\bchange_finish\s*\.\s*settle_all\s*\(")
REPORT_RE = re.compile(r"\bdispatcher\s*\.\s*trigger_\w+\s*\(")
# "<file>::<func>" -> why it writes without crushing: check_change_finish.py's
# EXEMPT write entries (a write with no settle at all).
ALLOWED = {"%s::%s" % (path, func): why for (rule, path, func), why in EXEMPT.items() if rule == "write"}


def _is_hook(line, non_crushing_locals=()):
    """`line` (comment-stripped) runs the Crush hook: a change finish settle
    whose Change can crush -- not one of a
    NON_CRUSHING_FACTORIES Change, built inline or into one of
    `non_crushing_locals` first (settle_all always counts: its changes are
    built elsewhere)."""
    if not HOOK_RE.search(line):
        return False
    if SETTLE_ALL_RE.search(line):
        return True
    if NON_CRUSHING_SETTLE_RE.search(line):
        return False
    m = SETTLE_LOCAL_RE.search(line)
    return not (m and m.group(1) in non_crushing_locals)


def _hook_lines(lines):
    """Per comment-stripped line of one function: whether it runs the Crush
    hook (`_is_hook`, with the function's non-crushing locals so far)."""
    locals_seen = set()
    out = []
    for l in lines:
        m = NON_CRUSHING_LOCAL_RE.search(l)
        if m:
            locals_seen.add(m.group(1))
        out.append(_is_hook(l, locals_seen))
    return out


def engine_files():
    for path in sorted(glob.glob(os.path.join(ROOT, "scripts", "core", "**", "*.gd"), recursive=True)):
        yield os.path.relpath(path, ROOT)
    for path in sorted(glob.glob(os.path.join(ROOT, "scripts", "effects", "*.gd"))):
        yield os.path.relpath(path, ROOT)


def _crushing_call_re(text):
    """A call to this file's functions that run the Crush hook, or None when
    none does: a top-level func bare or as `self.<name>(` (func_chunks of the full
    text), an inner-class method as `<Class>.<name>(` (the innermost class
    owning it; func_chunks lumps inner classes into the module-level chunk, so
    _inner_class_crushers reads those)."""
    names = [re.escape(n) for n, chunk in func_chunks(text).items() if n and any(
        _hook_lines([strip_comment(l) for l in chunk.body.split("\n")]))]
    alts = [r"(?<![\w.])(?:self\s*\.\s*)?(?:%s)" % "|".join(names)] if names else []
    alts += [r"\b%s\s*\.\s*%s" % (re.escape(c), re.escape(m)) for c, m in _inner_class_crushers(text)]
    if not alts:
        return None
    return re.compile(r"(?:%s)\s*\(" % "|".join(alts))


INNER_FUNC_RE = re.compile(r"^([ \t]+)(?:static\s+)?func\s+(\w+)")
NESTED_CLASS_RE = re.compile(r"^([ \t]*)class\s+(\w+)")


def _inner_class_crushers(text):
    """{(class, method)} for each inner-class method whose body runs the
    Crush hook; class is the innermost class owning the method. A method runs
    to the next non-blank, non-comment line indented no deeper than its
    header."""
    inner = _inner_class_lines(text)
    out = set()
    classes = []  # [(indent, name)]: the classes open at this line
    method = None  # (indent, class, name)
    for i, line in enumerate(text.split("\n")):
        if i not in inner:
            classes, method = [], None
            continue
        code = strip_comment(line)
        if not code.strip():
            continue
        indent = len(line) - len(line.lstrip(" \t"))
        if method and indent <= method[0]:
            method = None
        m = NESTED_CLASS_RE.match(line)
        if m:
            classes = [c for c in classes if c[0] < indent] + [(indent, m.group(2))]
            continue
        m = INNER_FUNC_RE.match(line)
        if m:
            owners = [c for c in classes if c[0] < indent]
            method = (indent, owners[-1][1], m.group(2)) if owners else None
            continue
        if method and _is_hook(code):
            out.add(method[1:])
    return out


def report_after_crush(path, text):
    """`<file>::<func>  <report line>` per report made after the function has
    crushed (ADR 0005: write, report, crush). Inner classes are left out, as
    in violations: their writes are refused outright (inner_class_writes);
    but a call to an inner-class method that crushes counts as a crush."""
    helper_re = _crushing_call_re(text)
    for name, chunk in func_chunks(_without_inner_classes(text)).items():
        lines = [strip_comment(l) for l in chunk.body.split("\n")]
        crushed = False
        for l, hook in zip(lines, _hook_lines(lines)):
            if crushed and REPORT_RE.search(l):
                yield "%s::%s  %s" % (path, name, l.strip())
            if hook or (helper_re and helper_re.search(l)):
                crushed = True


INNER_CLASS_RE = re.compile(r"class\s+(\w+)")


def _inner_class_lines(text):
    """{line index: top-level inner class name} for the lines of every
    column-0 `class Name:` block (nested classes are indented inside it). A
    block runs to the next column-0 line that is not blank, a comment or a
    wrapped call's closing bracket."""
    owner = {}
    current = None
    for i, line in enumerate(text.split("\n")):
        if line.strip() and line[0] not in " \t#)]}":
            m = INNER_CLASS_RE.match(line)
            current = m.group(1) if m else None
        if current:
            owner[i] = current
    return owner


def _without_inner_classes(text):
    """<text> with every inner-class line blanked, so func_chunks' module-level
    chunk holds no class's methods (line numbers unchanged)."""
    inner = _inner_class_lines(text)
    return "\n".join("" if i in inner else line for i, line in enumerate(text.split("\n")))


def inner_class_writes(path, text):
    """`<file>::<Class>  <line>` per zone write inside an inner class."""
    if path == PLAYER_STATE:
        return
    owner = _inner_class_lines(text)
    for i, line in enumerate(text.split("\n")):
        if i not in owner or "%s::%s" % (path, owner[i]) in ALLOWED:
            continue
        code = strip_comment(line)
        for m in WRITE_RE.finditer(code):
            if m.group(1) not in MODULE_RECEIVERS:
                yield "%s::%s  %s" % (path, owner[i], code.strip())


def violations(path, text):
    if path == PLAYER_STATE:
        return
    # Inner-class lines are inner_class_writes' business, not the module chunk's.
    for name, chunk in func_chunks(_without_inner_classes(text)).items():
        lines = [strip_comment(l) for l in chunk.body.split("\n")]
        writes = [(m.group(1), l.strip()) for l in lines for m in WRITE_RE.finditer(l)
                  if m.group(1) not in MODULE_RECEIVERS]
        if not writes or "%s::%s" % (path, name) in ALLOWED:
            continue
        if any(_hook_lines(lines)):
            continue
        for _recv, line in writes:
            yield "%s::%s  %s" % (path, name, line)


def self_test():
    p = "scripts/effects/x.gd"
    cases = {
        "func f() -> void:\n\tplayer.move_zone_stack(1, 2)\n": True,
        "func f() -> void:\n\tplayer.move_zone_stack(1, 2)\n\tchange_finish.settle(c)\n": False,
        "func f() -> void:\n\tp.swap_zone_stacks(1, 2)\n\n\nfunc g() -> void:\n\tchange_finish.settle(c)\n": True,
        "func f() -> void:\n\tplayer.set_monster_zone(3)\n": True,
        "func f() -> void:\n\tplayer.push_zone_card(1, c)  # change_finish.settle(c)\n": True,
        # crush_now( itself is no hook here: it is the finish's alone.
        "func f() -> void:\n\tplayer.move_zone_stack(1, 2)\n\tcheck_timing.crush_now(0)\n": True,
        "func f() -> void:\n\tmover.move_zone_stack(player, 1, 2)\n": False,
        "func f() -> void:\n\tplayer.get_zone_stack(1)\n": False,
        "func f() -> void:\n\tgame_state.players[pid].push_zone_card(1, c)\n": True,
        "func f() -> void:\n\tget_player(0).set_monster_zone(3)\n": True,
        # hunterdurbin/godzilla-sim-issue-tracker#101: an inner class after a crushing func is not part of it.
        "func f() -> void:\n\tchange_finish.settle(c)\n\nclass Op:\n\tfunc w(p) -> void:\n"
        "\t\tp.push_zone_card(1, c)\n": True,
        # hunterdurbin/godzilla-sim-issue-tracker#106: a crush in one inner class does not cover another's write.
        "class A:\n\tfunc a(p) -> void:\n\t\tchange_finish.settle(c)\n\nclass B:\n"
        "\tfunc b(p) -> void:\n\t\tp.set_monster_zone(1)\n": True,
        # hunterdurbin/godzilla-sim-issue-tracker#106: nested class, extends header.
        "class A extends RefCounted:\n\tclass B:\n\t\tfunc b(p) -> void:\n"
        "\t\t\tp.swap_zone_stacks(1, 2)\n": True,
        # hunterdurbin/godzilla-sim-issue-tracker#106: comments and module receivers in an inner class are no write.
        "class A:\n\tfunc a(p) -> void:\n\t\t# p.push_zone_card(1, c)\n"
        "\t\tmover.push_zone_card(p, 1, c)\n": False,
        # hunterdurbin/godzilla-sim-issue-tracker#106: the top-level func after an inner class is still checked.
        "class A:\n\tvar x := 1\n\nfunc f(p) -> void:\n\tp.push_zone_card(1, c)\n": True,
        "class A:\n\tvar x := 1\n\nfunc f(p) -> void:\n\tp.push_zone_card(1, c)\n"
        "\tchange_finish.settle(c)\n": False,
        # the change finish's settle ends with the Crush hook (ADR 0013) ...
        "func f() -> void:\n\tplayer.set_monster_zone(3)\n\tchange_finish.settle(c)\n": False,
        "func f() -> void:\n\tplayer.set_monster_zone(3)\n\tchange_finish.settle_all(cs)\n": False,
        # ... but only the change finish's: another settle( is no hook.
        "func f() -> void:\n\tplayer.set_monster_zone(3)\n\tother.settle(c)\n": True,
        "func f() -> void:\n\tplayer.set_monster_zone(3)\n\tsettle(c)\n": True,
        # ... nor is a settle of a Change whose kind crushes nothing.
        "func f() -> void:\n\tplayer.set_monster_zone(3)\n\tchange_finish.settle(Change.reveal(c, a))\n": True,
        # a wrapped call's column-0 `)` does not end the func.
        "func f() -> void:\n\tplayer.move_zone_stack(\n\t\t1, 2,\n)\n\tchange_finish.settle(c)\n": False,
    }
    bad = [src for src, expect in cases.items()
           if bool(list(violations(p, src)) + list(inner_class_writes(p, src))) != expect]
    inner_src = "class A:\n\tfunc a(p) -> void:\n\t\tp.push_zone_card(1, c)\n"
    if list(violations(p, inner_src)):
        bad.append("inner-class write reported as a top-level one")
    if not list(inner_class_writes(p, inner_src)):
        bad.append("inner-class write not reported")
    allowed = "func place_at_start(z: int) -> void:\n\tgame_state.players[0].set_monster_zone(z)\n"
    if list(violations("scripts/effects/monster_mover.gd", allowed)):
        bad.append("ALLOWED place_at_start flagged")
    ALLOWED["x.gd::A"] = "self-test"
    if list(inner_class_writes("x.gd", inner_src)):
        bad.append("ALLOWED inner class flagged")
    del ALLOWED["x.gd::A"]
    order_cases = {
        # report, then crush: ADR 0005's order.
        "func f() -> void:\n\tp.push_zone_card(1, c)\n\tdispatcher.trigger_x(0, c)\n"
        "\tchange_finish.settle(c)\n": False,
        # crush, then report.
        "func f() -> void:\n\tp.push_zone_card(1, c)\n\tchange_finish.settle(c)\n"
        "\tdispatcher.trigger_x(0, c)\n": True,
        # crush through a same-file helper, then report (#88).
        "func g() -> void:\n\tp.add_card_under_zone(1, c)\n\tchange_finish.settle(c)\n\n\n"
        "func f() -> void:\n\tg()\n\tdispatcher.trigger_x(0, c)\n": True,
        "func g() -> void:\n\tchange_finish.settle(c)\n\n\n"
        "func f() -> void:\n\tdispatcher.trigger_x(0, c)\n\tg()\n": False,
        # a report after the change finish's settle is after its crush.
        "func f() -> void:\n\tp.set_monster_zone(3)\n\tchange_finish.settle(c)\n"
        "\tdispatcher.trigger_x(0, c)\n": True,
        # ... unless its Change's kind crushes nothing (a non-crushing factory,
        # inline or built into a local first): the Burst discard's PILE.
        "func f() -> void:\n\tchange_finish.settle(ChangeFinish.Change.pile([c], a, b, k, t))\n"
        "\tdispatcher.trigger_x(0, c)\n": False,
        "func f() -> void:\n\tvar ch := ChangeFinish.Change.draw(0, d, x)\n\tchange_finish.settle(ch)\n"
        "\tdispatcher.trigger_x(0, c)\n": False,
        # ... a crushing factory, or a local of one, still crushes.
        "func f() -> void:\n\tchange_finish.settle(ChangeFinish.Change.swap(0, 1, 2, a, b, l))\n"
        "\tdispatcher.trigger_x(0, c)\n": True,
        "func f() -> void:\n\tvar ch := ChangeFinish.Change.swap(0, 1, 2, a, b, l)\n"
        "\tchange_finish.settle(ch)\n\tdispatcher.trigger_x(0, c)\n": True,
        # a commented-out crush is no crush.
        "func f() -> void:\n\t# change_finish.settle(c)\n\tdispatcher.trigger_x(0, c)\n": False,
        # hunterdurbin/godzilla-sim-issue-tracker#106: one inner class's crush
        # does not order another class's report.
        "class A:\n\tfunc a() -> void:\n\t\tchange_finish.settle(c)\n\nclass B:\n"
        "\tfunc b() -> void:\n\t\tdispatcher.trigger_x(0, c)\n": False,
        # an inner-class helper that crushes, called as `Class.method(` by a
        # top-level func before its report, is a crush.
        "class Op:\n\tstatic func run(p) -> void:\n\t\tchange_finish.settle(c)\n\n\n"
        "func f() -> void:\n\tOp.run(p)\n\tdispatcher.trigger_x(0, c)\n": True,
        # ... reported before the helper runs: ADR 0005's order.
        "class Op:\n\tstatic func run(p) -> void:\n\t\tchange_finish.settle(c)\n\n\n"
        "func f() -> void:\n\tdispatcher.trigger_x(0, c)\n\tOp.run(p)\n": False,
        # ... and a sibling method that does not crush is no crush.
        "class Op:\n\tstatic func run(p) -> void:\n\t\tchange_finish.settle(c)\n\n"
        "\tstatic func peek(p) -> void:\n\t\tpass\n\n\n"
        "func f() -> void:\n\tOp.peek(p)\n\tdispatcher.trigger_x(0, c)\n": False,
        # ... nor is another class's same-named method.
        "class Op:\n\tstatic func run(p) -> void:\n\t\tchange_finish.settle(c)\n\n"
        "class Other:\n\tstatic func run(p) -> void:\n\t\tpass\n\n\n"
        "func f() -> void:\n\tOther.run(p)\n\tdispatcher.trigger_x(0, c)\n": False,
    }
    bad.extend(src for src, expect in order_cases.items()
               if bool(list(report_after_crush(p, src))) != expect)
    for b in bad:
        print("SELF-TEST mismatch: " + b.replace("\n", "\\n"))
    return not bad


def main():
    if not self_test():
        return 1
    found = []
    late = []
    inner = []
    seen = set()
    for path in engine_files():
        with open(os.path.join(ROOT, path), encoding="utf-8") as fh:
            text = fh.read()
        found.extend(violations(path, text))
        late.extend(report_after_crush(path, text))
        inner.extend(inner_class_writes(path, text))
        seen.update("%s::%s" % (path, n) for n in func_chunks(text))
        seen.update("%s::%s" % (path, n) for n in set(_inner_class_lines(text).values()))
    stale = [k for k in ALLOWED if k not in seen]
    for v in found:
        print("ZONE WRITE without the Crush hook  " + v)
    for v in late:
        print("REPORT after the Crush hook  " + v)
    for v in inner:
        print("ZONE WRITE in an inner class  " + v)
    for k in stale:
        print("ALLOWED entry no longer exists: " + k)
    if inner:
        print("\nMove the zone write out of the inner class into a top-level engine function"
              " (the check covers those: write, then a crushing settle).")
    if found or late:
        print("\nEnd the operation with change_finish.settle(<a crushing Change>) after its write:"
              " the finish reports, then crushes (ADR 0005, ADR 0013; Crush is an interrupt,"
              " 11.1.2.1, 11.3), or exempt it in EXEMPT in scripts/tools/check_change_finish.py"
              " with the reason.")
    if found or late or inner or stale:
        return 1
    print("zone write crush hook: OK (%d allowed)" % len(ALLOWED))
    return 0


if __name__ == "__main__":
    sys.exit(main())
