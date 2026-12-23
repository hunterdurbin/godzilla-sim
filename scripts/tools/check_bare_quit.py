#!/usr/bin/env python3
"""Every quit goes through AppQuit.quit (scripts/util/app_quit.gd).

A sound or music playback still registered with the AudioServer at quit is
reported as a leaked AudioStreamPlaybackWAV + AudioStreamWAV at exit, and
stopping a player only drops its playback on the mixer's NEXT pass, so a
bare `get_tree().quit()` while a sound plays leaks it and fails the
--verbose leak gates (tests/harness/run_listen.sh,
.claude/skills/verify/leak_check.sh, the --verbose rows of
tests/ui/run_ui_tests.sh; hunterdurbin/godzilla-sim-issue-tracker#313).
AppQuit.quit(tree, code) releases the audio, waits for the mixer to drop
the playbacks, then quits.

Flags, under SCAN_DIRS and outside ALLOWED, any use of a quit:
- `x.quit` called or passed as a value (`get_tree().quit(1)`,
  `timeout.connect(get_tree().quit)`, `var q := tree.quit`,
  `tree.quit.call_deferred()`); only exactly `AppQuit.quit` (whitespace
  around the dot allowed) is exempt, not `MyAppQuit.quit`;
- an unqualified `quit` (a SceneTree script) called (`quit(0)`,
  `quit.call_deferred()`) or passed as an argument (`f(quit)`);
- the method named in a string: `"quit"` / `'quit'` on a line with
  `call_deferred`, `Callable(` or `call(` (`call_deferred("quit")`,
  `Callable(tree, "quit")`).
Comments are ignored; string literals are, except for the last form.

Usage: python3 scripts/tools/check_bare_quit.py
"""
import os
import re
import sys

from gd_ratchet import ROOT, strip_comment

SCAN_DIRS = ("scripts", "scenes", "tests/harness", "tests/ui", ".claude/skills/verify")
_UI_NOT_GATED = "a tests/ui scene with no --verbose leak row in run_ui_tests.sh"
# Files that may quit directly, each with the reason.
ALLOWED = {
    "scripts/util/app_quit.gd": "AppQuit itself",
    "scripts/services/update_installer.gd":
        "restart releases the audio before the swap, then quits at once (the new process is running)",
    "scripts/tools/check_designer_contract.gd": "a SceneTree --script tool that plays no audio",
    "scripts/tools/dump_ability_declarations.gd": "a SceneTree --script tool that plays no audio",
    "scripts/tools/dump_gdscript_warnings.gd": "a SceneTree --script tool that plays no audio",
    "tests/ui/board_intent_trace_test.gd": _UI_NOT_GATED,
    "tests/ui/board_targets_test.gd": _UI_NOT_GATED,
    "tests/ui/choice_panel_geometry_test.gd": _UI_NOT_GATED,
    "tests/ui/deck_builder_pad_nav_test.gd": _UI_NOT_GATED,
    "tests/ui/extras_pad_nav_test.gd": _UI_NOT_GATED,
    "tests/ui/gamepad_board_nav_mobile_test.gd": _UI_NOT_GATED,
    "tests/ui/gamepad_board_nav_test.gd": _UI_NOT_GATED,
    "tests/ui/gamepad_overlay_nav_test.gd": _UI_NOT_GATED,
    "tests/ui/intent_policy_board_test.gd": _UI_NOT_GATED,
    "tests/ui/lesson_mode_boot_test.gd": _UI_NOT_GATED,
    "tests/ui/replay_viewer_pad_nav_test.gd": _UI_NOT_GATED,
    "tests/ui/strategy_zone_choice_test.gd": _UI_NOT_GATED,
}
# `<receiver>.quit` (group 1: the word before the dot, "" after a call).
MEMBER_RE = re.compile(r"(\w*)\s*\.\s*quit\b")
# An unqualified `quit` called, or passed as an argument.
BARE_RE = re.compile(r"(?<![\w.])quit\b\s*[(.]|[(,]\s*quit\s*[),]")
# The method by name: a quoted quit beside call_deferred / Callable( / call(.
NAMED_RE = re.compile(r"[\"']quit[\"']")
DYNAMIC_CALL_RE = re.compile(r"\bcall_deferred\b|\bCallable\s*\(|\bcall\s*\(")
STRING_RE = re.compile(r"\"(?:\\.|[^\"\\])*\"|'(?:\\.|[^'\\])*'")


def code_only(line):
    """The line with its comment dropped and its string literals emptied."""
    return STRING_RE.sub('""', strip_comment(line))


def gd_files():
    for d in SCAN_DIRS:
        for dirpath, _dirs, files in os.walk(os.path.join(ROOT, d)):
            for f in sorted(files):
                if f.endswith(".gd"):
                    yield os.path.relpath(os.path.join(dirpath, f), ROOT)


def quits(line):
    """Whether the line uses a quit other than AppQuit.quit."""
    raw = strip_comment(line)
    if NAMED_RE.search(raw) and DYNAMIC_CALL_RE.search(raw):
        return True
    code = code_only(line)
    if any(m.group(1) != "AppQuit" for m in MEMBER_RE.finditer(code)):
        return True
    # Members checked: blank them, so `AppQuit. quit(` is no bare quit.
    return bool(BARE_RE.search(MEMBER_RE.sub(" _member_", code)))


def violations(path, lines):
    if path in ALLOWED:
        return
    for i, line in enumerate(lines, 1):
        if quits(line):
            yield "%s:%d  %s" % (path, i, line.strip())


def self_test():
    cases = {
        ("tests/harness/online_pilot.gd", "\tget_tree().quit(0)"): True,
        ("scenes/menus/main_menu.gd", "\t\tget_tree().quit()"): True,
        ("scripts/server/server_main.gd", "\ttree.quit (1)"): True,
        (".claude/skills/verify/smoke_driver.gd", "\tget_tree().quit()"): True,
        ("tests/ui/lesson_layer_test.gd", "\tget_tree().quit(code)"): True,
        ("scripts/tools/some_tool.gd", "\tquit(0)"): True,
        ("scripts/tools/some_tool.gd", "\tquit.call_deferred()"): True,
        ("scenes/menus/main_menu.gd", "\tget_tree().quit.call_deferred(1)"): True,
        ("scripts/util/app_quit.gd", "\ttree.quit(_exit_code)"): False,
        ("tests/harness/online_pilot.gd", "\tAppQuit.quit(get_tree(), 0)"): False,
        ("scenes/menus/main_menu.gd", "\tAppQuit.quit(get_tree())"): False,
        ("scenes/menus/main_menu.gd", "x()  # get_tree().quit()"): False,
        ("scenes/menus/main_menu.gd", "\tvar quitting := true"): False,
        ("scenes/menus/main_menu.gd", "\tquit_after(1)"): False,
        (".claude/skills/verify/leak_check_driver.gd",
         "\tnote(\"match %d left live at quit (turn=%d)\" % [m, t])"): False,
        ("tests/harness/run.gd", "\targs.append(\"--quit-after\")"): False,
        ("tests/harness/run.gd", "\tprint('quit(0)')"): False,
        # quit as a value
        ("scenes/menus/main_menu.gd", "\ttimer.timeout.connect(get_tree().quit)"): True,
        ("scenes/menus/main_menu.gd", "\tf(tree.quit, 1)"): True,
        ("scenes/menus/main_menu.gd", "\tvar q := tree.quit"): True,
        ("scripts/tools/some_tool.gd", "\ttimer.timeout.connect(quit)"): True,
        # the method by name
        ("scenes/menus/main_menu.gd", "\tget_tree().call_deferred(\"quit\")"): True,
        ("scenes/menus/main_menu.gd", "\tvar c := Callable(get_tree(), 'quit')"): True,
        ("scenes/menus/main_menu.gd", "\tget_tree().call(\"quit\", 1)"): True,
        ("scenes/menus/main_menu.gd", "\tprint(\"quit\")"): False,
        # only exactly AppQuit.quit is exempt
        ("scenes/menus/main_menu.gd", "\tMyAppQuit.quit(get_tree())"): True,
        ("scenes/menus/main_menu.gd", "\tAppQuit .quit(get_tree())"): False,
        ("scenes/menus/main_menu.gd", "\tAppQuit. quit(get_tree(), 1)"): False,
        ("scenes/menus/main_menu.gd", "\tAppQuit.quit(get_tree()); get_tree().quit()"): True,
        ("scenes/menus/main_menu.gd", "\tAppQuit.quit_later()"): False,
    }
    bad = [src for (path, src), expect in cases.items()
           if bool(list(violations(path, [src]))) != expect]
    for b in bad:
        print("SELF-TEST mismatch: " + b)
    return not bad


def main():
    if not self_test():
        return 1
    found = []
    for path in gd_files():
        with open(os.path.join(ROOT, path), encoding="utf-8") as fh:
            lines = [l.rstrip("\n") for l in fh]
        found.extend(violations(path, lines))
    stale = [p for p in ALLOWED if not os.path.exists(os.path.join(ROOT, p))]
    for v in found:
        print("quit outside AppQuit  " + v)
    for p in stale:
        print("ALLOWED entry no longer exists: " + p)
    if found:
        print("\nQuit through AppQuit.quit(get_tree(), code) (scripts/util/README.md):"
              " a bare quit while a sound plays leaks its playback at exit.")
    if found or stale:
        return 1
    print("quits outside AppQuit: OK (%d allowed)" % len(ALLOWED))
    return 0


if __name__ == "__main__":
    sys.exit(main())
