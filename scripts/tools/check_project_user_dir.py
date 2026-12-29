#!/usr/bin/env python3
"""Guard: the shipped game keeps its real user dir
(hunterdurbin/godzilla-sim-issue-tracker#306).

Agent worktrees get an untracked override.cfg (tests/agent_user_dir.sh) that
sets application/config/use_custom_user_dir and custom_user_dir_name, so
their Godot runs never touch the user's real saves, replays and settings.
Godot writes every setting it loaded, the override.cfg ones included, into
project.godot whenever it saves the project settings (the editor does on a
settings change). Committed, that would move every player's user:// to a new
empty folder. Fails when project.godot sets either key (feature-tagged
forms such as `config/use_custom_user_dir.macos` included), or when override.cfg
is tracked. Fix: delete the two lines from project.godot; `git rm --cached
override.cfg`.

Usage: python3 scripts/tools/check_project_user_dir.py
"""
import os
import re
import subprocess
import sys

from gd_ratchet import ROOT

KEY = re.compile(r"^config/(use_custom_user_dir|custom_user_dir_name)(\.[\w.]+)?\s*=", re.M)


def bad_lines(text):
    """The user-dir key lines of a project.godot text."""
    return [m.group(0).rstrip("= ") for m in KEY.finditer(text)]


def self_test():
    cases = [
        ('[application]\nconfig/name="X"\n', []),
        ('[application]\nconfig/use_custom_user_dir=true\nconfig/custom_user_dir_name="a"\n',
         ["config/use_custom_user_dir", "config/custom_user_dir_name"]),
        ('[application]\n; config/use_custom_user_dir=true\n', []),
        ('[application]\nconfig/use_custom_user_dir.macos=true\n',
         ["config/use_custom_user_dir.macos"]),
        ('[application]\nconfig/custom_user_dir_name.linux.debug = "a"\n',
         ["config/custom_user_dir_name.linux.debug"]),
        ('[application]\nconfig/custom_user_dir_names=1\n', []),
    ]
    ok = True
    for text, want in cases:
        got = bad_lines(text)
        if got != want:
            print("SELF-TEST mismatch: %r -> %s, want %s" % (text, got, want))
            ok = False
    return ok


def main():
    if not self_test():
        return 1
    failed = False
    with open(os.path.join(ROOT, "project.godot"), encoding="utf-8") as f:
        for key in bad_lines(f.read()):
            print("project.godot sets %s (an override.cfg value Godot saved into it?)" % key)
            failed = True
    tracked = subprocess.run(["git", "-C", ROOT, "ls-files", "--", "override.cfg"],
                             capture_output=True, text=True, check=True).stdout.strip()
    if tracked:
        print("override.cfg is tracked: it is a per-worktree file (tests/agent_user_dir.sh)")
        failed = True
    if failed:
        print("\nThe shipped game must keep its real user dir: delete those project.godot"
              " lines / `git rm --cached override.cfg`.")
        return 1
    print("project user dir: OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
