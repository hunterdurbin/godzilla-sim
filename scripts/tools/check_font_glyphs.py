#!/usr/bin/env python3
"""The shipped fonts have a glyph for every character of the texts the game
ships, so that text does not depend on the fonts of the player's system
(hunterdurbin/godzilla-sim-issue-tracker#431,
hunterdurbin/godzilla-sim-issue-tracker#435).

The fonts are the ones of the project theme's default font
(assets/ui/fonts/default_theme.tres): its base font, then its fallbacks. The
characters are every language's cells in translations/*.csv, every string in
the scripts of scripts/ and scenes/ (comments and the dev checks of
scripts/tools/ left out, `\\uXXXX` read as its character), and the scenes and
lesson files whole. SYSTEM_FONT names the characters neither font has, by the
file that may hold them, each with its reason; an entry its file does not use,
or that a font has, fails. A symbol neither font has becomes a similar one they
have, or an icon (assets/ui/fonts/README.md § Symbols).

Also fails when a fallback's lines are taller than the base font's: Godot gives
a font the height of its tallest fallback, so every row of the UI would grow,
English ones too. assets/ui/fonts/README.md says how the fallback was made.

Usage: python3 scripts/tools/check_font_glyphs.py
"""
import csv
import glob
import os
import re
import struct
import sys

from gd_ratchet import ROOT, strip_comment

THEME = "assets/ui/fonts/default_theme.tres"
TRANSLATIONS = "translations/*.csv"
SCRIPTS = ("scripts/**/*.gd", "scenes/**/*.gd")
DEV_CHECKS = "scripts/tools/check_"
WHOLE_FILES = ("scenes/**/*.tscn", "scripts/**/*.tscn", "scenes/**/*.tres", "assets/tutorial/**/*.json")
# {file: (its characters, why the player's system may have to draw them)}
SYSTEM_FONT = {
    "scripts/replay/old_log_marks.gd": ("❰❱✦⤷", "marks of older versions' logs, replaced before they are drawn"),
}

EXT_RE = re.compile(r'^\[ext_resource [^\]]*path="res://([^"]+)"[^\]]* id="([^"]+)"\]', re.M)
BASE_RE = re.compile(r'^base_font = ExtResource\("([^"]+)"\)', re.M)
FALLBACKS_RE = re.compile(r"^fallbacks = (.*)$", re.M)
STRING_RE = re.compile(r'"((?:[^"\\]|\\.)*)"|\'((?:[^\'\\]|\\.)*)\'')
ESCAPE_RE = re.compile(r"\\u([0-9a-fA-F]{4})|\\U([0-9a-fA-F]{6})")


def tables(data):
    """{tag: (directory entry's offset, table offset, length)} of a font file."""
    out = {}
    for i in range(struct.unpack_from(">H", data, 4)[0]):
        entry = 12 + 16 * i
        tag, _sum, offset, length = struct.unpack_from(">4sIII", data, entry)
        out[tag.decode("latin-1")] = (entry, offset, length)
    return out


def characters(data):
    """The code points a font file maps to a glyph, from its full (format 12)
    character map."""
    cmap = tables(data)["cmap"][1]
    out = set()
    for i in range(struct.unpack_from(">H", data, cmap + 2)[0]):
        sub = cmap + struct.unpack_from(">I", data, cmap + 8 + 8 * i)[0]
        if struct.unpack_from(">H", data, sub)[0] != 12:
            continue
        for g in range(struct.unpack_from(">I", data, sub + 12)[0]):
            first, last, glyph = struct.unpack_from(">III", data, sub + 16 + 12 * g)
            out.update(range(first + (glyph == 0), last + 1))
    return out


def line_metrics(data):
    """(ascent, descent, line gap, units per em); the descent is negative."""
    found = tables(data)
    return struct.unpack_from(">hhh", data, found["hhea"][1] + 4) \
        + struct.unpack_from(">H", data, found["head"][1] + 18)


def theme_fonts(text):
    """Font paths of the theme's default font, base first."""
    paths = {ref: path for path, ref in EXT_RE.findall(text)}
    base = BASE_RE.search(text)
    fallbacks = FALLBACKS_RE.search(text)
    refs = [base.group(1)] if base else []
    refs += re.findall(r'ExtResource\("([^"]+)"\)', fallbacks.group(1)) if fallbacks else []
    return [paths[ref] for ref in refs if ref in paths]


def strings(text):
    """(line number, string) of every string literal of a GDScript source,
    comments left out. A string over several lines gives one per line."""
    for n, line in enumerate(text.split("\n"), 1):
        for double, single in STRING_RE.findall(strip_comment(line)):
            yield n, ESCAPE_RE.sub(lambda m: chr(int(m.group(1) or m.group(2), 16)), double or single)


def missing(texts, covered, system_font):
    """Problems of `texts` ((file, place in it, text) triples) for fonts
    covering `covered`."""
    first_use = {}
    used = {path: set() for path in system_font}
    for path, place, text in texts:
        for ch in text:
            if not ch.isprintable():
                continue
            if ch in system_font.get(path, ("",))[0]:
                used[path].add(ch)
            else:
                first_use.setdefault(ch, "%s%s" % (path, place))
    out = []
    for ch in sorted(first_use):
        if ord(ch) not in covered:
            out.append("NO GLYPH  %s (U+%04X)  first in %s" % (ch, ord(ch), first_use[ch]))
    for path in sorted(system_font):
        for ch in system_font[path][0]:
            if ch not in used[path]:
                out.append("STALE SYSTEM_FONT entry  %s: %s does not use it" % (ch, path))
            elif ord(ch) in covered:
                out.append("STALE SYSTEM_FONT entry  %s: a shipped font has it" % ch)
    return out


def taller(base, fallback):
    """Whether lines of `fallback` reach above or below those of `base`
    (line_metrics tuples)."""
    return fallback[0] * base[3] > base[0] * fallback[3] \
        or fallback[1] * base[3] < base[1] * fallback[3] \
        or fallback[2] * base[3] > base[2] * fallback[3]


def tiny_font(groups, metrics):
    """A font file of only the tables read here, for the self-test."""
    cmap = struct.pack(">HHHHI", 0, 1, 3, 10, 12) \
        + struct.pack(">HHIII", 12, 0, 16 + 12 * len(groups), 0, len(groups)) \
        + b"".join(struct.pack(">III", *g) for g in groups)
    hhea = struct.pack(">Ihhh", 0x10000, *metrics[:3])
    head = b"\0" * 18 + struct.pack(">H", metrics[3])
    body, entries, offset = b"", b"", 12 + 16 * 3
    for tag, table in ((b"cmap", cmap), (b"head", head), (b"hhea", hhea)):
        entries += struct.pack(">4sIII", tag, 0, offset + len(body), len(table))
        body += table
    return struct.pack(">IHHHH", 0x10000, 3, 0, 0, 0) + entries + body


def self_test():
    font = tiny_font([(0x41, 0x43, 1), (0x3042, 0x3043, 0)], (1069, -293, 0, 1000))
    base = line_metrics(font)
    theme = '[ext_resource type="FontFile" path="res://a.ttf" id="1"]\n' \
        '[ext_resource type="FontFile" uid="uid://x" path="res://b.otf" id="2"]\n' \
        '[sub_resource type="FontVariation" id="f"]\n' \
        'fallbacks = Array[Font]([ExtResource("2")])\nbase_font = ExtResource("1")\n'
    abc = {0x41, 0x42, 0x43}
    cases = [
        ("character map, a range on glyph 0", characters(font), abc | {0x3043}),
        ("line metrics", base, (1069, -293, 0, 1000)),
        ("theme fonts, base first", theme_fonts(theme), ["a.ttf", "b.otf"]),
        ("theme with one plain font", theme_fonts(theme.split("[sub_resource")[0]), []),
        ("covered text", missing([("f", ":1", "ABC\n")], abc, {}), []),
        ("missing glyph", missing([("f", ":1", "A"), ("f", ":2", "怪怪")], abc, {}),
         ["NO GLYPH  怪 (U+602A)  first in f:2"]),
        ("listed character", missing([("f", "", "↳")], abc, {"f": ("↳", "r")}), []),
        ("listed for another file", len(missing([("g", "", "↳"), ("f", "", "↳")], abc, {"f": ("↳", "r")})), 1),
        ("entry nothing uses", len(missing([("f", "", "A")], abc, {"f": ("↳", "r")})), 1),
        ("entry a font has", len(missing([("f", "", "A")], abc, {"f": ("A", "r")})), 1),
        ("strings of a script", list(strings('a = "x" # "↳"\n## "✦"\nb("#▾", \'►\')')),
         [(1, "x"), (3, "#▾"), (3, "►")]),
        ("escapes", list(strings(r'a = "\u25b8 \U01f996"')), [(1, "▸ 🦖")]),
        ("same lines", taller(base, base), False),
        ("same lines, other units", taller(base, (2138, -586, 0, 2000)), False),
        ("higher line", taller(base, (1160, -293, 0, 1000)), True),
        ("deeper line", taller(base, (1069, -294, 0, 1000)), True),
        ("line gap", taller(base, (1069, -293, 1, 1000)), True),
    ]
    bad = [c for c in cases if c[1] != c[2]]
    for name, got, want in bad:
        print("SELF-TEST mismatch: %s: got %r, want %r" % (name, got, want))
    return not bad


def read(path):
    with open(os.path.join(ROOT, path), encoding="utf-8", newline="") as fh:
        return fh.read()


def found(*patterns):
    return sorted({os.path.relpath(p, ROOT) for pattern in patterns
                   for p in glob.glob(os.path.join(ROOT, pattern), recursive=True)})


def shown_texts():
    """(file, place in it, text) of everything the game may draw."""
    for path in found(TRANSLATIONS):
        for row in csv.reader(read(path).splitlines(keepends=True)):
            for cell in row[1:]:
                yield path, " " + row[0], cell
    for path in found(*SCRIPTS):
        if not path.startswith(DEV_CHECKS):
            for n, text in strings(read(path)):
                yield path, ":%d" % n, text
    for path in found(*WHOLE_FILES):
        for n, line in enumerate(read(path).split("\n"), 1):
            yield path, ":%d" % n, line


def main():
    if not self_test():
        return 1
    paths = theme_fonts(read(THEME))
    if len(paths) < 2:
        print("font glyphs: %s has no default font with a fallback" % THEME)
        return 1
    fonts = []
    for path in paths:
        with open(os.path.join(ROOT, path), "rb") as fh:
            fonts.append(fh.read())
    texts = list(shown_texts())
    problems = missing(texts, set().union(*(characters(f) for f in fonts)), SYSTEM_FONT)
    base = line_metrics(fonts[0])
    problems += ["TALLER LINES  %s than %s" % (path, paths[0])
                 for path, font in zip(paths[1:], fonts[1:]) if taller(base, line_metrics(font))]
    for problem in problems:
        print(problem)
    if problems:
        print("\nassets/ui/fonts/README.md says which characters the fonts have and how the fallback is made.")
        return 1
    used = len(set("".join(text for _path, _place, text in texts)))
    print("font glyphs: OK (%d characters)" % used)
    return 0


if __name__ == "__main__":
    sys.exit(main())
