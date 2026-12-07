#!/usr/bin/env python3
"""Self-test of tests/sim/card_coverage.py's change classifier.

run_sim_diff.sh lets a card script whose change is "hint" (only public bot
hooks, or func headers that only gained trailing parameters) pass coverage
with no ability count, and an "inert" one (public bot_ hooks that only
appended defaulted parameters) pass with no deck at all, so a misclassified
change would ship unexercised. These cases pin which edits stay "effect" or
"hint".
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

func bot_pick_zone(
\t\towner,
\t\topponent,
) -> int:
\treturn 1

func is_x() -> bool: return true
"""

CASES = [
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
    # #95: a public bot_ hook whose body is unchanged and whose header only
    # gained defaulted trailing params cannot change behaviour -> "inert".
    ("bot_ hook gained defaulted param", BASE.replace("opponent) -> bool:", "opponent, _h = null) -> bool:"), "inert"),
    ("bot_ hook gained typed defaulted params", BASE.replace("opponent) -> bool:", "opponent, h: Object = null, n := 2) -> bool:"), "inert"),
    ("bot_ hook gained param, no default", BASE.replace("opponent) -> bool:", "opponent, _h) -> bool:"), "hint"),
    ("bot_ hook gained defaulted param + body", BASE.replace("opponent) -> bool:\n\treturn true", "opponent, _h = null) -> bool:\n\treturn false"), "hint"),
    ("bot_ hook param reordered", BASE.replace("(owner, opponent) -> bool:", "(opponent, owner) -> bool:"), "hint"),
    ("bot_ hook param removed", BASE.replace("(owner, opponent) -> bool:", "(owner) -> bool:"), "hint"),
    ("bot_ hook param renamed + default added", BASE.replace("(owner, opponent) -> bool:", "(owner, opp, _h = null) -> bool:"), "hint"),
    ("bot_ hook return type", BASE.replace("opponent) -> bool:", "opponent, _h = null) -> Variant:"), "hint"),
    ("get_bot_ hook gained defaulted param", BASE.replace("get_bot_tags() ->", "get_bot_tags(_h = null) ->"), "hint"),
    ("_bot_ helper gained defaulted param", BASE.replace("_bot_pick(owner) ->", "_bot_pick(owner, _h = null) ->"), "hint"),
    ("effect func gained defaulted param + bot_ inert", BASE.replace("handler = null) -> void:", "handler = null, extra := 0) -> void:").replace("opponent) -> bool:", "opponent, _h = null) -> bool:"), "hint"),
    ("bot_ inert + effect body", BASE.replace("opponent) -> bool:", "opponent, _h = null) -> bool:").replace("handler.destroy(owner)", "handler.destroy(opponent)"), "effect"),
    ("multi-line bot_ hook gained defaulted param", BASE.replace("\t\topponent,\n)", "\t\topponent,\n\t\t_h = null,\n)"), "inert"),
    ("multi-line bot_ hook gained param, no default", BASE.replace("\t\topponent,\n)", "\t\topponent,\n\t\t_h,\n)"), "hint"),
    ("bot_ hook gained side-effecting default", BASE.replace("opponent) -> bool:", "opponent, _h = owner.discard_hand()) -> bool:"), "hint"),
    ("bot_ hook gained constant-name default", BASE.replace("opponent) -> bool:", "opponent, _h = LIMIT) -> bool:"), "hint"),
    ("multi-line bot_ hook gained param, '=' only in a comment", BASE.replace("\t\topponent,\n)", "\t\topponent,\n\t\t_h  # = null later\n)"), "hint"),
    ("multi-line bot_ hook gained defaulted param + comment", BASE.replace("\t\topponent,\n)", "\t\topponent,  # who\n\t\t_h = null,  # (a, b)\n)"), "inert"),
    # #101: func_chunks ends a func at the next top-level line and gives an
    # annotation / doc comment to the func below it.
    ("annotation added above a bot_ hook", BASE.replace("func bot_can_fulfill_on_enter", "@warning_ignore(\"unused_parameter\")\nfunc bot_can_fulfill_on_enter"), "hint"),
    ("doc comment added above a bot_ hook", BASE.replace("func bot_can_fulfill_on_enter", "## Always.\nfunc bot_can_fulfill_on_enter"), "hint"),
    ("annotation added above an effect func", BASE.replace("static func _bot_pick", "@warning_ignore(\"unused_parameter\")\nstatic func _bot_pick"), "effect"),
    ("bot_ hook gained defaulted param + annotation", BASE.replace("func bot_can_fulfill_on_enter(owner, opponent)", "@warning_ignore(\"unused_parameter\")\nfunc bot_can_fulfill_on_enter(owner, opponent, _h = null)"), "hint"),
    ("bot_ hook appended after the last func", BASE + "\n\nfunc bot_wants_x(owner) -> bool:\n\treturn true\n", "hint"),
    ("inline-annotated bot_ hook added", BASE + "\n@warning_ignore(\"unused_parameter\") func bot_y(owner) -> bool:\n\treturn true\n", "hint"),
    ("@abstract added above a bot_ hook", BASE.replace("func bot_can_fulfill_on_enter", "@abstract\nfunc bot_can_fulfill_on_enter"), "hint"),
    ("const added after a bot_ hook", BASE.replace("\treturn true\n", "\treturn true\n\nconst LIMIT := 2\n", 1), "effect"),
    ("inner class added after a bot_ hook", BASE.replace("\treturn true\n", "\treturn true\n\nclass Pick:\n\tvar n := 1\n", 1), "effect"),
    ("multi-line bot_ hook gained defaulted param + body", BASE.replace("\t\topponent,\n) -> int:\n\treturn 1", "\t\topponent,\n\t\t_h = null,\n) -> int:\n\treturn 2"), "hint"),
]

# Cases on their own base: (label, base, head, want).
SHADOW = BASE.replace("extends CardEffect\n", "extends CardEffect\n\nvar flag = 1\n").replace(
    "\treturn true\n", "\treturn flag == 1\n", 1)
MULTI_EFFECT = BASE.replace("func on_enter(owner, opponent, handler = null) -> void:",
                            "func on_enter(\n\t\towner,\n\t\topponent,\n) -> void:")
CONST_AFTER_HOOK = BASE.replace("\treturn true\n", "\treturn true\n\nconst LIMIT := 2\n", 1)
STRING_IN_HOOK = BASE.replace("\treturn true\n", '\tvar s := """\nline\n"""\n\treturn s != ""\n', 1)
DOC_HEADER = BASE.replace("extends CardEffect\n", "extends CardEffect\n\n## X-001: card text\n## Tested: Yes\n\n")
BASED_CASES = [
    ("new bot_ hook between the file doc comment and an effect func", DOC_HEADER,
     DOC_HEADER.replace("\nfunc on_enter", "\nfunc bot_x() -> bool:\n\treturn true\n\n\nfunc on_enter"), "hint"),
    ("file doc comment edited (module-level)", DOC_HEADER, DOC_HEADER.replace("Tested: Yes", "Tested: No"), "effect"),
    ("const after a bot_ hook changed (module-level, #101)", CONST_AFTER_HOOK,
     CONST_AFTER_HOOK.replace("LIMIT := 2", "LIMIT := 3"), "effect"),
    ("column-0 line in a bot_ hook's multi-line string changed", STRING_IN_HOOK,
     STRING_IN_HOOK.replace("\nline\n", "\nother\n"), "hint"),
    ("unchanged", BASE, BASE, "hint"),
    ("bot_ hook gained param its body reads (shadows a member)", SHADOW,
     SHADOW.replace("opponent) -> bool:\n\treturn flag", "opponent, flag = null) -> bool:\n\treturn flag"), "hint"),
    ("multi-line effect func gained trailing param", MULTI_EFFECT,
     MULTI_EFFECT.replace("\t\topponent,\n) -> void:", "\t\topponent,\n\t\textra = 0,\n) -> void:"), "hint"),
]


def main():
    failed = 0
    cases = [(label, BASE, head, want) for label, head, want in CASES] + BASED_CASES
    for label, base, head, want in cases:
        if head == base:
            if label != "unchanged":
                print("sim card coverage: case %r does not edit its base" % label)
                failed += 1
                continue
        got = change_kind(None, base) if head is None else change_kind(base, head)
        if got != want:
            print("sim card coverage: %s -> %s, want %s" % (label, got, want))
            failed += 1
    if failed:
        print("sim card coverage: FAILED (%d case(s); tests/sim/card_coverage.py change_kind)" % failed)
        return 1
    print("sim card coverage: OK (%d cases)" % len(cases))
    return 0


if __name__ == "__main__":
    sys.exit(main())
