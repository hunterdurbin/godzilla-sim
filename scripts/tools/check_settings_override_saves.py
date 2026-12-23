#!/usr/bin/env python3
"""UI tests and verify drivers change GameSettings only with saves off.

Why: scripts/settings/README.md § Memory-only runs
(hunterdurbin/godzilla-sim-issue-tracker#314).

Scans every .gd under tests/ui/ and .claude/skills/ (comments stripped). A
file that assigns any `GameSettings.<field>` calls
`SettingsOverride.enter_memory_only()` (tests/ui/settings_override.gd), and
only that helper assigns `GameSettings.saves_disabled`. Exempt: the helper,
and the verify scenarios (.claude/skills/verify/scenarios/), which run under
scenario_driver.gd: it must call the helper unconditionally (at the top
level of a func, one tab in). tests/unit/ is not scanned: its suites restore
what they change, and the settings.cfg guard backs them. Strict: no
allow-list. Built-in self-test.

Usage: python3 scripts/tools/check_settings_override_saves.py
"""
import glob
import os
import re
import sys

import gd_ratchet

SCAN_DIRS = ("tests/ui", ".claude/skills")
HELPER = "tests/ui/settings_override.gd"
SCENARIO_DRIVER = ".claude/skills/verify/scenario_driver.gd"
SCENARIOS_DIR = ".claude/skills/verify/scenarios/"
ASSIGN_RE = re.compile(r"\bGameSettings\s*\.\s*([a-z_][a-z0-9_]*)\s*=[^=]")
SAVES_RE = re.compile(r"\bGameSettings\s*\.\s*saves_disabled\s*=[^=]")
ENTER_RE = re.compile(r"\bSettingsOverride\s*\.\s*enter_memory_only\s*\(")
DRIVER_ENTER_RE = re.compile(r"^\tSettingsOverride\s*\.\s*enter_memory_only\s*\(", re.M)
HELPER_DISABLES_RE = re.compile(r"\bGameSettings\s*\.\s*saves_disabled\s*=\s*true\b")


def code_of(lines):
    return "\n".join(gd_ratchet.strip_comment(l) for l in lines)


def verdict(code):
    """None when a scanned script is fine, else why not."""
    if SAVES_RE.search(code):
        return "assigns GameSettings.saves_disabled itself (use SettingsOverride)"
    fields = sorted(set(ASSIGN_RE.findall(code)))
    if fields and not ENTER_RE.search(code):
        return "assigns GameSettings.%s without SettingsOverride.enter_memory_only()" % ", ".join(fields)
    return None


def driver_verdict(code):
    """None when scenario_driver.gd enters memory-only unconditionally."""
    if DRIVER_ENTER_RE.search(code):
        return None
    return "does not call SettingsOverride.enter_memory_only() unconditionally (one tab in)"


def self_test():
    enter = "\t_settings = SettingsOverride.enter_memory_only()"
    cases = {
        "\tGameSettings.use_mobile_layout = true": False,
        "\tGameSettings.turn_outline_effect = 6": False,
        enter + "\n\tGameSettings.use_mobile_layout = true": True,
        "\tGameSettings.use_mobile_layout = true\n" + enter: True,
        enter + "\n\tGameSettings.turn_alert_mode = 0": True,
        "\tif GameSettings.use_mobile_layout == true: pass": True,
        "\tvar m := GameSettings.use_mobile_layout": True,
        "\t# GameSettings.use_mobile_layout = true": True,
        enter + "\n\tGameSettings.saves_disabled = false": False,
        "\tGameSettings.saves_disabled = true": False,
        "\tGameSettings.use_mobile_layout = true\n\t# SettingsOverride.enter_memory_only()": False,
    }
    driver_cases = {
        "\tSettingsOverride.enter_memory_only()": True,
        "\tif args.has(\"mobile\"):\n\t\tSettingsOverride.enter_memory_only()": False,
        "\t# SettingsOverride.enter_memory_only()": False,
    }
    bad = []
    for table, fn in ((cases, verdict), (driver_cases, driver_verdict)):
        for src, ok in table.items():
            got = fn(code_of(src.split("\n"))) is None
            if got != ok:
                bad.append("%s %r -> %s (want %s)" % (fn.__name__, src, "ok" if got else "flagged",
                                                     "ok" if ok else "flagged"))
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
    if not HELPER_DISABLES_RE.search(code_of(gd_ratchet.read_lines(HELPER))):
        failures.append("%s: the helper no longer sets GameSettings.saves_disabled = true" % HELPER)
    why = driver_verdict(code_of(gd_ratchet.read_lines(SCENARIO_DRIVER)))
    if why:
        failures.append("%s: %s" % (SCENARIO_DRIVER, why))
    for path in scripts:
        if path == HELPER or path.startswith(SCENARIOS_DIR):
            continue
        why = verdict(code_of(gd_ratchet.read_lines(path)))
        if why:
            failures.append("%s: %s" % (path, why))
    for f in failures:
        print("SETTINGS OVERRIDE SAVES  " + f)
    if failures:
        print("\nCall `SettingsOverride.enter_memory_only()` before the override"
              " (scripts/settings/README.md § Memory-only runs).")
        return 1
    print("check_settings_override_saves.py: OK (%d scripts)" % len(scripts))
    return 0


if __name__ == "__main__":
    sys.exit(main())
