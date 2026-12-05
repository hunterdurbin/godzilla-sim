#!/usr/bin/env python3
"""Self-test of tests/sim/card_coverage.py's change classifier.

run_sim_diff.sh lets a card script whose change is "hint" (only public bot
hooks, or func headers that only gained trailing parameters) pass coverage
with no ability count, so a misclassified effect change would ship
unexercised. These cases pin which edits stay "effect".
"""
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "tests", "sim"))
from card_coverage import change_kind  # noqa: E402

BASE = """extends CardEffect

func on_enter(owner, opponent, handler = null) -> void:
\thandler.destroy(owner)

func bot_can_fulfill_on_enter(owner, opponent) -> bool:
\treturn true

func get_bot_tags() -> Array[String]:
\treturn ["boosts_cp"]

static func _bot_pick(owner) -> int:
\treturn 0

func is_x() -> bool: return true
"""

CASES = [
    ("unchanged", BASE, "hint"),
    ("bot_ hook body", BASE.replace("\treturn true\n", "\treturn false\n", 1), "hint"),
    ("get_bot_ hook body", BASE.replace('["boosts_cp"]', '["boosts_threat"]'), "hint"),
    ("new bot_ hook", BASE + "\nfunc bot_wants_invasion(owner) -> bool:\n\treturn true\n", "hint"),
    ("trailing param added", BASE.replace("handler = null) -> void:", "handler = null, extra := 0) -> void:"), "hint"),
    ("_bot_ helper body", BASE.replace("\treturn 0\n", "\treturn 1\n"), "effect"),
    ("effect body", BASE.replace("handler.destroy(owner)", "handler.destroy(opponent)"), "effect"),
    ("default value", BASE.replace("handler = null) -> void", "handler = 1) -> void"), "effect"),
    ("one-liner body", BASE.replace("bool: return true", "bool: return false"), "effect"),
    ("param removed", BASE.replace("opponent, handler = null) -> void", "opponent) -> void"), "effect"),
    ("param renamed", BASE.replace("(owner, opponent, handler = null) -> void", "(o, opponent, handler = null) -> void"), "effect"),
    ("bot_ hook param renamed", BASE.replace("(owner, opponent) -> bool", "(o, opponent) -> bool"), "hint"),
    ("new helper", BASE + "\nfunc _helper() -> int:\n\treturn 1\n", "effect"),
    ("comment in effect", BASE.replace("handler.destroy(owner)", "handler.destroy(owner)  # x"), "effect"),
    ("new script", None, "effect"),
]


def main():
    failed = 0
    for label, head, want in CASES:
        got = change_kind(None, BASE) if head is None else change_kind(BASE, head)
        if got != want:
            print("sim card coverage: %s -> %s, want %s" % (label, got, want))
            failed += 1
    if failed:
        print("sim card coverage: FAILED (%d case(s); tests/sim/card_coverage.py change_kind)" % failed)
        return 1
    print("sim card coverage: OK (%d cases)" % len(CASES))
    return 0


if __name__ == "__main__":
    sys.exit(main())
