#!/usr/bin/env python3
"""A test or verify driver that overrides the layout turns saves off.

`GameSettings.save()` writes every value held in memory, so a run that sets
`GameSettings.use_mobile_layout` in memory only (a mobile UI test, the verify
skill's `--mobile`) persists it into settings.cfg the moment anything saves
(a Sound press, a GamepadInput rebind, a deck deletion): the 2026-12-22 leak
(hunterdurbin/godzilla-sim-issue-tracker#308). Such a script sets
`GameSettings.saves_disabled = true` too, so every save is skipped
(hunterdurbin/godzilla-sim-issue-tracker#314).

Scans every .gd under tests/ and .claude/skills/ (comments stripped): a file
that assigns `GameSettings.use_mobile_layout` must also assign
`GameSettings.saves_disabled = true`. The game itself (scripts/, scenes/: the
Options toggle) saves the layout on purpose and is not scanned. Strict: no
allow-list. Built-in self-test.

Usage: python3 scripts/tools/check_settings_override_saves.py
"""
import glob
import os
import re
import sys

import gd_ratchet

SCAN_DIRS = ("tests", ".claude/skills")
OVERRIDE_RE = re.compile(r"\bGameSettings\s*\.\s*use_mobile_layout\s*=[^=]")
DISABLES_RE = re.compile(r"\bGameSettings\s*\.\s*saves_disabled\s*=\s*true\b")


def code_of(lines):
    return "\n".join(gd_ratchet.strip_comment(l) for l in lines)


def verdict(code):
    """None when the script is fine, else why not."""
    if not OVERRIDE_RE.search(code) or DISABLES_RE.search(code):
        return None
    return "sets GameSettings.use_mobile_layout but never GameSettings.saves_disabled = true"


def self_test():
    override = "\tGameSettings.use_mobile_layout = true"
    disable = "\tGameSettings.saves_disabled = true"
    cases = {
        override: False,
        override + "\n" + disable: True,
        disable + "\n" + override: True,
        "\tGameSettings.use_mobile_layout = _mobile_before": False,
        "\tif GameSettings.use_mobile_layout == true: pass": True,
        "\tvar m := GameSettings.use_mobile_layout": True,
        override + "\n\tGameSettings.saves_disabled = false": False,
        override + "\n\tGameSettings.saves_disabled = _saves_disabled_before": False,
        override + "\n\t# GameSettings.saves_disabled = true": False,
        "\t# GameSettings.use_mobile_layout = true": True,
    }
    bad = []
    for src, ok in cases.items():
        got = verdict(code_of(src.split("\n"))) is None
        if got != ok:
            bad.append("%r -> %s (want %s)" % (src, "ok" if got else "flagged", "ok" if ok else "flagged"))
    for b in bad:
        print("SELF-TEST mismatch: " + b)
    return not bad


def main():
    if not self_test():
        return 1
    paths = []
    for d in SCAN_DIRS:
        paths += glob.glob(os.path.join(gd_ratchet.ROOT, d, "**", "*.gd"), recursive=True)
    scripts = sorted(os.path.relpath(p, gd_ratchet.ROOT) for p in paths)
    failures = []
    for path in scripts:
        why = verdict(code_of(gd_ratchet.read_lines(path)))
        if why:
            failures.append("%s: %s" % (path, why))
    for f in failures:
        print("SETTINGS OVERRIDE SAVES  " + f)
    if failures:
        print("\nSet `GameSettings.saves_disabled = true` beside the in-memory override"
              " (tests/README.md § settings.cfg guard).")
        return 1
    print("check_settings_override_saves.py: OK (%d scripts)" % len(scripts))
    return 0


if __name__ == "__main__":
    sys.exit(main())
