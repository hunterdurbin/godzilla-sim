#!/usr/bin/env python3
"""Every played sound effect is a sound SfxManager loads.

SfxManager preloads only the names in its SOUND_NAMES, and play() of any other
name does nothing, silently: "game_setup" had its WAV and its calls but no row,
so it never played (hunterdurbin/godzilla-sim-issue-tracker#315).

Flags every string literal in the argument of `SfxManager.play(...)` (both arms
of a ternary included), of `queue_sound(...)`, and, in board_sfx.gd, of its
own `play(...)` wrapper, that is not in SOUND_NAMES; and every SOUND_NAMES
entry with no WAV. A name held in a variable is not seen. No allow-list.

Usage: python3 scripts/tools/check_sfx_names.py
"""
import os
import re
import sys

from gd_ratchet import ROOT, blank_strings_and_comments, paren_body

SFX_MANAGER = "scripts/audio/sfx_manager.gd"
BOARD_SFX = "scenes/board/modules/board_sfx.gd"
SFX_DIR = "assets/audio/sfx"
SCANNED = ("scripts", "scenes")
CALL_RE = re.compile(r"(?<!\w)(?:SfxManager\s*\.\s*play|queue_sound)\s*\(")
# board_sfx.gd's wrapper is called unqualified.
WRAPPER_RE = re.compile(r"(?<![\w.])(?<!func )play\s*\(")
LITERAL_RE = re.compile(r"""["']([^"'\n]*)["']""")
NAMES_RE = re.compile(r"const SOUND_NAMES\b[^\[]*\[(.*?)\]", re.S)


def sound_names(text):
    m = NAMES_RE.search(text)
    return LITERAL_RE.findall(m.group(1)) if m else []


def played(path, text):
    """(line, name) per string literal passed to a play call, in order."""
    # Same length as text, so the offsets match: calls and brackets are found
    # in `clean`, the literals are read from `text`.
    clean = blank_strings_and_comments(text)
    patterns = [CALL_RE] + ([WRAPPER_RE] if path == BOARD_SFX else [])
    out = []
    for pattern in patterns:
        for m in pattern.finditer(clean):
            start = m.end() - 1
            parsed = paren_body(clean, start)
            if parsed is None:
                continue
            args = text[m.end():m.end() + len(parsed[0])]
            for lit in LITERAL_RE.finditer(args):
                line = text.count("\n", 0, m.end() + lit.start()) + 1
                out.append((line, lit.group(1)))
    return sorted(out)


def self_test():
    other = "scripts/x.gd"
    cases = [
        (other, 'SfxManager.play("a")\n', [(1, "a")]),
        (other, 'SfxManager.play("a" if x() else "b")\n', [(1, "a"), (1, "b")]),
        (other, 'SfxManager.play(\n\t\t"a")\n', [(2, "a")]),
        (other, '_sync.queue_sound("a")\n', [(1, "a")]),
        (other, '# SfxManager.play("a")\nvar s := \'SfxManager.play("b")\'\n', []),
        (other, 'SfxManager.play(sound_name)\nplay("a")\n', []),
        (BOARD_SFX, 'func play(n: String) -> void:\n\tplay("a")\n\tx.play("b")\n', [(2, "a")]),
    ]
    bad = [(src, played(path, src)) for path, src, expect in cases if played(path, src) != expect]
    if sound_names('const SOUND_NAMES := [\n\t"a",\n\t"b",\n]\n') != ["a", "b"]:
        bad.append(("SOUND_NAMES", "not parsed"))
    for src, got in bad:
        print("SELF-TEST mismatch: %r -> %r" % (src, got))
    return not bad


def read(path):
    with open(os.path.join(ROOT, path), encoding="utf-8") as fh:
        return fh.read()


def gd_files():
    for top in SCANNED:
        for folder, _dirs, files in os.walk(os.path.join(ROOT, top)):
            for f in sorted(files):
                if f.endswith(".gd"):
                    yield os.path.relpath(os.path.join(folder, f), ROOT).replace(os.sep, "/")


def main():
    if not self_test():
        return 1
    names = sound_names(read(SFX_MANAGER))
    if not names:
        print("sfx names: no SOUND_NAMES found in %s" % SFX_MANAGER)
        return 1
    failed = False
    for name in names:
        if not os.path.isfile(os.path.join(ROOT, SFX_DIR, name + ".wav")):
            print("SOUND_NAMES entry without a file  %s/%s.wav" % (SFX_DIR, name))
            failed = True
    calls = 0
    for path in sorted(gd_files()):
        for line, name in played(path, read(path)):
            calls += 1
            if name not in names:
                print('UNKNOWN SOUND  "%s"  (%s:%d)' % (name, path, line))
                failed = True
    if failed:
        print("\nAdd the name to SfxManager.SOUND_NAMES (with its WAV in %s), or fix the call." % SFX_DIR)
        return 1
    print("sfx names: OK (%d played literals, %d sounds)" % (calls, len(names)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
