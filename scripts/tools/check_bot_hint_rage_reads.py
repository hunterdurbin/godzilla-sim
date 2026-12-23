#!/usr/bin/env python3
"""Bot hints ask what an opponent-Rage reduction can take, not has_rage().

On the bot's own turn the opponent's <Opponent's Turn> abilities are on: a
Rage floor (EBP05-005 <Dominate>; 5.19.2.1) can hold their Rage and EBP03-004
can prevent the reduction. A hint that reads the opponent's `has_rage()` says
"yes" to a play whose reduction does nothing
(hunterdurbin/godzilla-sim-issue-tracker#110). The hint asks
`CardEffect.opponent_rage_reducible_now(owner, opponent, effect_handler)` (or
EffectHandler.get_half_reducible_rage_by_opponent for a halving): the cap
RageMover.decrease applies.

Flags, in the per-card scripts (scripts/effects/<set>/*.gd), a `has_rage(`
call inside a `bot_can_fulfill_*` or `get_bot_choice` function whose receiver
is not `owner` (the card's own Rage, a cost such as EBP05-001's, is fine).
Not covered: a private helper the hint calls. ALLOWED names the hints whose
reduction can resolve on either turn, where the current state is the wrong
read, each with its reason; a stale entry fails.

Usage: python3 scripts/tools/check_bot_hint_rage_reads.py
"""
import re
import sys

from gd_ratchet import card_scripts, line_owners, read_lines

HINT_RE = re.compile(r"^(bot_can_fulfill_\w+|get_bot_choice)$")
READ_RE = re.compile(r"(?:(\w+)\s*\.\s*)?has_rage\s*\(")
OWN_RECEIVERS = {"owner"}
ALLOWED = {
    # <Revenge> resolves on either turn (Q449); the floor and prevention are
    # <Opponent's Turn>, so the printed Rage is the better read
    # (hunterdurbin/godzilla-sim-issue-tracker#92).
    "scripts/effects/ebp03/ebp03_060.gd::bot_can_fulfill_on_revenge",
}


def hint_reads(path, lines):
    """(key, report) per opponent has_rage() read in a hint; key is
    <path>::<func>, the ALLOWED form."""
    for i, (line, func) in enumerate(zip(lines, line_owners(lines)), 1):
        if not HINT_RE.match(func):
            continue
        if any(m.group(1) not in OWN_RECEIVERS for m in READ_RE.finditer(line)):
            yield "%s::%s" % (path, func), "%s:%d  %s" % (path, i, line.strip())


def violations(path, lines, allowed=frozenset()):
    for key, report in hint_reads(path, lines):
        if key not in allowed:
            yield report


def self_test():
    p = "scripts/effects/ebp01/ebp01_024.gd"
    hint = "func bot_can_fulfill_on_enter(owner: PlayerState, opponent: PlayerState) -> bool:\n"
    choice = "func get_bot_choice(owner: PlayerState, opponent: PlayerState) -> int:\n"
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
        print("bot hint reads has_rage()  " + v)
    for s in stale:
        print("ALLOWED entry reads no has_rage() any more: " + s)
    if found or stale:
        print("\nAsk what the reduction can take: CardEffect.opponent_rage_reducible_now"
              "(owner, opponent, effect_handler), keeping the card's own condition"
              " (hunterdurbin/godzilla-sim-issue-tracker#110). A hint whose reduction"
              " can resolve on either turn goes in ALLOWED with its reason.")
        return 1
    print("bot hint Rage reads: OK (%d card scripts; %d allowed either-turn hint(s))"
          % (scripts, len(ALLOWED)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
