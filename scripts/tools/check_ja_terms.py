#!/usr/bin/env python3
"""The `ja` column of translations/strings.csv uses the Japanese rules' and
cards' terms (hunterdurbin/godzilla-sim-issue-tracker#240).

Fails on a `ja` cell containing a term that neither
comprehensive_rules/rules-ja.txt nor the Japanese cards use for the thing.
No allow-list of keys. 進行 on its own is an ordinary word (進行中, "in
progress") and is flagged only as the invasion-icon label `進行：`. The words in
EXCEPTIONS only contain a banned term by spelling and are removed before
matching.

Usage: python3 scripts/tools/check_ja_terms.py
"""
import csv
import os
import sys

from gd_ratchet import ROOT

STRINGS = "translations/strings.csv"
# (term that must not appear, what the rules / cards write instead)
BANNED = (
    ("ランク", "等級 (rule 2.3)"),
    ("脅威レベル", "脅威度 (rule 2.6)"),
    ("カウンターパワー", "撃退力 (rule 2.7)"),
    ("激昂", "怒り (rule 3.4)"),
    ("レイジ", "怒り (rule 3.4)"),
    ("侵攻", "進攻 (rule 8.6)"),
    ("侵略", "進攻 (rule 8.6)"),
    ("ゾーン", "エリア (rule 4.4)"),
    ("作戦カード", "戦略カード (rule 2.3.2.3)"),
    ("カウンターされ", "撃退され (rule 5.15)"),
    ("進行：", "<足1> / <足2>, as the cards print the invasion icon"),
    ("進行:", "<足1> / <足2>, as the cards print the invasion icon"),
)

# Ordinary words that contain ランク or レイジ.
EXCEPTIONS = ("ブランク", "プランク", "クランク", "トランク", "クレイジー", "ブレイジング")


def problems(rows):
    """One line per banned term found. `rows` includes the header row."""
    ja = rows[0].index("ja")
    out = []
    for row in rows[1:]:
        if len(row) <= ja:
            continue
        text = row[ja]
        for word in EXCEPTIONS:
            text = text.replace(word, " ")
        for term, use in BANNED:
            if term in text:
                out.append("%s  %s: ja uses %s; write %s" % (STRINGS, row[0], term, use))
    return out


def self_test():
    def n(*cells):
        return len(problems([["keys", "en", "ja"]] + [["K", "x", c] for c in cells]))

    cases = [
        ("rules terms", n("等級", "脅威度", "撃退力", "怒り", "進攻", "<足2>"), 0),
        ("each banned term", n(*(term for term, _ in BANNED)), len(BANNED)),
        ("inside a longer word", n("怪獣ランク", "基本脅威レベル"), 2),
        ("in progress is legal", n("進行中のゲーム", "自動フェイズ進行"), 0),
        ("exception words are legal", n(*EXCEPTIONS), 0),
        ("banned term beside an exception", n("クレイジーなランク"), 1),
        ("English column ignored", len(problems([["keys", "en", "ja"], ["K", "ランク", ""]])), 0),
        ("short row", len(problems([["keys", "en", "ja"], ["K", "x"]])), 0),
    ]
    bad = ["%s: got %d, want %d" % c for c in cases if c[1] != c[2]]
    for b in bad:
        print("SELF-TEST mismatch: " + b)
    return not bad


def main():
    if not self_test():
        return 1
    with open(os.path.join(ROOT, STRINGS), encoding="utf-8", newline="") as fh:
        found = problems([row for row in csv.reader(fh) if row])
    for p in found:
        print(p)
    if found:
        return 1
    print("ja terms: OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
