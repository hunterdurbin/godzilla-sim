#!/usr/bin/env python3
"""Every quit goes through SfxManager.quit_after_audio_flush.

A sound or music playback still registered with the AudioServer at quit is
reported as a leaked AudioStreamPlaybackWAV + AudioStreamWAV at exit, and
AudioStreamPlayer.stop() only drops it on the mixer's NEXT pass, so a bare
`get_tree().quit()` while a sound plays leaks it and fails the --verbose
leak gates (tests/harness/run_listen.sh, .claude/skills/verify/leak_check.sh;
hunterdurbin/godzilla-sim-issue-tracker#313).
SfxManager.quit_after_audio_flush(exit_code) stops every player, waits for
the mixer to drop the playbacks, then quits.

Flags a `.quit(` call in the app (scripts/, scenes/) and in the drivers the
leak gates run (tests/harness/, .claude/skills/verify/) outside ALLOWED.
gdUnit suites and tests/ui/ scenes are not leak-gated and keep their own
quits.

Usage: python3 scripts/tools/check_bare_quit.py
"""
import os
import re
import sys

from gd_ratchet import ROOT, strip_comment

SCAN_DIRS = ("scripts", "scenes", "tests/harness", ".claude/skills/verify")
# Files that may quit directly, each with the reason.
ALLOWED = {
    "scripts/audio/sfx_manager.gd": "quit_after_audio_flush itself",
}
QUIT_RE = re.compile(r"\.\s*quit\s*\(")


def gd_files():
    for d in SCAN_DIRS:
        for dirpath, _dirs, files in os.walk(os.path.join(ROOT, d)):
            for f in sorted(files):
                if f.endswith(".gd"):
                    yield os.path.relpath(os.path.join(dirpath, f), ROOT)


def violations(path, lines):
    if path in ALLOWED:
        return
    for i, line in enumerate(lines, 1):
        if QUIT_RE.search(line):
            yield "%s:%d  %s" % (path, i, line.strip())


def self_test():
    cases = {
        ("tests/harness/online_pilot.gd", "\tget_tree().quit(0)"): True,
        ("scenes/menus/main_menu.gd", "\t\tget_tree().quit()"): True,
        ("scripts/server/server_main.gd", "\ttree.quit (1)"): True,
        (".claude/skills/verify/smoke_driver.gd", "\tget_tree().quit()"): True,
        ("scripts/audio/sfx_manager.gd", "\tget_tree().quit(exit_code)"): False,
        ("tests/harness/online_pilot.gd", "\tSfxManager.quit_after_audio_flush(0)"): False,
        ("scenes/menus/main_menu.gd", strip_comment("x()  # get_tree().quit()")): False,
        ("scenes/menus/main_menu.gd", "\tvar quitting := true"): False,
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
            lines = [strip_comment(l.rstrip("\n")) for l in fh]
        found.extend(violations(path, lines))
    stale = [p for p in ALLOWED if not os.path.exists(os.path.join(ROOT, p))]
    for v in found:
        print("bare quit  " + v)
    for p in stale:
        print("ALLOWED entry no longer exists: " + p)
    if found:
        print("\nQuit through SfxManager.quit_after_audio_flush(exit_code)"
              " (scripts/audio/README.md): a bare quit while a sound plays"
              " leaks its playback at exit.")
    if found or stale:
        return 1
    print("bare quits: OK (only %s)" % ", ".join(sorted(ALLOWED)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
