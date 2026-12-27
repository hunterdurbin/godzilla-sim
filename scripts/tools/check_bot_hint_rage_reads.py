#!/usr/bin/env python3
"""Bot hints ask what an opponent-Rage reduction can take, not their Rage.

On the bot's own turn the opponent's <Opponent's Turn> abilities are on: a
Rage floor (EBP05-005 <Dominate>; 5.19.2.1) can hold their Rage and EBP03-004
can prevent the reduction. A hint that reads the opponent's Rage says
"yes" to a play whose reduction does nothing
(hunterdurbin/godzilla-sim-issue-tracker#110). The hint asks
`CardEffect.opponent_rage_reducible_now(owner, opponent, effect_handler)` (or
EffectHandler.get_half_reducible_rage_by_opponent for a halving): the cap
RageMover.decrease applies.

A hint is any `bot_*` / `get_bot_*` function of a per-card script
(scripts/effects/<set>/*.gd), with the same-file helpers it calls (`_f(...)`,
`self._f(...)`), followed through helpers they call. In it this flags, on any
receiver that is not the owner:
  - `has_rage(`, or `.rage` tested against zero (`> 0`, `>= 1`, `== 0`, ...),
    which is has_rage() in other words;
  - any other `.rage` read (`>= 2`, `mini(opponent.rage, 3)`), unless the hint
    also asks one of QUERIES: then it is the card's own condition (EBP01-061's
    "5 or more") or the no-handler fallback (EBP05-062).
The owner is the hook's first parameter whatever its name, a
`var me := owner` copy of it, and the helper parameter it is passed to.

ALLOWED names the hints whose read is right, each with its reason: the
reduction can resolve on either turn, where the current state is the wrong
read, or the hint is about no reduction. A stale entry fails.

Not covered:
  - a helper in another file (a base class, CardUtils), or one passed as a
    Callable (`hand.any(_f)`) instead of called;
  - a read by name: `opponent.get("rage")`, `opponent["rage"]`;
  - a non-zero `.rage` read in a hint that asks a query elsewhere, e.g. in
    another branch;
  - a card with no hint at all, or a hint that ignores Rage: it takes the
    default or the bot's generic scorer
    (hunterdurbin/godzilla-sim-issue-tracker#309);
  - a player renamed any way but `var x := owner` (a loop, a lambda
    parameter, a later assignment): its reads are flagged as not the owner's.

Usage: python3 scripts/tools/check_bot_hint_rage_reads.py
"""
import re
import sys

from gd_ratchet import (blank_strings_and_comments, card_scripts, line_owners,
                        paren_body, read_lines, split_top_level)

HINT_RE = re.compile(r"^(get_)?bot_\w+$")
QUERIES = ("opponent_rage_reducible_now", "get_half_reducible_rage_by_opponent")
QUERY_RE = re.compile(r"\b(?:%s)\s*\(" % "|".join(QUERIES))
RECEIVER = r"(?:\b(?P<root>\w+)(?:\s*\.\s*\w+)*?\s*\.\s*)?"
HAS_RAGE_RE = re.compile(RECEIVER + r"(?:\b|_)has_rage\s*\(")
RAGE_RE = re.compile(RECEIVER + r"(?<=\.)\s*rage\b")
# A zero test, read after / before the `.rage`.
ZERO_AFTER_RE = re.compile(r"\s*(?:(?:>|<=|==|!=)\s*0|(?:>=|<)\s*1)(?![\w.])")
ZERO_BEFORE_RE = re.compile(r"(?<![\w.])(?:0\s*(?:<|>=|==|!=)|1\s*(?:<=|>))\s*$")
CALL_RE = re.compile(r"(?:(?<![\w.])|(?<![\w.])self\s*\.\s*)([A-Za-z_]\w*)\s*\(")
COPY_RE = re.compile(r"^\s*var\s+(\w+)\s*(?::\s*\w*\s*)?=\s*(\w+)\s*$", re.M)
ALLOWED = {
    # <Revenge> resolves on either turn (Q449); the floor and prevention are
    # <Opponent's Turn>, so the printed Rage is the better read
    # (hunterdurbin/godzilla-sim-issue-tracker#92).
    "scripts/effects/ebp03/ebp03_060.gd::bot_can_fulfill_on_revenge",
    # "If your opponent has 2 or fewer <Rage>": a condition, no reduction.
    "scripts/effects/ebp01/ebp01_077.gd::bot_can_fulfill_on_enter",
}


class Func:
    """A top-level func: its text from the header on (strings blanked), the
    line it starts on, its parameter names and its body's offset."""

    def __init__(self, name, first, text):
        header = re.search(r"\bfunc\s+%s\s*\(" % re.escape(name), text)
        inside, rest = paren_body(text, header.end() - 1) or ("", text[header.end():])
        self.first = first
        self.text = text
        self.body = len(text) - len(rest)
        self.params = [re.match(r"\w*", p).group(0) for p in split_top_level(inside)]

    def owner_names(self, passed):
        """The names that hold the owner, given its parameters that do."""
        own = set(passed)
        for m in COPY_RE.finditer(self.text, self.body):
            if m.group(2) in own:
                own.add(m.group(1))
        return own


def funcs(lines):
    """{name: Func} of a script's lines."""
    spans = {}
    for i, (line, name) in enumerate(zip(lines, line_owners(lines)), 1):
        if name:
            spans.setdefault(name, (i, []))[1].append(line)
    return {name: Func(name, first, blank_strings_and_comments("\n".join(body)))
            for name, (first, body) in spans.items()}


def reached(table, hint):
    """(Func, owner names) per func the hint runs in this file: itself and
    the helpers it calls, once per way the owner is passed to them."""
    todo = [(hint, frozenset(table[hint].params[:1]))]
    seen = set()
    while todo:
        name, passed = todo.pop()
        if (name, passed) in seen:
            continue
        seen.add((name, passed))
        func = table[name]
        own = func.owner_names(passed)
        yield func, own
        for m in CALL_RE.finditer(func.text, func.body):
            helper = table.get(m.group(1))
            args = paren_body(func.text, m.end() - 1)
            if helper is None or args is None:
                continue
            todo.append((m.group(1), frozenset(
                p for p, arg in zip(helper.params, split_top_level(args[0])) if arg in own)))


def is_zero_test(text, m):
    return bool(ZERO_AFTER_RE.match(text, m.end()) or ZERO_BEFORE_RE.search(text[:m.start()]))


def hint_reads(path, lines):
    """(key, report) per flagged opponent-Rage read a hint reaches; key is
    <path>::<hint>, the ALLOWED form."""
    table = funcs(lines)
    for hint in table:
        if not HINT_RE.match(hint):
            continue
        run = list(reached(table, hint))
        asks = any(QUERY_RE.search(func.text, func.body) for func, _own in run)
        found = set()
        for func, own in run:
            reads = list(HAS_RAGE_RE.finditer(func.text, func.body))
            reads += [m for m in RAGE_RE.finditer(func.text, func.body)
                      if not asks or is_zero_test(func.text, m)]
            found.update(func.first + func.text.count("\n", 0, m.end())
                         for m in reads if m.group("root") not in own)
        for i in sorted(found):
            yield "%s::%s" % (path, hint), "%s:%d  %s  (%s)" % (path, i, lines[i - 1].strip(), hint)


def violations(path, lines, allowed=frozenset()):
    for key, report in hint_reads(path, lines):
        if key not in allowed:
            yield report


def self_test():
    p = "scripts/effects/ebp01/ebp01_024.gd"
    hint = "func bot_can_fulfill_on_enter(owner: PlayerState, opponent: PlayerState) -> bool:\n"
    choice = "func get_bot_choice(owner: PlayerState, opponent: PlayerState) -> int:\n"
    query = "opponent_rage_reducible_now(owner, opponent, effect_handler)"
    cases = {
        hint + "\treturn opponent.has_rage()": True,
        hint + "\treturn owner.rage >= 2 and opponent.has_rage()": True,
        hint + "\tif not opponent . has_rage():\n\t\treturn false\n\treturn true": True,
        choice + "\treturn 0 if opponent.has_rage() else 1": True,
        "func bot_can_fulfill_on_phase_start(owner: PlayerState, opponent: PlayerState) -> bool:\n"
            "\treturn opponent.has_rage()": True,
        hint + "\treturn opponent_rage_reducible_now(owner, opponent, effect_handler)": False,
        hint + "\treturn owner.has_rage()": False,
        hint + "\t# opponent.has_rage() is not enough": False,
        "func on_enter(ctx: EffectContext) -> void:\n\tif ctx.opponent_has_rage():\n\t\tpass": False,
        "func _helper(opponent: PlayerState) -> bool:\n\treturn opponent.has_rage()": False,
        # .rage reads: a zero test is has_rage() in other words; any other
        # read stands only beside the query, as the card's own condition.
        hint + "\treturn opponent.rage > 0": True,
        hint + "\treturn opponent.rage >= 2": True,
        hint + "\treturn opponent . rage>=2": True,
        hint + "\treturn 5 <= opponent.rage": True,
        hint + "\tif opponent.rage == 0:\n\t\treturn false\n\treturn true": True,
        hint + "\tvar taken := mini(opponent.rage, 3)\n\treturn taken > 0": True,
        hint + "\treturn opponent.rage >= 5 and " + query: False,
        hint + "\tif effect_handler == null:\n\t\treturn opponent.rage >= 2\n"
            "\treturn effect_handler.get_half_reducible_rage_by_opponent(opponent.player_id) > 0": False,
        hint + "\treturn opponent.rage > 0 and " + query: True,
        hint + "\treturn 0 < opponent.rage and " + query: True,
        hint + "\treturn opponent.rage >= 10 and " + query: False,
        hint + "\treturn owner.rage >= 2": False,
        hint + "\treturn opponent.rage_marker_count > 0": False,
        hint + "\treturn prompt == \"opponent.rage > 0\"": False,
        # Every bot hook is a hint.
        "func bot_prefers_invasion_cost(owner: PlayerState, opponent: PlayerState, cost: Dictionary) -> bool:\n"
            "\treturn opponent.has_rage()": True,
        "func bot_wants_invasion(_owner: PlayerState, opponent: PlayerState) -> bool:\n"
            "\treturn opponent.rage >= 1": True,
        "func get_bot_zone_target(owner: PlayerState, opponent: PlayerState) -> int:\n"
            "\treturn 1 if opponent.has_rage() else -1": True,
        # The owner is the hook's first parameter, whatever its name.
        "func bot_wants_invasion(me: PlayerState, them: PlayerState) -> bool:\n"
            "\treturn me.has_rage() and me.rage >= 2": False,
        "func bot_wants_invasion(me: PlayerState, them: PlayerState) -> bool:\n"
            "\treturn them.has_rage()": True,
        "func bot_wants_invasion(opponent: PlayerState, owner: PlayerState) -> bool:\n"
            "\treturn owner.has_rage()": True,
        "func bot_wants_invasion(\n\t\tme: PlayerState,\n\t\tthem: PlayerState) -> bool:\n"
            "\treturn me.has_rage()": False,
        hint + "\tvar me := owner\n\treturn me.has_rage()": False,
        hint + "\tvar me: PlayerState = owner\n\treturn me.rage >= 2": False,
        hint + "\tvar them := opponent\n\treturn them.has_rage()": True,
        # Same-file helpers a hint calls, transitively, owner by argument.
        hint + "\treturn _can(opponent)\n\nfunc _can(p: PlayerState) -> bool:\n"
            "\treturn p.has_rage()": True,
        hint + "\treturn _can(owner)\n\nstatic func _can(p: PlayerState) -> bool:\n"
            "\treturn p.has_rage() and p.rage >= 2": False,
        hint + "\treturn self._can(owner, opponent)\n\nfunc _can(a: PlayerState, b: PlayerState) -> bool:\n"
            "\treturn b.rage > 0": True,
        hint + "\treturn _a(opponent)\n\nfunc _a(p: PlayerState) -> bool:\n\treturn _b(p)\n\n"
            "func _b(p: PlayerState) -> bool:\n\treturn _a(p) or p.has_rage()": True,
        hint + "\treturn " + query + " and _big(opponent)\n\nfunc _big(p: PlayerState) -> bool:\n"
            "\treturn p.rage >= 5": False,
        hint + "\treturn _can(owner) and _can(opponent)\n\nfunc _can(p: PlayerState) -> bool:\n"
            "\treturn p.has_rage()": True,
        # #101-style: module-level code after a hint is not in it.
        hint + "\treturn true\n\nvar x := func(): return opponent.has_rage()": False,
    }
    bad = []
    for src, expect in cases.items():
        lines = [l.split("#", 1)[0] for l in src.split("\n")]
        if bool(list(violations(p, lines))) != expect:
            bad.append(src)
    allowed_src = "func bot_can_fulfill_on_revenge(owner: PlayerState, opponent: PlayerState) -> bool:\n" \
        "\treturn opponent.has_rage()"
    if list(violations(p, allowed_src.split("\n"), {p + "::bot_can_fulfill_on_revenge"})):
        bad.append("allowed: " + allowed_src)
    for b in bad:
        print("SELF-TEST mismatch: " + b.replace("\n", "\\n"))
    return not bad


def main():
    if not self_test():
        return 1
    found = []
    used = set()
    scripts = 0
    for path in card_scripts():
        scripts += 1
        for key, report in hint_reads(path, read_lines(path)):
            if key in ALLOWED:
                used.add(key)
            else:
                found.append(report)
    stale = sorted(ALLOWED - used)
    for v in found:
        print("bot hint reads the opponent's Rage  " + v)
    for s in stale:
        print("ALLOWED entry reads no opponent Rage any more: " + s)
    if found or stale:
        print("\nAsk what the reduction can take: CardEffect.opponent_rage_reducible_now"
              "(owner, opponent, effect_handler), keeping the card's own condition"
              " (hunterdurbin/godzilla-sim-issue-tracker#110). A hint whose reduction"
              " can resolve on either turn, or that is about no reduction, goes in"
              " ALLOWED with its reason.")
        return 1
    print("bot hint Rage reads: OK (%d card scripts; %d allowed hint(s))"
          % (scripts, len(ALLOWED)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
